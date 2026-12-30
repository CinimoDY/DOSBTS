//
//  AppleHealthImport.swift
//  DOSBTSApp
//

import Combine
import Foundation
import HealthKit
import os

func appleHealthImportMiddleware() -> Middleware<DirectState, DirectAction> {
    return appleHealthImportMiddleware(service: LazyService<AppleHealthImportService>(initialization: {
        AppleHealthImportService()
    }))
}

private func appleHealthImportMiddleware(service: LazyService<AppleHealthImportService>) -> Middleware<DirectState, DirectAction> {
    return { state, action, _ in
        switch action {
        case .requestAppleHealthImportAccess(enabled: let enabled):
            if enabled {
                guard service.value.healthStoreAvailable else {
                    break
                }

                return Future<DirectAction, DirectError> { promise in
                    service.value.requestAccess { granted in
                        if !granted {
                            promise(.failure(.withMessage("HealthKit import access declined")))
                        } else {
                            promise(.success(.setAppleHealthImport(enabled: true)))
                        }
                    }
                }.eraseToAnyPublisher()
            } else {
                return Just(DirectAction.setAppleHealthImport(enabled: false))
                    .setFailureType(to: DirectError.self)
                    .eraseToAnyPublisher()
            }

        case .completeAppleHealthAccess:
            guard state.appleHealthImport || state.appleHealthExport, service.value.healthStoreAvailable else { break }

            let publisher = PassthroughSubject<DirectAction, DirectError>()
            service.value.requestMissingAccess(state: state, publisher: publisher)
            return publisher.eraseToAnyPublisher()

        case .setAppleHealthImport(enabled: let enabled):
            guard enabled else { break }

            // Enable background delivery and trigger initial sync
            service.value.enableBackgroundDeliveryIfNeeded()
            let publisher = PassthroughSubject<DirectAction, DirectError>()
            service.value.syncAll(state: state, publisher: publisher)
            return publisher.eraseToAnyPublisher()

        case .setAppState(appState: let appState):
            guard appState == .active, state.appleHealthImport else {
                break
            }

            guard service.value.healthStoreAvailable else {
                break
            }

            // Foreground refresh — primary sync mechanism
            service.value.enableBackgroundDeliveryIfNeeded()
            let publisher = PassthroughSubject<DirectAction, DirectError>()
            service.value.syncAll(state: state, publisher: publisher)
            return publisher.eraseToAnyPublisher()

        // Whether or not import is on now: it may be turned back on within the day.
        case .deleteMealEntry(mealEntry: let meal):
            DeletedHealthImports.add(meal.id)

        case .deleteExerciseEntry(exerciseEntry: let exercise):
            DeletedHealthImports.add(exercise.id)
            DeletedHealthImports.addWorkout(startingAt: exercise.startTime)

        case .setSelectedDate(selectedDate: _):
            guard state.appleHealthImport else {
                break
            }

            guard service.value.healthStoreAvailable else {
                break
            }

            // Re-query heart rate for the visible date range
            let publisher = PassthroughSubject<DirectAction, DirectError>()
            service.value.queryHeartRate(state: state, publisher: publisher)
            return publisher.eraseToAnyPublisher()

        default:
            break
        }

        return Empty().eraseToAnyPublisher()
    }
}

// MARK: - AppleHealthImportService

private class AppleHealthImportService {
    // MARK: Lifecycle

    init() {
        DirectLog.info("Create AppleHealthImportService")
    }

    // MARK: Internal

    var healthStoreAvailable: Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    private let healthStore = HKHealthStore()
    /// `isWanted`: once more after the running one, which may have missed a new permission.
    private let syncing = OSAllocatedUnfairLock(initialState: (isRunning: false, isWanted: false))
    private var backgroundDeliveryEnabled = false

    private var readPermissions: Set<HKObjectType> {
        Set([
            HKObjectType.quantityType(forIdentifier: .dietaryCarbohydrates)!,
            HKQuantityType(.bloodGlucose),
            HKObjectType.quantityType(forIdentifier: .heartRate)!,
            HKObjectType.quantityType(forIdentifier: .activeEnergyBurned)!,
            HKObjectType.workoutType(),
            // Chart Lab's night window (DMNC-1506). Included here so enabling
            // Apple Health import asks for it in the same prompt; the lab also
            // completes the grant on its own for users who opted in earlier.
            HKCategoryType(.sleepAnalysis),
        ]).union(HealthNutrient.allCases.map { HKQuantityType($0.identifier) })
    }

    func requestAccess(completionHandler: @escaping (_ granted: Bool) -> Void) {
        healthStore.requestAuthorization(toShare: nil, read: readPermissions) { granted, error in
            if let error = error {
                DirectLog.error("HealthKit import authorization error: \(error.localizedDescription)")
            }
            completionHandler(granted)
        }
    }

    /// Asks for whatever is not answered yet, for export and import in one question, and
    /// imports what that allows. Does nothing when all is answered.
    func requestMissingAccess(state: DirectState, publisher: PassthroughSubject<DirectAction, DirectError>) {
        let share = state.appleHealthExport ? HealthExportTypes.all : []
        let read = state.appleHealthImport ? readPermissions : []

        Task {
            do {
                guard try await healthStore.statusForAuthorizationRequest(toShare: share, read: read) == .shouldRequest else {
                    publisher.send(completion: .finished)
                    return
                }
                try await healthStore.requestAuthorization(toShare: share, read: read)
                guard state.appleHealthImport else {
                    publisher.send(completion: .finished)
                    return
                }
                syncAll(state: state, publisher: publisher, againIfRunning: true)
            } catch {
                DirectLog.error("HealthKit authorization error: \(error.localizedDescription)")
                publisher.send(completion: .finished)
            }
        }
    }

    func enableBackgroundDeliveryIfNeeded() {
        guard !backgroundDeliveryEnabled else { return }
        backgroundDeliveryEnabled = true

        let types: [(HKSampleType, HKUpdateFrequency)] = [
            (HKQuantityType(.dietaryCarbohydrates), .immediate),
            (HKObjectType.workoutType(), .immediate),
            (HKQuantityType(.heartRate), .hourly),
        ]

        for (type, frequency) in types {
            healthStore.enableBackgroundDelivery(for: type, frequency: frequency) { success, error in
                if let error = error {
                    DirectLog.error("HealthKit background delivery error for \(type): \(error.localizedDescription)")
                } else if success {
                    DirectLog.info("HealthKit background delivery enabled for \(type)")
                }
            }
        }
    }

    // MARK: - Sync All

    func syncAll(state: DirectState, publisher: PassthroughSubject<DirectAction, DirectError>, againIfRunning: Bool = false) {
        let starts = syncing.withLock { syncing in
            guard syncing.isRunning else {
                syncing.isRunning = true
                return true
            }
            if againIfRunning { syncing.isWanted = true }
            return false
        }
        guard starts else {
            publisher.send(completion: .finished)
            return
        }

        let dateRange = dateInterval(for: state)
        let selectedDay = state.selectedDate == nil ? nil : dateRange
        let ownBundleID = Bundle.main.bundleIdentifier ?? ""
        let date = state.selectedDate ?? Date()
        let excludedSources = Set(state.healthImportExcludedSources)

        Task {
            defer {
                let again = self.syncing.withLock { syncing in
                    defer { syncing = (false, false) }
                    return syncing.isWanted
                }
                if again {
                    self.syncAll(state: state, publisher: publisher)
                } else {
                    publisher.send(completion: .finished)
                }
            }

            do {
                if try await syncBloodGlucose(ownBundleID: ownBundleID, excludedSources: excludedSources) {
                    publisher.send(.bloodGlucoseSyncedFromHealth)
                }
            } catch {
                DirectLog.error("HealthKit blood glucose sync error: \(error.localizedDescription)")
            }

            // Nutrition sync
            do {
                try await syncRecentMeals(ownBundleID: ownBundleID, excludedSources: excludedSources, publisher: publisher)
                if let selectedDay, EntryLock.isLocked(selectedDay.start) {
                    try await addMissingMeals(of: selectedDay, ownBundleID: ownBundleID, excludedSources: excludedSources, publisher: publisher)
                }
            } catch {
                DirectLog.error("HealthKit nutrition sync error: \(error.localizedDescription)")
            }

            // Exercise sync
            do {
                let exercises = try await fetchExerciseSamples(dateRange: dateRange, ownBundleID: ownBundleID, excludedSources: excludedSources)
                if !exercises.isEmpty {
                    publisher.send(.addExerciseEntry(exerciseEntryValues: exercises))
                }
            } catch {
                DirectLog.error("HealthKit exercise sync error: \(error.localizedDescription)")
            }

            // Heart rate (uses HKStatisticsCollectionQuery, available since iOS 8)
            do {
                let series = try await fetchHourlyHeartRate(for: date)
                publisher.send(.setHeartRateSeries(heartRateSeries: series))
            } catch {
                DirectLog.error("HealthKit heart rate query error: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Private: Blood Glucose

    private func syncBloodGlucose(ownBundleID: String, excludedSources: Set<String>) async throws -> Bool {
        let now = Date()
        let samples = try await HealthBloodGlucose.samples(from: healthStore, ownBundleID: ownBundleID, excludedSources: excludedSources, now: now)
        let imported = try await DataStore.shared.importedBloodGlucoseIDs(since: HealthBloodGlucose.firstTime(now: now))
        let deleted = try await HealthBloodGlucose.deleted(among: imported, from: healthStore)
        return try await DataStore.shared.syncHealthBloodGlucose(samples: samples, deletedInHealth: deleted)
    }

    // MARK: - Heart Rate Only

    func queryHeartRate(state: DirectState, publisher: PassthroughSubject<DirectAction, DirectError>) {
        let date = state.selectedDate ?? Date()

        Task {
            defer { publisher.send(completion: .finished) }

            do {
                let series = try await fetchHourlyHeartRate(for: date)
                publisher.send(.setHeartRateSeries(heartRateSeries: series))
            } catch {
                DirectLog.error("HealthKit heart rate query error: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Private: Nutrition Fetch

    private static let anchorKey = "libre-direct.settings.health-meal-anchor"

    /// Imports the meals of the last 48 hours and follows what other apps corrected or deleted
    /// in Health since the last sync.
    private func syncRecentMeals(ownBundleID: String, excludedSources: Set<String>, publisher: PassthroughSubject<DirectAction, DirectError>) async throws {
        let now = Date()
        let firstTime = now.addingTimeInterval(-Double(EntryLock.hours) * 3600)
        // A meal moved here to a later time can still be corrected when its sample is older.
        let range = DateInterval(start: firstTime.addingTimeInterval(-24 * 3600), end: now)

        // Before the samples: a change between the two reads is then seen again next time.
        let (deleted, anchor) = try await fetchDeletedCarbs(from: range.start)
        let samples = try await fetchFoods(in: range, ownBundleID: ownBundleID, excludedSources: excludedSources)
        let deletedHere = DeletedHealthImports.ids()

        let sync = try await DataStore.shared.syncHealthMeals(in: range, samples: samples, deletedInHealth: deleted, now: now) {
            $0.apply(samples: samples, deletedInHealth: deleted, deletedHere: deletedHere, excludedSources: excludedSources, addingFrom: firstTime, now: now)
        }

        // Only now: if the app stops before, Health reports the deletions again.
        if let anchor, let data = try? NSKeyedArchiver.archivedData(withRootObject: anchor, requiringSecureCoding: true) {
            UserDefaults.standard.set(data, forKey: Self.anchorKey)
        }
        send(sync, to: publisher)
    }

    /// The meals of a past day, which are locked already.
    private func addMissingMeals(of day: DateInterval, ownBundleID: String, excludedSources: Set<String>, publisher: PassthroughSubject<DirectAction, DirectError>) async throws {
        let now = Date()
        let samples = try await fetchFoods(in: day, ownBundleID: ownBundleID, excludedSources: excludedSources)
        let deletedHere = DeletedHealthImports.ids()
        let sync = try await DataStore.shared.syncHealthMeals(in: day, samples: samples, now: now) {
            $0.apply(samples: samples, deletedHere: deletedHere, addingFrom: day.start, now: now)
        }
        send(sync, to: publisher)
    }

    private func send(_ sync: HealthMealSync, to publisher: PassthroughSubject<DirectAction, DirectError>) {
        let (added, updated, removed) = (sync.added, sync.updated, sync.removed)
        guard !added.isEmpty || !updated.isEmpty || !removed.isEmpty else { return }
        publisher.send(.mealsSyncedFromHealth(added: added, updated: updated, removed: removed))
    }

    /// Carb samples deleted in Health since the last sync.
    private func fetchDeletedCarbs(from start: Date) async throws -> (Set<UUID>, HKQueryAnchor?) {
        let anchor = UserDefaults.standard.data(forKey: Self.anchorKey)
            .flatMap { try? NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: $0) }
        let descriptor = HKAnchoredObjectQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(.dietaryCarbohydrates), predicate: HKQuery.predicateForSamples(withStart: start, end: nil))],
            anchor: anchor,
            limit: nil
        )
        let result = try await descriptor.result(for: healthStore)
        return (Set(result.deletedObjects.map(\.uuid)), result.newAnchor)
    }

    /// Carb samples of other apps with the nutrients logged for the same food.
    private func fetchFoods(in range: DateInterval, ownBundleID: String, excludedSources: Set<String>) async throws -> [HealthCarbs] {
        // Wider by the fuzzy match, so a second app's copy of a meal at the edge is seen with it.
        let predicate = HKQuery.predicateForSamples(withStart: range.start.addingTimeInterval(-300), end: range.end.addingTimeInterval(300))

        let carbs = try await fetchQuantities(.dietaryCarbohydrates, predicate: predicate).filter { sample in
            sample.sourceRevision.source.bundleIdentifier != ownBundleID
                && !excludedSources.contains(sample.sourceRevision.source.name)
        }
        guard !carbs.isEmpty else { return [] }

        // A nutrient without permission stays unknown and must not stop the carbs.
        var amounts: [HealthNutrient: [HealthAmount]] = [:]
        for nutrient in HealthNutrient.allCases {
            do {
                amounts[nutrient] = try await fetchQuantities(nutrient.identifier, predicate: predicate)
                    .map { HealthAmount($0, unit: nutrient.unit) }
            } catch {
                DirectLog.info("HealthKit \(nutrient) not read: \(error.localizedDescription)")
            }
        }

        var foods: [Set<UUID>] = []
        do {
            let descriptor = HKSampleQueryDescriptor(
                predicates: [.correlation(type: HKCorrelationType(.food), predicate: predicate)],
                sortDescriptors: [SortDescriptor(\.startDate)]
            )
            foods = try await descriptor.result(for: healthStore).map { Set($0.objects.map(\.uuid)) }
        } catch {
            DirectLog.info("HealthKit foods not read: \(error.localizedDescription)")
        }

        let nutrients = matchNutrients(to: carbs.map { HealthAmount($0, unit: .gram()) }, amounts: amounts, foods: foods)
        return carbs.map { HealthCarbs($0, nutrients: nutrients[$0.uuid] ?? HealthNutrients()) }
    }

    private func fetchQuantities(_ identifier: HKQuantityTypeIdentifier, predicate: NSPredicate) async throws -> [HKQuantitySample] {
        try await HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(identifier), predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)]
        ).result(for: healthStore)
    }

    // MARK: - Private: Exercise Fetch

    private func fetchExerciseSamples(dateRange: DateInterval, ownBundleID: String, excludedSources: Set<String> = []) async throws -> [ExerciseEntry] {
        let predicate = HKQuery.predicateForSamples(withStart: dateRange.start, end: dateRange.end)

        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        let workouts = try await descriptor.result(for: healthStore)

        let externalWorkouts = workouts.filter {
            $0.sourceRevision.source.bundleIdentifier != ownBundleID
                && !excludedSources.contains($0.sourceRevision.source.name)
        }

        guard !externalWorkouts.isEmpty else { return [] }

        // From the database: `state.exerciseEntryValues` is still empty on a cold launch.
        // The start time also finds workouts stored before they took Health's UUID.
        let existing = try await DataStore.shared.getExerciseEntries(
            in: DateInterval(start: dateRange.start.addingTimeInterval(-24 * 3600), end: dateRange.end.addingTimeInterval(60)),
            orWithIDs: externalWorkouts.map(\.uuid)
        )
        let knownIDs = Set(existing.map(\.id)).union(DeletedHealthImports.ids())
        var knownStarts = Set(existing.map(\.startTime)).union(DeletedHealthImports.workoutStarts())

        var exercises: [ExerciseEntry] = []
        for workout in externalWorkouts {
            let roundedStart = workout.startDate.toRounded(on: 1, .minute)
            if knownIDs.contains(workout.uuid) || !knownStarts.insert(roundedStart).inserted { continue }

            let duration = workout.duration / 60.0
            let calories = workout.statistics(for: HKQuantityType(.activeEnergyBurned))?
                .sumQuantity()?.doubleValue(for: .kilocalorie())
            let sourceName = workout.sourceRevision.source.name

            exercises.append(ExerciseEntry(
                id: workout.uuid,
                startTime: workout.startDate,
                endTime: workout.endDate,
                activityType: workout.workoutActivityType.displayName,
                durationMinutes: duration,
                activeCalories: calories,
                source: sourceName
            ))
        }

        return exercises
    }

    // MARK: - Private: Heart Rate

    private func fetchHourlyHeartRate(for date: Date) async throws -> [(Date, Double)] {
        let heartRateType = HKQuantityType(.heartRate)
        let startOfDay = Calendar.current.startOfDay(for: date)
        let endOfDay = startOfDay.addingTimeInterval(86400)

        let query = HKStatisticsCollectionQuery(
            quantityType: heartRateType,
            quantitySamplePredicate: HKQuery.predicateForSamples(withStart: startOfDay, end: endOfDay),
            options: .discreteAverage,
            anchorDate: startOfDay,
            intervalComponents: DateComponents(hour: 1)
        )

        return try await withCheckedThrowingContinuation { continuation in
            query.initialResultsHandler = { _, results, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }
                var hourlyRates: [(Date, Double)] = []
                results?.enumerateStatistics(from: startOfDay, to: endOfDay) { statistics, _ in
                    if let avg = statistics.averageQuantity() {
                        hourlyRates.append((statistics.startDate,
                                            avg.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))))
                    }
                }
                continuation.resume(returning: hourlyRates)
            }
            healthStore.execute(query)
        }
    }

    // MARK: - Helpers

    private func dateInterval(for state: DirectState) -> DateInterval {
        if let selectedDate = state.selectedDate,
           let nextDate = Calendar.current.date(byAdding: .day, value: +1, to: selectedDate) {
            return DateInterval(start: selectedDate.startOfDay, end: nextDate.startOfDay)
        } else {
            let end = Date()
            let start = end.addingTimeInterval(-Double(DirectConfig.lastChartHours) * 3600)
            return DateInterval(start: start, end: end)
        }
    }
}

// MARK: - HKWorkoutActivityType + displayName

extension HKWorkoutActivityType {
    var displayName: String {
        switch self {
        case .running: return "Running"
        case .cycling: return "Cycling"
        case .walking: return "Walking"
        case .swimming: return "Swimming"
        case .hiking: return "Hiking"
        case .yoga: return "Yoga"
        case .functionalStrengthTraining: return "Strength"
        case .traditionalStrengthTraining: return "Strength"
        case .highIntensityIntervalTraining: return "HIIT"
        case .elliptical: return "Elliptical"
        case .rowing: return "Rowing"
        case .stairClimbing: return "Stairs"
        case .dance: return "Dance"
        case .coreTraining: return "Core"
        case .cooldown: return "Cooldown"
        case .mixedCardio: return "Cardio"
        case .pilates: return "Pilates"
        default: return "Exercise"
        }
    }
}

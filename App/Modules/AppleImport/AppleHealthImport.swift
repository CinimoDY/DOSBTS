//
//  AppleHealthImport.swift
//  DOSBTSApp
//

import Combine
import Foundation
import HealthKit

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
    private var isSyncing = false
    private var backgroundDeliveryEnabled = false

    private var readPermissions: Set<HKObjectType> {
        Set([
            HKObjectType.quantityType(forIdentifier: .dietaryCarbohydrates)!,
            HKObjectType.quantityType(forIdentifier: .dietaryEnergyConsumed)!,
            HKObjectType.quantityType(forIdentifier: .dietaryProtein)!,
            HKObjectType.quantityType(forIdentifier: .dietaryFatTotal)!,
            HKObjectType.quantityType(forIdentifier: .heartRate)!,
            HKObjectType.quantityType(forIdentifier: .activeEnergyBurned)!,
            HKObjectType.workoutType(),
            // Chart Lab's night window (DMNC-1506). Included here so enabling
            // Apple Health import asks for it in the same prompt; the lab also
            // completes the grant on its own for users who opted in earlier.
            HKCategoryType(.sleepAnalysis),
        ])
    }

    func requestAccess(completionHandler: @escaping (_ granted: Bool) -> Void) {
        healthStore.requestAuthorization(toShare: nil, read: readPermissions) { granted, error in
            if let error = error {
                DirectLog.error("HealthKit import authorization error: \(error.localizedDescription)")
            }
            completionHandler(granted)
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

    func syncAll(state: DirectState, publisher: PassthroughSubject<DirectAction, DirectError>) {
        guard !isSyncing else {
            publisher.send(completion: .finished)
            return
        }
        isSyncing = true

        let dateRange = dateInterval(for: state)
        let ownBundleID = Bundle.main.bundleIdentifier ?? ""
        let date = state.selectedDate ?? Date()
        let excludedSources = Set(state.healthImportExcludedSources)

        Task {
            defer {
                self.isSyncing = false
                publisher.send(completion: .finished)
            }

            // Nutrition sync
            do {
                let meals = try await fetchNutritionSamples(dateRange: dateRange, ownBundleID: ownBundleID, excludedSources: excludedSources)
                if !meals.isEmpty {
                    publisher.send(.addMealEntry(mealEntryValues: meals))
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

    private func fetchNutritionSamples(dateRange: DateInterval, ownBundleID: String, excludedSources: Set<String> = []) async throws -> [MealEntry] {
        let carbType = HKQuantityType(.dietaryCarbohydrates)
        // Wider by the fuzzy match, so a second app's copy of a meal at the edge is seen with it.
        let predicate = HKQuery.predicateForSamples(withStart: dateRange.start.addingTimeInterval(-300), end: dateRange.end.addingTimeInterval(300))

        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: carbType, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        let samples = try await descriptor.result(for: healthStore)

        // Filter out our own exports and excluded sources
        let externalSamples = samples.filter { sample in
            sample.sourceRevision.source.bundleIdentifier != ownBundleID
                && !excludedSources.contains(sample.sourceRevision.source.name)
        }

        guard !externalSamples.isEmpty else { return [] }

        // From the database: `state.mealEntryValues` is still empty on a cold launch.
        // The margin covers the fuzzy match at the edges of the range.
        let existingMeals = try await DataStore.shared.getMealEntries(
            in: DateInterval(start: dateRange.start.addingTimeInterval(-600), end: dateRange.end.addingTimeInterval(600)),
            orWithIDs: externalSamples.map(\.uuid)
        )

        return newImportedMeals(from: externalSamples.map(HealthCarbs.init), existingMeals: existingMeals, deletedIDs: DeletedHealthImports.ids())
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

// MARK: - Imported meals

/// What an import needs from a carb sample. A struct because the source of an
/// `HKQuantitySample` cannot be set, so tests could not tell two apps apart.
struct HealthCarbs {
    let uuid: UUID
    let syncIdentifier: String?
    let sourceID: String
    let sourceName: String
    let date: Date
    let grams: Double

    /// The same food as far as Health can tell: within 5 minutes and 0.1 g.
    func matches(date otherDate: Date, grams otherGrams: Double?) -> Bool {
        guard let otherGrams else { return false }
        return abs(otherDate.timeIntervalSince(date)) < 300 && abs(otherGrams - grams) < 0.1
    }
}

extension HealthCarbs {
    init(_ sample: HKQuantitySample) {
        uuid = sample.uuid
        syncIdentifier = sample.metadata?[HKMetadataKeySyncIdentifier] as? String
        sourceID = sample.sourceRevision.source.bundleIdentifier
        sourceName = sample.sourceRevision.source.name
        date = sample.startDate
        grams = sample.quantity.doubleValue(for: .gram())
    }
}

/// Entries the user deleted. Their samples are still in Health, so the next sync would
/// bring them back.
enum DeletedHealthImports {
    private static let key = "libre-direct.settings.deleted-health-imports"
    private static let limit = 500

    static func ids(in defaults: UserDefaults = .standard) -> Set<UUID> {
        Set((defaults.stringArray(forKey: key) ?? []).compactMap(UUID.init(uuidString:)))
    }

    /// Workouts stored before they took Health's UUID can only be known by their start.
    static func workoutStarts(in defaults: UserDefaults = .standard) -> Set<Date> {
        Set((defaults.stringArray(forKey: key) ?? []).compactMap(TimeInterval.init).map(Date.init(timeIntervalSince1970:)))
    }

    static func add(_ id: UUID, to defaults: UserDefaults = .standard) {
        add(id.uuidString, to: defaults)
    }

    static func addWorkout(startingAt start: Date, to defaults: UserDefaults = .standard) {
        add(String(start.toRounded(on: 1, .minute).timeIntervalSince1970), to: defaults)
    }

    private static func add(_ entry: String, to defaults: UserDefaults) {
        let stored = (defaults.stringArray(forKey: key) ?? []).filter { $0 != entry }
        defaults.set(Array((stored + [entry]).suffix(limit)), forKey: key)
    }
}

/// Turns carb samples from other apps into meals, skipping those already stored or deleted.
/// The meal takes the sample's UUID, so an imported meal is still recognised after
/// the user changes its carbs or time.
func newImportedMeals(from samples: [HealthCarbs], existingMeals: [MealEntry], deletedIDs: Set<UUID> = []) -> [MealEntry] {
    let existingIDs = Set(existingMeals.map { $0.id.uuidString }).union(deletedIDs.map(\.uuidString))

    // Stored samples as Health has them: the meal may have been edited since, and a second
    // app's copy would no longer match it.
    let stored = samples.filter { existingIDs.contains($0.uuid.uuidString) }
    var accepted: [HealthCarbs] = []
    for sample in samples {
        if existingIDs.contains(sample.uuid.uuidString) { continue }

        if let syncID = sample.syncIdentifier, existingIDs.contains(syncID) { continue }

        if existingMeals.contains(where: { sample.matches(date: $0.timestamp, grams: $0.carbsGrams) }) { continue }

        // Two apps often both report one meal. Two alike from one app are two servings.
        if (stored + accepted).contains(where: { $0.sourceID != sample.sourceID && sample.matches(date: $0.date, grams: $0.grams) }) { continue }

        accepted.append(sample)
    }

    return accepted.map {
        MealEntry(id: $0.uuid, timestamp: $0.date, mealDescription: $0.sourceName, carbsGrams: $0.grams, isImported: true)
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

//
//  MealImpactStore.swift
//  DOSBTSApp
//

import Combine
import Foundation
import GRDB

func mealImpactStoreMiddleware() -> Middleware<DirectState, DirectAction> {
    return { state, action, _ in
        switch action {
        case .startup:
            DataStore.shared.createMealImpactTable()
            return Empty().eraseToAnyPublisher()

        case .setAppState(appState: let appState):
            guard appState == .active else {
                return Empty().eraseToAnyPublisher()
            }
            // Retroactive scan: compute impacts for meals that have completed their 2hr window
            return DataStore.shared.computePendingMealImpacts().flatMap { _ in
                Just(DirectAction.loadScoredPersonalFoods)
                    .setFailureType(to: DirectError.self)
            }.eraseToAnyPublisher()

        // Cross-middleware: .addSensorGlucose is also handled by SensorConnector,
        // GlucoseNotification, IOBMiddleware, WidgetCenter, and others
        case .addSensorGlucose:
            // Incremental: check if any meals just completed their 2hr window
            return DataStore.shared.computePendingMealImpacts().flatMap { _ in
                Just(DirectAction.loadScoredPersonalFoods)
                    .setFailureType(to: DirectError.self)
            }.eraseToAnyPublisher()

        // Cross-middleware: MealStore also handles .deleteMealEntry
        // Cascade delete: remove MealImpact when meal is deleted
        case .deleteMealEntry(mealEntry: let mealEntry):
            DataStore.shared.deleteMealImpact(byMealEntryId: mealEntry.id)

        // Cross-middleware: MealStore also handles .updateMealEntry
        // A meal at another time has another 2 hours after it: score it again.
        case .updateMealEntry(mealEntry: let mealEntry):
            DataStore.shared.deleteMealImpact(ofMovedMeal: mealEntry)

        case .mealsSyncedFromHealth(added: _, updated: let updated, removed: let removed):
            removed.forEach { DataStore.shared.deleteMealImpact(byMealEntryId: $0.id) }
            updated.forEach { DataStore.shared.deleteMealImpact(ofMovedMeal: $0) }

        default:
            break
        }

        return Empty().eraseToAnyPublisher()
    }
}

// MARK: - DataStore + MealImpact

private extension DataStore {
    func createMealImpactTable() {
        guard let dbQueue = dbQueue else { return }
        do {
            try dbQueue.write { db in
                try db.create(table: MealImpact.Table, ifNotExists: true) { t in
                    t.column(MealImpact.Columns.id.name, .text).primaryKey()
                    t.column(MealImpact.Columns.mealEntryId.name, .text).notNull().unique()
                    t.column(MealImpact.Columns.baselineGlucose.name, .integer)
                    t.column(MealImpact.Columns.peakGlucose.name, .integer).notNull()
                    t.column(MealImpact.Columns.deltaMgDL.name, .integer).notNull()
                    t.column(MealImpact.Columns.timeToPeakMinutes.name, .integer).notNull()
                    t.column(MealImpact.Columns.isClean.name, .boolean).notNull()
                    t.column(MealImpact.Columns.timestamp.name, .date).notNull().indexed()
                }
            }

            var migrator = DatabaseMigrator()
            migrator.registerMigration("Late meal bolus is no clean meal") { db in
                try MealImpact.removeThoseWithLateBolus(from: db)
            }
            try migrator.migrate(dbQueue)
        } catch {
            DirectLog.error("\(error)")
        }
    }

    func computePendingMealImpacts() -> Future<Void, DirectError> {
        return Future { promise in
            guard let dbQueue = self.dbQueue else {
                promise(.success(()))
                return
            }

            dbQueue.asyncWrite({ db in
                // Find meals whose 2hr window has elapsed and that don't have a MealImpact yet
                // Lower bound (30 days) prevents unbounded historical scans on every glucose reading
                let twoHoursAgo = Date().addingTimeInterval(-2 * 60 * 60)
                let thirtyDaysAgo = Date().addingTimeInterval(-30 * 24 * 60 * 60)

                let pendingMeals = try MealEntry
                    .filter(Column(MealEntry.Columns.timestamp.name) >= thirtyDaysAgo)
                    .filter(Column(MealEntry.Columns.timestamp.name) <= twoHoursAgo)
                    .filter(sql: """
                        \(MealEntry.Columns.id.name) NOT IN (
                            SELECT \(MealImpact.Columns.mealEntryId.name) FROM \(MealImpact.Table)
                        )
                    """)
                    .fetchAll(db)

                for meal in pendingMeals {
                    // Per-meal savepoint: a failure on one meal doesn't roll back others
                    do { try db.inSavepoint {
                    // Get glucose readings in the 2hr window after meal
                    let windowEnd = meal.timestamp.addingTimeInterval(2 * 60 * 60)
                    let glucoseReadings = try SensorGlucose
                        .filter(Column(SensorGlucose.Columns.timestamp.name) >= meal.timestamp)
                        .filter(Column(SensorGlucose.Columns.timestamp.name) <= windowEnd)
                        .order(Column(SensorGlucose.Columns.timestamp.name))
                        .fetchAll(db)

                    // Need at least 4 readings (R13 threshold)
                    guard glucoseReadings.count >= 4 else { return .rollback }

                    // Find baseline: closest reading before meal within 15 min
                    let baselineStart = meal.timestamp.addingTimeInterval(-15 * 60)
                    let baselineReading = try SensorGlucose
                        .filter(Column(SensorGlucose.Columns.timestamp.name) >= baselineStart)
                        .filter(Column(SensorGlucose.Columns.timestamp.name) < meal.timestamp)
                        .order(Column(SensorGlucose.Columns.timestamp.name).desc)
                        .fetchOne(db)

                    let baselineGlucose = baselineReading?.glucoseValue
                    let referenceGlucose: Int
                    if let baseline = baselineGlucose {
                        referenceGlucose = baseline
                    } else {
                        referenceGlucose = glucoseReadings[0].glucoseValue
                    }

                    // Find peak glucose in the window
                    guard let peakReading = glucoseReadings.max(by: { $0.glucoseValue < $1.glucoseValue }) else { return .rollback }
                    let peakGlucose = peakReading.glucoseValue
                    let deltaMgDL = peakGlucose - referenceGlucose
                    let timeToPeakMinutes = Int(peakReading.timestamp.timeIntervalSince(meal.timestamp) / 60)

                    // Filtered by type in Swift: InsulinType is Codable, not SQL-filterable.
                    let confounderStart = meal.timestamp.addingTimeInterval(-MealConfounders.window)
                    let isClean = try detectMealConfounders(
                        meal: meal,
                        insulinDeliveryValues: InsulinDelivery
                            .filter(Column(InsulinDelivery.Columns.starts.name) >= confounderStart)
                            .filter(Column(InsulinDelivery.Columns.starts.name) <= windowEnd)
                            .fetchAll(db),
                        exerciseEntryValues: ExerciseEntry
                            .filter(Column(ExerciseEntry.Columns.startTime.name) <= windowEnd)
                            .filter(Column(ExerciseEntry.Columns.endTime.name) >= meal.timestamp)
                            .fetchAll(db),
                        mealEntryValues: MealEntry
                            .filter(Column(MealEntry.Columns.timestamp.name) >= confounderStart)
                            .filter(Column(MealEntry.Columns.timestamp.name) <= windowEnd)
                            .fetchAll(db)
                    ).isClean

                    let impact = MealImpact(
                        mealEntryId: meal.id,
                        baselineGlucose: baselineGlucose,
                        peakGlucose: peakGlucose,
                        deltaMgDL: deltaMgDL,
                        timeToPeakMinutes: timeToPeakMinutes,
                        isClean: isClean,
                        timestamp: meal.timestamp
                    )

                    // insertOrIgnore prevents duplicates (UNIQUE on mealEntryId)
                    try impact.insert(db, onConflict: .ignore)

                    // PersonalFood glycemic scoring: update rolling average for clean observations
                    if isClean, let sessionId = meal.analysisSessionId {
                        let personalFoods = try PersonalFood
                            .filter(Column(PersonalFood.Columns.analysisSessionId.name) == sessionId.uuidString.uppercased())
                            .fetchAll(db)

                        for food in personalFoods {
                            let oldAvg = food.avgDeltaMgDL ?? 0.0
                            let oldCount = food.observationCount
                            let newAvg = ((oldAvg * Double(oldCount)) + Double(deltaMgDL)) / Double(oldCount + 1)

                            try db.execute(
                                sql: """
                                    UPDATE \(PersonalFood.Table)
                                    SET \(PersonalFood.Columns.avgDeltaMgDL.name) = ?,
                                        \(PersonalFood.Columns.observationCount.name) = ?,
                                        \(PersonalFood.Columns.lastScoredDate.name) = ?
                                    WHERE \(PersonalFood.Columns.id.name) = ?
                                """,
                                arguments: [newAvg, oldCount + 1, Date(), food.id.uuidString.uppercased()]
                            )
                        }
                    }
                    return .commit
                    } } catch { DirectLog.error("MealImpact computation skipped for meal \(meal.id): \(error)") }
                }
            }, completion: { _, result in
                switch result {
                case .success:
                    promise(.success(()))
                case .failure(let error):
                    DirectLog.error("MealImpact computation failed: \(error)")
                    promise(.success(())) // Silent failure — don't block glucose processing
                }
            })
        }
    }

    func deleteMealImpact(byMealEntryId mealEntryId: UUID) {
        guard let dbQueue = dbQueue else { return }
        do {
            try dbQueue.write { db in
                try db.execute(
                    sql: "DELETE FROM \(MealImpact.Table) WHERE \(MealImpact.Columns.mealEntryId.name) = ?",
                    arguments: [mealEntryId.uuidString.uppercased()]
                )
            }
        } catch {
            DirectLog.error("\(error)")
        }
    }

    /// Does nothing unless the meal's time changed. A clean score is also taken back out of
    /// the foods' averages, since the new one will be added.
    func deleteMealImpact(ofMovedMeal meal: MealEntry) {
        guard let dbQueue = dbQueue else { return }
        do {
            try dbQueue.write { db in
                guard let impact = try MealImpact
                    .filter(Column(MealImpact.Columns.mealEntryId.name) == meal.id.uuidString.uppercased())
                    .fetchOne(db),
                    abs(impact.timestamp.timeIntervalSince(meal.timestamp)) > 1 else { return }
                try impact.remove(of: meal, from: db)
            }
        } catch {
            DirectLog.error("\(error)")
        }
    }
}

extension MealImpact {
    /// A clean score is also taken back out of the foods' averages.
    func remove(of meal: MealEntry, from db: Database) throws {
        try MealImpact
            .filter(Column(MealImpact.Columns.mealEntryId.name) == meal.id.uuidString.uppercased())
            .deleteAll(db)

        guard isClean, let sessionId = meal.analysisSessionId else { return }
        try db.execute(
            sql: """
                UPDATE \(PersonalFood.Table)
                SET \(PersonalFood.Columns.avgDeltaMgDL.name) = CASE WHEN \(PersonalFood.Columns.observationCount.name) > 1
                        THEN (\(PersonalFood.Columns.avgDeltaMgDL.name) * \(PersonalFood.Columns.observationCount.name) - ?) / (\(PersonalFood.Columns.observationCount.name) - 1)
                        ELSE NULL END,
                    \(PersonalFood.Columns.observationCount.name) = \(PersonalFood.Columns.observationCount.name) - 1
                WHERE \(PersonalFood.Columns.analysisSessionId.name) = ? AND \(PersonalFood.Columns.observationCount.name) > 0
            """,
            arguments: [Double(deltaMgDL), sessionId.uuidString.uppercased()]
        )
    }

    /// Scores from before a late meal bolus counted against a meal. Those of the last 30 days
    /// are worked out again, as not clean.
    static func removeThoseWithLateBolus(from db: Database) throws {
        // A new install has nothing to correct.
        guard try [MealEntry.Table, InsulinDelivery.Table, PersonalFood.Table].allSatisfy({ try db.tableExists($0) }) else { return }

        let doseTime = Column(InsulinDelivery.Columns.starts.name)
        for impact in try MealImpact.filter(Column(MealImpact.Columns.isClean.name) == true).fetchAll(db) {
            guard let meal = try MealEntry
                .filter(Column(MealEntry.Columns.id.name) == impact.mealEntryId.uuidString.uppercased())
                .fetchOne(db) else { continue }
            let doses = try InsulinDelivery
                .filter(doseTime >= meal.timestamp && doseTime <= meal.timestamp.addingTimeInterval(MealConfounders.window))
                .fetchAll(db)
                .filter { $0.type != .correctionBolus }
            if !detectMealConfounders(meal: meal, insulinDeliveryValues: doses, exerciseEntryValues: [], mealEntryValues: []).isClean {
                try impact.remove(of: meal, from: db)
            }
        }
    }
}

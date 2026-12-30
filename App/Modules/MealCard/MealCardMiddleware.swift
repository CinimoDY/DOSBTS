//
//  MealCardMiddleware.swift
//  DOSBTSApp
//

import Combine
import Foundation
import GRDB

/// Reads everything around one meal when its card opens.
func mealCardMiddleware() -> Middleware<DirectState, DirectAction> {
    return { state, action, _ in
        switch action {
        case .loadMealCard(meal: let meal, isRefresh: let isRefresh):
            let known = isRefresh ? state.mealCard.flatMap { $0.mealID == meal.id ? $0 : nil } : nil
            return DataStore.shared.getMealCard(of: meal, known: known)
                .catch { error -> Just<MealCard> in
                    DirectLog.error("Meal card failed: \(error)")
                    return Just(MealCard(mealID: meal.id, around: nil, pastRises: PastRises(rises: []), usualRise: nil))
                }
                .map { DirectAction.setMealCard(card: $0) }
                .setFailureType(to: DirectError.self)
                .eraseToAnyPublisher()

        default:
            break
        }

        return Empty().eraseToAnyPublisher()
    }
}

private extension DataStore {
    func getMealCard(of meal: MealEntry, known: MealCard?) -> Future<MealCard, DirectError> {
        return Future { promise in
            guard let dbQueue = self.dbQueue else {
                promise(.failure(.withMessage("Meal card: database unavailable")))
                return
            }

            dbQueue.asyncRead { asyncDB in
                do {
                    promise(.success(try MealCard.load(of: meal, known: known, from: asyncDB.get())))
                } catch {
                    promise(.failure(.withError(error)))
                }
            }
        }
    }
}

extension MealCard {
    /// `known`: the earlier meals were read already, and a new reading doesn't change them.
    static func load(of meal: MealEntry, known: MealCard?, from db: Database) throws -> MealCard {
        MealCard(
            mealID: meal.id,
            around: try .load(meal, from: db),
            pastRises: try known?.pastRises ?? .load(of: meal, from: db),
            usualRise: try known.map(\.usualRise) ?? .load(before: meal, from: db)
        )
    }
}

extension MealSurroundings {
    /// Read for this meal alone: what a screen holds stops at midnight, and a late dinner doesn't.
    static func load(_ meal: MealEntry, from db: Database) throws -> MealSurroundings {
        let start = meal.timestamp.addingTimeInterval(-MealConfounders.window)
        let end = meal.timestamp.addingTimeInterval(MealConfounders.window)
        let mealTime = Column(MealEntry.Columns.timestamp.name)
        let doseTime = Column(InsulinDelivery.Columns.starts.name)

        return MealSurroundings(
            meal: meal,
            readings: try readings(around: meal, from: db),
            insulin: try InsulinDelivery.filter(doseTime >= start && doseTime <= end).fetchAll(db),
            exercise: try ExerciseEntry
                .filter(Column(ExerciseEntry.Columns.endTime.name) >= start && Column(ExerciseEntry.Columns.startTime.name) <= end)
                .fetchAll(db),
            meals: try MealEntry.filter(mealTime >= start && mealTime <= end).fetchAll(db)
        )
    }

    static func readings(around meal: MealEntry, lead: TimeInterval = MealCurve.lead, tail: TimeInterval = MealCurve.tail, from db: Database) throws -> [SensorGlucose] {
        let time = Column(SensorGlucose.Columns.timestamp.name)
        return try SensorGlucose
            .filter(time >= meal.timestamp.addingTimeInterval(-lead) && time <= meal.timestamp.addingTimeInterval(tail))
            .order(time)
            .fetchAll(db)
    }
}

extension PastRises {
    private static let days = 90
    /// Looked at to find `shown` clean ones.
    private static let candidates = 12

    static func load(of meal: MealEntry, from db: Database) throws -> PastRises {
        let mealTime = Column(MealEntry.Columns.timestamp.name)
        // Compared in Swift: SQLite folds ASCII only.
        let earlier = try MealEntry
            .filter(mealTime < meal.timestamp && mealTime >= meal.timestamp.addingTimeInterval(-Double(days) * 24 * 60 * 60))
            .order(mealTime.desc)
            .fetchAll(db)

        var rises: [Int] = []
        for past in same(as: meal, among: earlier).prefix(candidates) where rises.count < shown {
            let around = try MealSurroundings.load(past, from: db)
            if case .rise(let rise) = MealResult(meal: past, around: around) {
                rises.append(rise)
            }
        }
        return PastRises(rises: rises)
    }
}

extension UsualRise {
    private static let days = 30
    /// Newest first. The readings of more meals would hold up the database.
    private static let mealLimit = 40

    static func load(before meal: MealEntry, from db: Database) throws -> UsualRise? {
        let start = meal.timestamp.addingTimeInterval(-Double(days) * 24 * 60 * 60)
        let listStart = start.addingTimeInterval(-MealConfounders.window)
        let listEnd = meal.timestamp.addingTimeInterval(MealConfounders.window)
        let mealTime = Column(MealEntry.Columns.timestamp.name)
        let doseTime = Column(InsulinDelivery.Columns.starts.name)

        let meals = try MealEntry.filter(mealTime >= listStart && mealTime <= listEnd).order(mealTime.desc).fetchAll(db)
        let insulin = try InsulinDelivery.filter(doseTime >= listStart && doseTime <= listEnd).fetchAll(db)
        let exercise = try ExerciseEntry
            .filter(Column(ExerciseEntry.Columns.endTime.name) >= listStart && Column(ExerciseEntry.Columns.startTime.name) <= listEnd)
            .fetchAll(db)

        // Sugar against a low starts low and is meant to rise.
        let treatments = Set(try TreatmentEvent
            .filter(Column(TreatmentEvent.Columns.treatmentLoggedAt.name) >= listStart)
            .fetchAll(db).map(\.mealEntryId))

        let candidates = meals.lazy.filter { past in
            past.timestamp >= start && past.timestamp < meal.timestamp
                && past.carbsGrams != 0 && !treatments.contains(past.id)
                && detectMealConfounders(meal: past, insulinDeliveryValues: insulin, exerciseEntryValues: exercise, mealEntryValues: meals).isClean
        }.prefix(mealLimit)

        return UsualRise(rises: try candidates.compactMap { past in
            let readings = try MealSurroundings.readings(around: past, lead: ResponseKernel.mealLeadSeconds, tail: ResponseKernel.mealLagSeconds, from: db)
            guard let curve = MealCurve.build(meal: past, readings: readings), !curve.isInProgress else { return nil }
            return curve.change
        })
    }
}

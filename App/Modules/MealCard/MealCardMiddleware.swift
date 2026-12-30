//
//  MealCardMiddleware.swift
//  DOSBTSApp
//

import Combine
import Foundation
import GRDB

/// Reads everything around one meal when its card opens.
func mealCardMiddleware() -> Middleware<DirectState, DirectAction> {
    return { _, action, _ in
        switch action {
        case .loadMealCard(meal: let meal):
            return DataStore.shared.getMealCard(of: meal)
                .catch { error -> Just<MealCard> in
                    DirectLog.error("Meal card failed: \(error)")
                    return Just(MealCard(mealID: meal.id, around: nil, pastRises: PastRises(rises: [])))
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
    func getMealCard(of meal: MealEntry) -> Future<MealCard, DirectError> {
        return Future { promise in
            guard let dbQueue = self.dbQueue else {
                promise(.failure(.withMessage("Meal card: database unavailable")))
                return
            }

            dbQueue.asyncRead { asyncDB in
                do {
                    promise(.success(try MealCard.load(of: meal, from: asyncDB.get())))
                } catch {
                    promise(.failure(.withError(error)))
                }
            }
        }
    }
}

extension MealCard {
    static func load(of meal: MealEntry, from db: Database) throws -> MealCard {
        MealCard(mealID: meal.id, around: try .load(meal, from: db), pastRises: try .load(of: meal, from: db))
    }
}

extension MealSurroundings {
    /// Read for this meal alone: what a screen holds stops at midnight, and a late dinner doesn't.
    static func load(_ meal: MealEntry, from db: Database) throws -> MealSurroundings {
        let start = meal.timestamp.addingTimeInterval(-MealConfounders.window)
        let end = meal.timestamp.addingTimeInterval(MealConfounders.window)
        let mealTime = Column(MealEntry.Columns.timestamp.name)
        let doseTime = Column(InsulinDelivery.Columns.starts.name)
        let time = Column(SensorGlucose.Columns.timestamp.name)

        let readings = try SensorGlucose
            .filter(time >= meal.timestamp.addingTimeInterval(-MealCurve.lead) && time <= meal.timestamp.addingTimeInterval(MealCurve.tail))
            .order(time)
            .fetchAll(db)
        return MealSurroundings(
            curve: .build(meal: meal, readings: readings),
            confounders: detectMealConfounders(
                meal: meal,
                insulinDeliveryValues: try InsulinDelivery.filter(doseTime >= start && doseTime <= end).fetchAll(db),
                exerciseEntryValues: try ExerciseEntry
                    .filter(Column(ExerciseEntry.Columns.endTime.name) >= meal.timestamp && Column(ExerciseEntry.Columns.startTime.name) <= end)
                    .fetchAll(db),
                mealEntryValues: try MealEntry.filter(mealTime >= start && mealTime <= end).fetchAll(db)
            )
        )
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

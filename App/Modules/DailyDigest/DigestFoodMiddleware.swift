//
//  DigestFoodMiddleware.swift
//  DOSBTSApp
//
//  On-demand loader for the Digest's food day and week grid. Separate from
//  `.loadDailyDigest` on purpose: that one recomputes today's digest without its
//  stored insight, and a nil insight starts a paid AI call.
//

import Combine
import Foundation
import GRDB

/// The food and the day's glucose, plus the day's events for the timeline.
typealias DigestFoodLoader = (Date, GlucoseLimits) -> AnyPublisher<(DigestFood, DailyDigestEvents), DirectError>

func digestFoodMiddleware() -> Middleware<DirectState, DirectAction> {
    digestFoodMiddleware { date, limits in
        Publishers.Zip(DataStore.shared.getDigestFood(date: date, limits: limits), DataStore.shared.getDailyEvents(date: date))
            .map { ($0, $1) }
            .eraseToAnyPublisher()
    }
}

/// Internal so the tests can run it without a database.
func digestFoodMiddleware(load: @escaping DigestFoodLoader) -> Middleware<DirectState, DirectAction> {
    return { state, action, _ in
        switch action {
        case .loadDigestFood(date: let date):
            // DigestView asks again when the app becomes active.
            guard state.appState == .active else {
                break
            }

            // The day profile, not the active one: the same day must read the same at night.
            return load(date, GlucoseLimits(low: state.dayAlarmLow, high: state.dayAlarmHigh))
                .map { DirectAction.setDigestFood(food: $0, events: $1) }
                .catch { error -> Just<DirectAction> in
                    DirectLog.error("Digest food load failed: \(error)")
                    return Just(.setDigestFood(food: DigestFood(date: date.startOfDay, content: nil), events: nil))
                }
                .setFailureType(to: DirectError.self)
                .eraseToAnyPublisher()

        default:
            break
        }

        return Empty().eraseToAnyPublisher()
    }
}

// MARK: - DataStore + DigestFood

private extension DataStore {
    /// One read. Meals reach back over the usual's lookback (which covers the
    /// week) and, like the readings, 2 hours past the day, so a meal at 23:30
    /// still gets its full window and sees a meal after midnight.
    func getDigestFood(date: Date, limits: GlucoseLimits) -> Future<DigestFood, DirectError> {
        return Future { promise in
            let day = date.startOfDay
            guard let dbQueue = self.dbQueue,
                  let endOfDay = Calendar.current.date(byAdding: .day, value: 1, to: day),
                  let firstMealDay = Calendar.current.date(byAdding: .day, value: -FoodDay.usualLookbackDays, to: day)
            else {
                promise(.failure(.withMessage("DigestFood: no database or calendar arithmetic failed")))
                return
            }

            dbQueue.asyncRead { asyncDB in
                do {
                    let db = try asyncDB.get()

                    let meals = try MealEntry
                        .filter(Column(MealEntry.Columns.timestamp.name) >= firstMealDay)
                        .filter(Column(MealEntry.Columns.timestamp.name) <= endOfDay.addingTimeInterval(ResponseKernel.mealLagSeconds))
                        .order(Column(MealEntry.Columns.timestamp.name))
                        .fetchAll(db)

                    let readings = try SensorGlucose
                        .filter(Column(SensorGlucose.Columns.timestamp.name) >= day.addingTimeInterval(-ResponseKernel.mealLeadSeconds))
                        .filter(Column(SensorGlucose.Columns.timestamp.name) <= endOfDay.addingTimeInterval(ResponseKernel.mealLagSeconds + FoodDay.lastReadingGrace))
                        .order(Column(SensorGlucose.Columns.timestamp.name))
                        .fetchAll(db)

                    let insulin = try InsulinDelivery
                        .filter(Column(InsulinDelivery.Columns.starts.name) >= day)
                        .filter(Column(InsulinDelivery.Columns.starts.name) < endOfDay)
                        .fetchAll(db)

                    promise(.success(DigestFood(date: day, content: DigestFood.Content(
                        day: FoodDay.build(date: day, meals: meals, readings: readings, now: Date()),
                        week: FoodWeek.build(endingOn: day, meals: meals),
                        insulinUnits: insulin.map(\.units).reduce(0, +),
                        glucose: DayGlucose.build(date: day, readings: readings, limits: limits)
                    ))))
                } catch {
                    promise(.failure(.withError(error)))
                }
            }
        }
    }
}

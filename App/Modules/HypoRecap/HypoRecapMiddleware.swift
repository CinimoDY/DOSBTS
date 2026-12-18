//
//  HypoRecapMiddleware.swift
//  DOSBTSApp
//
//  On-demand loader for the Hypo Recap, same cold path as the Ratio Lab:
//  HypoRecapView.onAppear → .loadHypoLows → ONE asyncRead → .setHypoLows.
//  It always loads 90 days; the view narrows to 30, so switching the period
//  needs no second read.
//

import Combine
import Foundation
import GRDB

func hypoRecapMiddleware() -> Middleware<DirectState, DirectAction> {
    return { state, action, _ in
        switch action {
        case .loadHypoLows:
            guard state.appState == .active else {
                break
            }

            // On a read error fall back to no lows: the view treats nil as
            // loading and would otherwise spin forever.
            return DataStore.shared.getHypoLows(days: HypoRecapPeriod.longest.rawValue) { date in
                state.alarmLow(at: date)
            }
            .map { DirectAction.setHypoLows(lows: $0) }
            .catch { error -> Just<DirectAction> in
                DirectLog.error("Hypo recap load failed: \(error)")
                return Just(.setHypoLows(lows: []))
            }
            .setFailureType(to: DirectError.self)
            .eraseToAnyPublisher()

        default:
            break
        }

        return Empty().eraseToAnyPublisher()
    }
}

private extension DirectState {
    /// The low limit of the alarm profile that applies at `date`'s time of day.
    func alarmLow(at date: Date) -> Int {
        let profile = resolveActiveAlarmProfile(
            at: date,
            nightStartHour: nightStartHour,
            nightStartMinute: nightStartMinute,
            nightEndHour: nightEndHour,
            nightEndMinute: nightEndMinute
        )
        return profile == .night ? nightAlarmLow : dayAlarmLow
    }
}

private extension DataStore {
    func getHypoLows(days: Int, lowLimit: @escaping (Date) -> Int) -> Future<[HypoLow], DirectError> {
        return Future { promise in
            guard let dbQueue = self.dbQueue else {
                promise(.success([]))
                return
            }

            dbQueue.asyncRead { asyncDB in
                do {
                    let db = try asyncDB.get()
                    let now = Date()

                    let events = try TreatmentEvent
                        .filter(TreatmentEvent.Columns.treatmentLoggedAt >= now.addingTimeInterval(-Double(days) * 24 * 60 * 60))
                        .fetchAll(db)

                    // Time, name and grams come from the meal entry: it carries later
                    // corrections, and an undone treatment has no meal entry left.
                    let mealIDs = events.map(\.mealEntryId.uuidString)
                    let treatments = try MealEntry
                        .filter(mealIDs.contains(MealEntry.Columns.id))
                        .fetchAll(db)
                        .map { HypoTreatment(eatenAt: $0.timestamp, food: $0.mealDescription, grams: $0.carbsGrams) }

                    let lows = try HypoRecap.lows(from: treatments, now: now, lowLimit: lowLimit) { window in
                        try SensorGlucose
                            .filter(SensorGlucose.Columns.timestamp >= window.start && SensorGlucose.Columns.timestamp <= window.end)
                            .order(SensorGlucose.Columns.timestamp)
                            .fetchAll(db)
                    }
                    promise(.success(lows))
                } catch {
                    promise(.failure(.withError(error)))
                }
            }
        }
    }
}

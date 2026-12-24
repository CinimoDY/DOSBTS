//
//  MissedBolusMiddleware.swift
//  DOSBTS
//

import Combine
import Foundation
import UserNotifications

// MARK: - Constants

private let nudgeNotificationBase = "missed-bolus-nudge"
private let graceIntervalSeconds: Double = 20 * 60
private let mealTimeKey = "mealTimestamp"

/// Doses to check a meal against. `insulinDeliveryValues` holds only the selected day,
/// `iobDeliveries` always has the recent ones.
private func recentDeliveries(_ state: DirectState) -> [InsulinDelivery] {
    let shown = Set(state.insulinDeliveryValues.map(\.id))
    return state.insulinDeliveryValues + state.iobDeliveries.filter { !shown.contains($0.id) }
}

/// For a dose logged outside the store (Siri): removes the pending nudges of meals it covers.
func cancelMissedBolusNudges(coveredBy delivery: InsulinDelivery) async {
    let center = UNUserNotificationCenter.current()
    let covered = await center.pendingNotificationRequests().filter { request in
        guard request.identifier.hasPrefix(nudgeNotificationBase),
              let mealTime = request.content.userInfo[mealTimeKey] as? TimeInterval else { return false }
        return MissedBolusDetector.covers(delivery, mealAt: Date(timeIntervalSince1970: mealTime))
    }
    center.removePendingNotificationRequests(withIdentifiers: covered.map(\.identifier))
}

// MARK: - missedBolusNudgeMiddleware

/// Watches .addMealEntry (and edits of a just-logged meal) and schedules a single
/// nudge notification after a 20-min grace if
/// no paired meal/snack bolus (±15 min, ≥0.5 U) has been logged.
///
/// Cross-middleware: .addMealEntry is also handled by mealEntryStoreMiddleware and
/// favoriteFoodStoreMiddleware. .addInsulinDelivery is also handled by
/// insulinDeliveryStoreMiddleware and iobMiddleware.
func missedBolusNudgeMiddleware() -> Middleware<DirectState, DirectAction> {
    /// By meal id: the meals in the state are another day's while one is selected.
    var scheduledMeals: [UUID: (mealTime: Date, nudgeAt: Date)] = [:]
    /// Food logged to treat a low never needs a bolus, also not when edited later.
    var hypoTreatmentMealIds = Set<UUID>()

    return { state, action, _ in
        switch action {
        case .logHypoTreatment(favorite: _, alarmFiredAt: _, overrideTimestamp: _, mealEntryId: let mealEntryId):
            hypoTreatmentMealIds.insert(mealEntryId)

        case .addMealEntry, .updateMealEntry, .mealsSyncedFromHealth:
            var changed: [MealEntry] = []
            var removed: [MealEntry] = []
            if case .updateMealEntry(mealEntry: let meal) = action { changed = [meal] }
            if case .mealsSyncedFromHealth(added: _, updated: let updated, removed: let gone) = action { (changed, removed) = (updated, gone) }

            // Before the guards below: a late correction must still cancel.
            for meal in removed + changed.filter({ !MissedBolusDetector.needsBolus(meal: $0, deliveries: recentDeliveries(state), now: Date()) }) {
                DirectNotifications.shared.removeNotification(identifier: "\(nudgeNotificationBase)-\(meal.id.uuidString)")
                scheduledMeals[meal.id] = nil
            }

            guard state.showMissedBolusNudge else { break }
            // treatmentLoggedAt is set by .logHypoTreatment before startTreatmentCycle fires,
            // so it catches the brief race window where treatmentCycleActive is still false.
            guard state.treatmentLoggedAt == nil else { break }

            let hypoDescriptions = Set(
                state.favoriteFoodValues
                    .filter { $0.isHypoTreatment }
                    .map { $0.mealDescription }
            )

            for meal in MissedBolusDetector.mealsToCheck(for: action, now: Date()) {
                // A pending nudge carries the meal's time: a moved meal replaces it, still due when it was.
                let pending = scheduledMeals[meal.id].flatMap { $0.nudgeAt > Date() && $0.mealTime != meal.timestamp ? $0 : nil }
                guard MissedBolusDetector.shouldNudge(
                    meal: meal,
                    deliveries: recentDeliveries(state),
                    now: Date(),
                    treatmentCycleActive: state.treatmentCycleActive,
                    isHypoTreatmentMeal: hypoTreatmentMealIds.contains(meal.id) || hypoDescriptions.contains(meal.mealDescription),
                    showMissedBolusNudge: state.showMissedBolusNudge,
                    nudgedMealIds: pending == nil ? Set(scheduledMeals.keys) : []
                ) else { continue }

                let nudgeAt = pending?.nudgeAt ?? Date().addingTimeInterval(graceIntervalSeconds)
                scheduledMeals[meal.id] = (meal.timestamp, nudgeAt)

                let content = UNMutableNotificationContent()
                content.title = LocalizedString("Meal Logged")
                content.body = LocalizedString("Meal logged — no bolus recorded. Forgot to log it, or still to dose?")
                content.interruptionLevel = .active
                content.userInfo = [mealTimeKey: meal.timestamp.timeIntervalSince1970]

                let trigger = UNTimeIntervalNotificationTrigger(
                    timeInterval: max(1, nudgeAt.timeIntervalSinceNow),
                    repeats: false
                )

                DirectNotifications.shared.addNotification(
                    identifier: "\(nudgeNotificationBase)-\(meal.id.uuidString)",
                    content: content,
                    trigger: trigger
                )

                DirectLog.info("MissedBolus: scheduled nudge")
            }

        case .deleteMealEntry(mealEntry: let meal):
            // A deleted meal must not nudge 20 minutes later for an entry that
            // no longer exists (typo/wrong-entry deletions during the grace).
            DirectNotifications.shared.removeNotification(identifier: "\(nudgeNotificationBase)-\(meal.id.uuidString)")
            scheduledMeals[meal.id] = nil

        case .addInsulinDelivery(insulinDeliveryValues: let deliveries):
            // Cancel any pending nudge whose meal falls within the pairing window of this delivery.
            for delivery in deliveries {
                // The state also knows meals from before a relaunch.
                let mealTimes = scheduledMeals.mapValues(\.mealTime).merging(state.mealEntryValues.map { ($0.id, $0.timestamp) }) { _, current in current }

                for (mealId, mealTime) in mealTimes where MissedBolusDetector.covers(delivery, mealAt: mealTime) {
                    let identifier = "\(nudgeNotificationBase)-\(mealId.uuidString)"
                    DirectNotifications.shared.removeNotification(identifier: identifier)
                    scheduledMeals[mealId] = nil
                    DirectLog.info("MissedBolus: cancelled nudge — bolus paired")
                }
            }

        default:
            break
        }

        return Empty().eraseToAnyPublisher()
    }
}

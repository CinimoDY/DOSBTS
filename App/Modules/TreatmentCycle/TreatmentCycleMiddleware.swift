//
//  TreatmentCycleMiddleware.swift
//  DOSBTS
//

import Combine
import Foundation
import UserNotifications

private let recheckNotificationIdentifier = "treatment-recheck"

/// Replaces any pending recheck notification (same identifier).
private func scheduleRecheckNotification(after interval: TimeInterval) {
    let content = UNMutableNotificationContent()
    content.title = LocalizedString("Treatment Recheck")
    content.body = LocalizedString("Time to recheck your glucose")
    content.sound = .default
    content.interruptionLevel = .timeSensitive

    DirectNotifications.shared.addNotification(
        identifier: recheckNotificationIdentifier,
        content: content,
        trigger: UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
    )
}

/// The recheck notification, replaceable in tests.
struct RecheckNotifications {
    static let live = RecheckNotifications(
        schedule: scheduleRecheckNotification(after:),
        cancelPending: { DirectNotifications.shared.removePendingNotification(identifier: recheckNotificationIdentifier) }
    )

    let schedule: (TimeInterval) -> Void
    let cancelPending: () -> Void
}

/// When the wait is already over, nothing guarantees a reading to judge (silent
/// sensor, app in the background), so the notification follows shortly after.
private let overdueRecheckDelay: TimeInterval = 60

/// Only a reading from after the wait can tell whether the food worked; a delayed
/// cloud reading may be older. Readings are stamped with whole minutes, so the
/// minute in which the wait ends counts. This delays the recheck by the sensor's
/// lag at most, since the stamps move on with every new reading.
private func isFromAfterWait(_ reading: SensorGlucose, expiry: Date) -> Bool {
    reading.timestamp >= expiry.toRounded(on: 1, .minute)
}

/// The recheck verdict for a reading: recovered at/above `alarmLow`, else still low.
private func recheckVerdict(glucose: Int, alarmLow: Int) -> AnyPublisher<DirectAction, DirectError> {
    let isRecovered = glucose >= alarmLow
    DirectLog.info("Treatment cycle: glucose \(glucose) \(isRecovered ? "recovered above" : "still below") low threshold \(alarmLow)")
    return Just(isRecovered ? DirectAction.treatmentCycleRecovered(glucoseValue: glucose) : .treatmentCycleStillLow(glucoseValue: glucose))
        .setFailureType(to: DirectError.self)
        .eraseToAnyPublisher()
}

func treatmentCycleMiddleware(notifications: RecheckNotifications = .live) -> Middleware<DirectState, DirectAction> {
    return { state, action, lastState in
        switch action {
        case .logHypoTreatment(favorite: let favorite, alarmFiredAt: let alarmFiredAt, overrideTimestamp: let overrideTimestamp, mealEntryId: let mealEntryId):
            let treatmentLoggedAt = overrideTimestamp ?? Date()
            let mealEntry = favorite.toMealEntry(id: mealEntryId, timestamp: treatmentLoggedAt)

            let treatmentEvent = TreatmentEvent(
                mealEntryId: mealEntry.id,
                alarmFiredAt: alarmFiredAt,
                treatmentLoggedAt: treatmentLoggedAt,
                treatmentType: favorite.mealDescription,
                glucoseAtTreatment: state.latestSensorGlucose?.glucoseValue ?? 0,
                countdownMinutes: state.hypoTreatmentWaitMinutes
            )

            // Cancel any existing recheck notification; .startTreatmentCycle schedules the new one (chained cycle safety)
            DirectNotifications.shared.removeNotification(identifier: recheckNotificationIdentifier)
            // The "Trending Low" alert has been acted on (DMNC-1560).
            DirectNotifications.shared.removeNotification(identifier: predictiveLowNotificationIdentifier)

            DirectLog.info("Treatment cycle: logged treatment '\(favorite.mealDescription)'")

            // Cross-middleware: .addMealEntry also handled by mealEntryStoreMiddleware and favoriteFoodStoreMiddleware
            return Publishers.Merge3(
                Just(DirectAction.addMealEntry(mealEntryValues: [mealEntry]))
                    .setFailureType(to: DirectError.self),
                Just(DirectAction.addTreatmentEvent(treatmentEvent: treatmentEvent))
                    .setFailureType(to: DirectError.self),
                Just(DirectAction.startTreatmentCycle)
                    .setFailureType(to: DirectError.self)
            ).eraseToAnyPublisher()

        case .startTreatmentCycle:
            guard let expiryDate = state.treatmentCycleCountdownExpiry else {
                break
            }

            let remaining = expiryDate.timeIntervalSinceNow
            notifications.schedule(remaining > 0 ? remaining : overdueRecheckDelay)
            DirectLog.info("Treatment cycle: recheck due in \(Int(remaining)) seconds")

        // ContentView sends this when the last sheet has closed and on foreground. Judging
        // right at .startTreatmentCycle would replace the food picker after the first tap
        // (no UNDO, no second food) or present into the low prompt's dismissal.
        case .recheckOverdueTreatment:
            let now = Date()
            guard state.treatmentCycleActive, !state.recheckDispatched,
                  let expiryDate = state.treatmentCycleCountdownExpiry, now >= expiryDate,
                  let latest = state.latestSensorGlucose,
                  isFromAfterWait(latest, expiry: expiryDate),
                  GlucoseStaleness.of(readingTimestamp: latest.timestamp, now: now) == .fresh
            else {
                // Nothing usable yet: the next .addSensorGlucose decides.
                break
            }
            return recheckVerdict(glucose: latest.glucoseValue, alarmLow: state.alarmLow)

        // Cross-middleware: .addSensorGlucose is also handled by SensorConnector and GlucoseNotification middlewares
        case .addSensorGlucose(glucoseValues: let glucoseValues):
            guard state.treatmentCycleActive else {
                break
            }

            // Already judged, and back up: the cycle is over. The banner ends it too, but
            // only while it is on screen, and an open cycle keeps the predictive low alarm off.
            if state.recheckDispatched {
                guard let latest = glucoseValues.last, latest.glucoseValue >= state.alarmLow else {
                    break
                }
                return Just(DirectAction.endTreatmentCycle)
                    .setFailureType(to: DirectError.self)
                    .eraseToAnyPublisher()
            }

            guard let expiryDate = state.treatmentCycleCountdownExpiry else {
                break
            }

            // The reducer moved the expiry (clock set back, or a shorter wait chosen).
            if expiryDate != lastState.treatmentCycleCountdownExpiry {
                notifications.schedule(max(1, expiryDate.timeIntervalSinceNow))
            }

            // Only evaluate after the countdown has expired
            guard Date() >= expiryDate else {
                break
            }

            guard let reading = glucoseValues.last ?? state.latestSensorGlucose,
                  isFromAfterWait(reading, expiry: expiryDate)
            else {
                break
            }

            return recheckVerdict(glucose: reading.glucoseValue, alarmLow: state.alarmLow)

        case .dismissTreatmentCycle:
            DirectNotifications.shared.removeNotification(identifier: recheckNotificationIdentifier)
            DirectNotifications.shared.removeNotification(identifier: predictiveLowNotificationIdentifier)
            DirectLog.info("Treatment cycle: dismissed, cancelled recheck notification")

        case .resumeTreatmentCycle(loggedAt: _, expiry: let expiry):
            // A later treatment was undone: its recheck goes back to the earlier time.
            let remaining = expiry.timeIntervalSinceNow
            notifications.schedule(remaining > 0 ? remaining : overdueRecheckDelay)
            DirectLog.info("Treatment cycle: later treatment undone, earlier countdown resumed")

        case .treatmentCycleRecovered:
            notifications.cancelPending()

        case .treatmentCycleStillLow:
            // In the background the recheck sheet can't be seen and the low alarm may be
            // snoozed, so the notification has to stay.
            if state.appState == .active {
                notifications.cancelPending()
            }

        case .endTreatmentCycle:
            DirectNotifications.shared.removeNotification(identifier: recheckNotificationIdentifier)
            DirectNotifications.shared.removeNotification(identifier: predictiveLowNotificationIdentifier)
            DirectLog.info("Treatment cycle: ended, cancelled recheck notification")

        case .setAppState(appState: let appState):
            guard appState == .active else {
                break
            }

            guard state.treatmentCycleActive else {
                break
            }

            guard let expiryDate = state.treatmentCycleCountdownExpiry else {
                // Defensive: active=true but expiry=nil means partial UserDefaults write (crash/kill).
                // Reset to safe state to prevent indefinite alarm suppression.
                DirectLog.warning("Treatment cycle: active but no countdown expiry — clearing corrupt state")
                return Just(DirectAction.dismissTreatmentCycle)
                    .setFailureType(to: DirectError.self)
                    .eraseToAnyPublisher()
            }

            // If countdown not yet expired, re-schedule the recheck notification with remaining time
            let remaining = expiryDate.timeIntervalSinceNow
            if remaining > 0 {
                notifications.schedule(remaining)

                DirectLog.info("Treatment cycle: app became active, re-scheduled recheck in \(Int(remaining)) seconds")
            }
            // If countdown already expired, its notification is delivered or still pending
            // (it survives a relaunch), and the recheck triggers on next .addSensorGlucose.

        default:
            break
        }

        return Empty().eraseToAnyPublisher()
    }
}

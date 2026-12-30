//
//  LoudSignalLossAlarm.swift
//  DOSBTS
//

import ActivityKit
import AlarmKit
import Foundation
import SwiftUI

// MARK: - LoudSignalLossAlarm

/// The loss of signal alarm that "Ignore mute" promises. The app is usually asleep when
/// the signal has been gone for a while, so it can't play a sound itself, and a muted
/// iPhone shows the notification silently. An AlarmKit alarm sounds even then.
/// It comes on top of the notification, which stays the fallback.
/// Nothing but a working sensor starts it, so it rings once per lost signal.
enum LoudSignalLossAlarm {
    enum Step {
        /// Start the wait again from now.
        case restart
        case clear
    }

    /// Later than the notification, so that most readings can leave the waiting alarm alone.
    static let slack: TimeInterval = 5 * 60

    static func isWanted(_ state: DirectState) -> Bool {
        state.ignoreMute && state.hasConnectionAlarm && state.connectionAlarmSound != .vibration
    }

    static func step(for action: DirectAction, state: DirectState, lastState: DirectState) -> Step? {
        guard isWanted(state) else {
            return isWanted(lastState) ? .clear : nil
        }

        switch action {
        case .disconnectConnection, .selectConnectionID:
            // The user ended the connection. A lost signal only sends `.setConnectionState`.
            return .clear

        case .resetSensor:
            // Bubble sends it for a single failed read. The alarm has to go on waiting:
            // without a next reading, nothing would start it again.
            return nil

        default:
            switch ConnectionLostAlarm.change(for: action, state: state, lastState: lastState) {
            case .restart: return .restart
            case .clear: return .clear
            case .arm, nil: return nil
            }
        }
    }

    /// Whether an alarm that is already waiting is still right after a reading at `now`.
    static func keeps(waitingUntil date: Date, now: Date, delay: TimeInterval) -> Bool {
        (delay ... delay + slack).contains(date.timeIntervalSince(now))
    }
}

// MARK: - LoudSignalLossAlarmService

/// Called on the main thread, like every middleware.
final class LoudSignalLossAlarmService {
    // MARK: Internal

    static var isDenied: Bool {
        AlarmManager.shared.authorizationState == .denied
    }

    /// iOS asks only once, and only while the app is open.
    func requestPermission() {
        guard AlarmManager.shared.authorizationState == .notDetermined else {
            return
        }

        enqueue {
            _ = try await AlarmManager.shared.requestAuthorization()
        }
    }

    /// Starts the wait again from now.
    func restart(sound: NotificationSound, delay: TimeInterval) {
        guard AlarmManager.shared.authorizationState == .authorized else {
            return
        }

        enqueue {
            let now = Date()
            let existing = try AlarmManager.shared.alarms

            let kept = existing.first { alarm in
                guard alarm.state == .scheduled, case .fixed(let date) = alarm.schedule else {
                    return false
                }

                return LoudSignalLossAlarm.keeps(waitingUntil: date, now: now, delay: delay)
            }

            if kept == nil {
                // The new alarm first: if that fails, the old one stays. It may then ring
                // although readings arrive, which is better than no alarm at all.
                try await Self.add(sound: sound, date: now.addingTimeInterval(delay + LoudSignalLossAlarm.slack))
            }

            Self.cancel(existing.filter { $0.id != kept?.id })
        }
    }

    func clear() {
        guard AlarmManager.shared.authorizationState == .authorized else {
            return
        }

        enqueue {
            Self.cancel(try AlarmManager.shared.alarms)
        }
    }

    // MARK: Private

    private struct Metadata: AlarmMetadata {}

    private var lastStep: Task<Void, Never>?

    /// One step after the other, so that two readings in a row can't leave two alarms.
    private func enqueue(_ step: @escaping () async throws -> Void) {
        let previous = lastStep

        lastStep = Task {
            await previous?.value

            do {
                try await step()
            } catch {
                DirectLog.error("Loud loss of signal alarm failed: \(error)")
            }
        }
    }

    private static func add(sound: NotificationSound, date: Date) async throws {
        let title: LocalizedStringResource = "Alarm, loss of signal"
        let alert: AlarmPresentation.Alert

        if #available(iOS 26.1, *) {
            alert = AlarmPresentation.Alert(title: title)
        } else {
            alert = AlarmPresentation.Alert(title: title, stopButton: AlarmButton(text: "Stop", textColor: AmberTheme.amber, systemImageName: "stop.fill"))
        }

        let attributes = AlarmAttributes<Metadata>(presentation: AlarmPresentation(alert: alert), tintColor: AmberTheme.amber)

        _ = try await AlarmManager.shared.schedule(
            id: UUID(),
            configuration: .alarm(schedule: .fixed(date), attributes: attributes, sound: .named("\(sound.rawValue).aiff"))
        )
        DirectLog.info("Loud loss of signal alarm waits until \(date)")
    }

    private static func cancel(_ alarms: [AlarmKit.Alarm]) {
        for alarm in alarms {
            do {
                try AlarmManager.shared.cancel(id: alarm.id)
            } catch {
                DirectLog.error("Could not cancel the loud loss of signal alarm: \(error)")
            }
        }
    }
}

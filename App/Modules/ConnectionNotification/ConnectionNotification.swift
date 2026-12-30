//
//  SensorConnectionLostAlert.swift
//  DOSBTS
//

import Combine
import Foundation
import UserNotifications
import WidgetKit

func connectionNotificationMiddleware() -> Middleware<DirectState, DirectAction> {
    return connectionNotificationMiddleware(service: LazyService<ConnectionNotificationService>(initialization: {
        ConnectionNotificationService()
    }), loudAlarm: LoudSignalLossAlarmService())
}

private func connectionNotificationMiddleware(service: LazyService<ConnectionNotificationService>, loudAlarm: LoudSignalLossAlarmService) -> Middleware<DirectState, DirectAction> {
    return { state, action, lastState in
        // Haptic feedback on connection state transitions (always, regardless of alarm settings)
        if case .setConnectionState(connectionState: let connectionState) = action {
            if connectionState == .connected, lastState.connectionState != .connected {
                DirectNotifications.shared.hapticNotification(.success)
            } else if connectionState == .disconnected, lastState.connectionState == .connected {
                DirectNotifications.shared.hapticNotification(.error)
            }
        }

        switch ConnectionLostAlarm.change(for: action, state: state, lastState: lastState) {
        case .arm:
            service.value.scheduleSensorConnectionLostAlarm(sound: state.connectionAlarmSound, sensorInterval: state.sensorInterval)
        case .restart:
            service.value.scheduleSensorConnectionLostAlarm(sound: state.connectionAlarmSound, sensorInterval: state.sensorInterval, restart: true)
        case .clear:
            service.value.clearAlarm()
        case nil:
            break
        }

        if LoudSignalLossAlarm.isWanted(state) {
            switch action {
            case .setAppState(appState: .active), .setIgnoreMute, .setConnectionAlarmSound:
                loudAlarm.requestPermission()
            default:
                break
            }
        }

        switch LoudSignalLossAlarm.step(for: action, state: state, lastState: lastState) {
        case .restart:
            loudAlarm.restart(sound: state.connectionAlarmSound, delay: ConnectionLostAlarm.delay(sensorInterval: state.sensorInterval))
        case .clear:
            loudAlarm.clear()
        case nil:
            break
        }

        return Empty().eraseToAnyPublisher()
    }
}

// MARK: - ConnectionLostAlarm

/// The loss of signal alarm is always waiting and every reading restarts the wait, so it
/// also sounds when the app is closed or the readings stop without a disconnect.
enum ConnectionLostAlarm {
    enum Change {
        /// Start the wait, unless one is already running.
        case arm
        /// Start the wait again from now.
        case restart
        case clear
    }

    static func change(for action: DirectAction, state: DirectState, lastState: DirectState) -> Change? {
        if case .setConnectionAlarmSound(sound: let sound) = action {
            return sound == .none ? .clear : nil
        }

        guard state.hasConnectionAlarm else {
            return nil
        }

        switch action {
        case .startup:
            return state.sensor?.state == .expired ? nil : .arm

        case .addSensorReadings:
            return .arm

        case .addSensorGlucose(glucoseValues: let glucoseValues):
            return glucoseValues.isEmpty ? nil : .restart

        case .setSensorState(sensorAge: _, sensorState: let sensorState):
            // Neither state comes with readings: an expired sensor has its own alarm,
            // and one that is warming up has just shown that the link works.
            switch sensorState {
            case .expired: return .clear
            case .starting: return .restart
            default: return nil
            }

        case .resetSensor:
            return .clear

        case .setSensorInterval:
            // The next reading can now take longer than the wait that is running.
            return lastState.isDisconnectable ? .restart : nil

        case .setConnectionState(connectionState: let connectionState):
            return connectionState == .disconnected && lastState.connectionState != .disconnected ? .arm : nil

        default:
            return nil
        }
    }

    /// 15 minutes, or longer for a transmitter that reads less often than every 5 minutes.
    static func delay(sensorInterval: Int) -> TimeInterval {
        TimeInterval(max(15, sensorInterval * 2 + 5) * 60)
    }
}

// MARK: - ConnectionNotificationService

private class ConnectionNotificationService {
    // MARK: Lifecycle

    init() {
        DirectLog.info("Create ConnectionNotificationService")
    }

    // MARK: Internal

    enum Identifier: String {
        case sensorConnectionAlarm = "libre-direct.notifications.sensor-connection-alarm"
    }

    func clearAlarm() {
        DirectLog.info("Clear alarm")
        DirectNotifications.shared.removeNotification(identifier: Identifier.sensorConnectionAlarm.rawValue)
    }

    /// - Parameter restart: starts the wait again. Without it, an alarm that is already waiting keeps its time.
    func scheduleSensorConnectionLostAlarm(sound: NotificationSound, sensorInterval: Int, restart: Bool = false) {
        DirectLog.info("Schedule sensor connection lost alarm")

        DirectNotifications.shared.ensureCanSendNotification { state in
            DirectLog.info("Schedule sensor connection lost alarm, state: \(state)")

            UNUserNotificationCenter.current().getPendingNotificationRequests { pendingAlarms in
                let hasPendingAlarm = pendingAlarms.filter {
                    $0.identifier == Identifier.sensorConnectionAlarm.rawValue
                }.count > 0

                guard restart || !hasPendingAlarm else {
                    return
                }

                let notification = UNMutableNotificationContent()

                if sound != .none, state == .sound {
                    notification.sound = UNNotificationSound(named: UNNotificationSoundName(rawValue: "\(sound.rawValue).aiff"))
                } else {
                    notification.sound = .none
                }

                notification.title = LocalizedString("Alarm, loss of signal")
                notification.interruptionLevel = .timeSensitive
                notification.body = LocalizedString("No more data is received from the sensor. The cause may be that the Bluetooth connection to the sensor has been interrupted or that the LibreLinkUp is no longer providing data.")

                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: ConnectionLostAlarm.delay(sensorInterval: sensorInterval), repeats: true)
                DirectNotifications.shared.addNotification(identifier: Identifier.sensorConnectionAlarm.rawValue, content: notification, trigger: trigger)
            }
        }
    }
}

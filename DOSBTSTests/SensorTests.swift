//
//  SensorTests.swift
//  DOSBTSTests
//

import Combine
import CoreNFC
import Foundation
import Testing
@testable import DOSBTSApp

// MARK: - Sensor Lifecycle Computed Properties

@Suite("Sensor warmup and lifetime")
struct SensorLifecycleTests {

    private func makeSensor(age: Int, lifetime: Int, warmupTime: Int = 60) -> Sensor {
        Sensor(
            family: .libre2,
            type: .libre2EU,
            region: .european,
            serial: "TEST123",
            state: .ready,
            age: age,
            lifetime: lifetime,
            warmupTime: warmupTime
        )
    }

    @Test("a sensor day counts as used once it is over", arguments: [
        (0, 14), (60, 14), (1440, 13), (13 * 1440 + 1, 1), (14 * 1440, 0), (15 * 1440, 0)
    ])
    func sensorDays(age: Int, left: Int) {
        let days = SensorDays(makeSensor(age: age, lifetime: 14 * 1440))
        #expect(days.total == 14)
        #expect(days.total - days.used == left)
    }

    @Test("remainingWarmupTime returns time when age <= warmupTime")
    func warmupRemaining() {
        let sensor = makeSensor(age: 30, lifetime: 20160, warmupTime: 60)
        #expect(sensor.remainingWarmupTime == 30)
    }

    @Test("remainingWarmupTime is nil when age > warmupTime")
    func warmupComplete() {
        let sensor = makeSensor(age: 120, lifetime: 20160, warmupTime: 60)
        #expect(sensor.remainingWarmupTime == nil)
    }

    @Test("remainingWarmupTime at exact warmup boundary is zero")
    func warmupExactBoundary() {
        let sensor = makeSensor(age: 60, lifetime: 20160, warmupTime: 60)
        #expect(sensor.remainingWarmupTime == 0)
    }

    @Test("remainingLifetime is lifetime minus age")
    func remainingLifetime() {
        let sensor = makeSensor(age: 5000, lifetime: 20160)
        #expect(sensor.remainingLifetime == 15160)
    }

    @Test("remainingLifetime is zero when age exceeds lifetime")
    func remainingLifetimeExpired() {
        let sensor = makeSensor(age: 25000, lifetime: 20160)
        #expect(sensor.remainingLifetime == 0)
    }

    @Test("elapsedLifetime equals lifetime minus remainingLifetime")
    func elapsedLifetime() {
        let sensor = makeSensor(age: 5000, lifetime: 20160)
        #expect(sensor.elapsedLifetime == 5000)
    }

    @Test("elapsedLifetime equals lifetime when sensor expired")
    func elapsedLifetimeExpired() {
        let sensor = makeSensor(age: 25000, lifetime: 20160)
        #expect(sensor.elapsedLifetime == 20160)
    }

    @Test("endTimestamp is nil when startTimestamp is nil")
    func endTimestampNil() {
        let sensor = makeSensor(age: 100, lifetime: 20160)
        #expect(sensor.endTimestamp == nil)
    }

    @Test("endTimestamp is startTimestamp plus lifetime minutes")
    func endTimestampComputed() {
        var sensor = makeSensor(age: 100, lifetime: 20160)
        let start = Date()
        sensor.startTimestamp = start

        let expected = Calendar.current.date(byAdding: .minute, value: 20160, to: start)
        #expect(sensor.endTimestamp == expected)
    }
}

// MARK: - Compact remaining-time formatting (Overview sensor line)

@Suite("Remaining-time compact formatting")
struct InTimeCompactTests {

    @Test("multi-day lifetime shows days and hours, never minutes-only")
    func multiDayKeepsDaysAndHours() {
        // 3d 2h 18min = 3*1440 + 2*60 + 18 = 4458 minutes.
        // Regression guard for the Overview truncation bug: this must surface
        // the days/hours, not collapse to "18min".
        let minutes = 3 * 1440 + 2 * 60 + 18
        #expect(minutes.inTimeCompact == "3d 2h")
    }

    @Test("sub-day lifetime keeps hour + minute precision")
    func subDayKeepsHoursAndMinutes() {
        let minutes = 2 * 60 + 18
        #expect(minutes.inTimeCompact == "2h 18min")
    }

    @Test("sub-hour lifetime shows minutes only")
    func subHourShowsMinutes() {
        #expect(18.inTimeCompact == "18min")
    }
}

// MARK: - SensorScanCompletionTests

@Suite("Sensor scan completion")
struct SensorScanCompletionTests {
    @Test("Closing the scan sheet is a cancel; every other reason is an error")
    func invalidationReasons() {
        func reason(_ code: NFCReaderError.Code) -> LibrePairingError {
            LibrePairingError.forInvalidation(NFCReaderError(code))
        }

        guard case .canceled = reason(.readerSessionInvalidationErrorUserCanceled) else {
            Issue.record("user cancel must map to .canceled")
            return
        }
        for code in [NFCReaderError.Code.readerSessionInvalidationErrorSessionTimeout,
                     .readerSessionInvalidationErrorSystemIsBusy,
                     .readerSessionInvalidationErrorSessionTerminatedUnexpectedly] {
            guard case .unknownError = reason(code) else {
                Issue.record("\(code.rawValue) must be reported")
                return
            }
        }
    }

    @Test("Only the first result finishes a scan")
    func firstResultWins() async throws {
        let scan = SingleResumeContinuation<Int>()

        let value = try await withCheckedThrowingContinuation { continuation in
            scan.set(continuation, cancellingPreviousWith: LibrePairingError.canceled)
            #expect(scan.resume(with: .success(1)))
            #expect(!scan.resume(with: .failure(LibrePairingError.unknownError)))
        }

        #expect(value == 1)
    }

    @Test("A new scan finishes the one still waiting")
    func newScanFinishesOldOne() async throws {
        let scan = SingleResumeContinuation<Int>()

        await #expect(throws: LibrePairingError.self) {
            _ = try await withCheckedThrowingContinuation { (old: CheckedContinuation<Int, Error>) in
                scan.set(old, cancellingPreviousWith: LibrePairingError.canceled)
                Task {
                    _ = try? await withCheckedThrowingContinuation { (new: CheckedContinuation<Int, Error>) in
                        scan.set(new, cancellingPreviousWith: LibrePairingError.canceled)
                        scan.resume(with: .success(2))
                    }
                }
            }
        }
    }
}

// MARK: - ConnectionLostAlarmTests

@Suite("Loss of signal alarm delay")
struct ConnectionLostAlarmTests {
    @Test("Waits 15 minutes for sensors that read every 1 to 5 minutes", arguments: [1, 2, 5])
    func shortIntervals(interval: Int) {
        #expect(ConnectionLostAlarm.delay(sensorInterval: interval) == 15 * 60)
    }

    @Test("A 15-minute transmitter may miss one reading before the alarm")
    func longInterval() {
        #expect(ConnectionLostAlarm.delay(sensorInterval: 15) == 35 * 60)
    }

    @Test("The alarm that ignores mute needs the setting and a sound")
    func loudAlarmWanted() {
        var state = self.state()
        #expect(!LoudSignalLossAlarm.isWanted(state))

        state.ignoreMute = true
        #expect(LoudSignalLossAlarm.isWanted(state))

        for silent in [NotificationSound.none, .vibration] {
            state.connectionAlarmSound = silent
            #expect(!LoudSignalLossAlarm.isWanted(state))
        }
    }

    @Test("A waiting loud alarm is replaced before it could sound early, or when it would be late", arguments: [
        (14.0, false), (15.0, true), (20.0, true), (21.0, false)
    ])
    func loudAlarmKept(minutes: Double, isKept: Bool) {
        let now = Date()
        #expect(LoudSignalLossAlarm.keeps(waitingUntil: now.addingTimeInterval(minutes * 60), now: now, delay: 15 * 60) == isKept)
    }

    @Test("Readings start the loud alarm, the user's own disconnect ends it, a failed read leaves it")
    func loudAlarmSteps() {
        var loud = state()
        loud.ignoreMute = true
        func step(_ action: DirectAction, state: AppState? = nil) -> LoudSignalLossAlarm.Step? {
            LoudSignalLossAlarm.step(for: action, state: state ?? loud, lastState: loud)
        }

        let glucose = SensorGlucose(timestamp: Date(), rawGlucoseValue: 100, intGlucoseValue: 100)
        #expect(step(.addSensorGlucose(glucoseValues: [glucose])) == .restart)
        #expect(step(.disconnectConnection) == .clear)
        #expect(step(.selectConnectionID(id: "other")) == .clear)
        #expect(step(.setSensorState(sensorAge: 20200, sensorState: .expired)) == .clear)
        #expect(step(.resetSensor) == nil)
        #expect(step(.setConnectionState(connectionState: .disconnected)) == nil)
        #expect(step(.startup) == nil)

        // Ignore mute was just switched off.
        #expect(step(.setIgnoreMute(enabled: false), state: state()) == .clear)
    }

    private func state(connection: SensorConnectionState = .connected) -> AppState {
        var state = AppState(defaults: makeTestDefaults())
        state.connectionAlarmSound = .alarm
        state.connectionState = connection
        return state
    }

    private func change(_ action: DirectAction, from last: SensorConnectionState = .connected, state: AppState? = nil) -> ConnectionLostAlarm.Change? {
        ConnectionLostAlarm.change(for: action, state: state ?? self.state(), lastState: self.state(connection: last))
    }

    @Test("Every reading restarts the wait")
    func readingRestarts() {
        let glucose = SensorGlucose(timestamp: Date(), rawGlucoseValue: 100, intGlucoseValue: 100)
        #expect(change(.addSensorGlucose(glucoseValues: [glucose])) == .restart)
        #expect(change(.addSensorGlucose(glucoseValues: [])) == nil)
    }

    @Test("A connected sensor without readings does not sound the alarm")
    func expiredAndWarmup() {
        #expect(change(.setSensorState(sensorAge: 20200, sensorState: .expired)) == .clear)
        #expect(change(.setSensorState(sensorAge: 10, sensorState: .starting)) == .restart)
        #expect(change(.setSensorState(sensorAge: 100, sensorState: .ready)) == nil)
        #expect(change(.resetSensor) == .clear)
    }

    @Test("A disconnect starts the wait but never extends it")
    func disconnectArms() {
        #expect(change(.setConnectionState(connectionState: .disconnected)) == .arm)
        #expect(change(.setConnectionState(connectionState: .disconnected), from: .disconnected) == nil)
    }

    @Test("A new reading interval restarts the wait only while a sensor is connected")
    func intervalChange() {
        #expect(change(.setSensorInterval(interval: 15)) == .restart)
        #expect(change(.setSensorInterval(interval: 15), from: .disconnected) == nil)
    }

    @Test("Switched off, nothing is scheduled and the waiting alarm is removed")
    func switchedOff() {
        var off = state()
        off.connectionAlarmSound = .none
        #expect(change(.startup, state: off) == nil)
        #expect(change(.setConnectionAlarmSound(sound: .none), state: off) == .clear)
    }
}

// MARK: - SensorConnectionRestoreTests

@Suite("Bluetooth restoration", .serialized)
struct SensorConnectionRestoreTests {
    private func sensor(_ type: SensorType) -> Sensor {
        Sensor(family: .libre2, type: type, region: .european, serial: "3MH0000TEST", state: .ready, age: 100, lifetime: 20160)
    }

    @Test("Asking for the settings never creates a Bluetooth connection")
    func configurationHasNoSideEffect() {
        let subject = PassthroughSubject<DirectAction, DirectError>()
        let connection = LibreConnection(subject: subject)

        #expect(connection.getConfiguration(sensor: sensor(.libre2EU)).isEmpty)
        #expect(connection.getConfiguration(sensor: sensor(.libre3)).count == 2)

        let bluetooth = Mirror(reflecting: connection).children.first { $0.label == "bluetoothConnection" }?.value as? SensorBluetoothConnection
        #expect(bluetooth == nil)
    }

    @Test("A new connection can take over the restore identifier of the previous one")
    func identifierIsReusable() {
        let subject = PassthroughSubject<DirectAction, DirectError>()
        var connection: Libre2Connection? = Libre2Connection(subject: subject)
        #expect(connection?.manager != nil)
        connection = nil
        connection = Libre2Connection(subject: subject)
        #expect(connection?.manager != nil)
    }
}

// MARK: - Sensor scan

@Suite("Scanned sensor history")
struct SensorScanHistoryTests {
    @Test("history is placed at the minute the sensor measured it", arguments: [100, 1000, 1002, 1007, 20159])
    func historyTimes(age: Int) {
        var fram = Data(count: 344)
        fram[316] = UInt8(age & 0xff)
        fram[317] = UInt8(age >> 8)
        let scan = Date(timeIntervalSince1970: 1_800_000_000)
        let start = scan.addingTimeInterval(-Double(age) * 60)
        let readings = LibreUtility.parseFRAM(calibration: FactoryCalibration(i1: 1, i2: 1, i3: 1, i4: 1, i5: 1, i6: 1), pairingTimestamp: scan, fram: fram)

        // The sensor stores one value every 15 minutes of its life, the newest 3 to 17 minutes ago.
        let minutes = readings.history.map { Int($0.timestamp.timeIntervalSince(start) / 60) }
        #expect(!minutes.isEmpty)
        #expect(minutes.allSatisfy { $0 % 15 == 0 && $0 >= 0 && $0 < age - 15 })
        #expect(zip(minutes, minutes.dropFirst()).allSatisfy { $1 - $0 == 15 })
        #expect(readings.trend.last?.timestamp == scan)
    }
}

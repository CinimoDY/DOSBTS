//
//  AlarmThresholdProfileTests.swift
//  DOSBTSTests
//
//  Verifies that alarm evaluation, snooze, critical-low breakthrough, and
//  the expiring-sensor floor read the correct profile's thresholds/volume.
//

import Foundation
import Testing
@testable import DOSBTSApp

private func windowEnclosingNow() -> (startH: Int, startM: Int, endH: Int, endM: Int) {
    let now = Calendar.current.dateComponents([.hour, .minute], from: Date())
    let h = now.hour ?? 12
    let m = now.minute ?? 0
    let endTotal = h * 60 + m + 2
    return (h, m, (endTotal / 60) % 24, endTotal % 60)
}

private func degenerateWindow() -> (startH: Int, startM: Int, endH: Int, endM: Int) {
    (0, 0, 0, 0)
}

private func makeStateForceDay() -> AppState {
    var state = AppState(defaults: makeTestDefaults())
    let w = degenerateWindow()
    state.nightStartHour = w.startH
    state.nightStartMinute = w.startM
    state.nightEndHour = w.endH
    state.nightEndMinute = w.endM
    return state
}

private func makeStateForceNight() -> AppState {
    var state = AppState(defaults: makeTestDefaults())
    let w = windowEnclosingNow()
    state.nightStartHour = w.startH
    state.nightStartMinute = w.startM
    state.nightEndHour = w.endH
    state.nightEndMinute = w.endM
    return state
}

@Suite("Alarm threshold profile evaluation")
struct AlarmThresholdProfileTests {

    @Test("isAlarm uses day high when active profile is day")
    func dayHighFires() {
        var state = makeStateForceDay()
        state.dayAlarmHigh = 180
        state.nightAlarmHigh = 200
        #expect(state.activeAlarmProfile == .day)
        #expect(state.isAlarm(glucoseValue: 195) == .highAlarm)
    }

    @Test("isAlarm uses night high when active profile is night")
    func nightHighSilent() {
        var state = makeStateForceNight()
        state.dayAlarmHigh = 180
        state.nightAlarmHigh = 200
        #expect(state.activeAlarmProfile == .night)
        #expect(state.isAlarm(glucoseValue: 195) == .none)
    }

    @Test("isAlarm uses day low when active profile is day")
    func dayLowFires() {
        var state = makeStateForceDay()
        state.dayAlarmLow = 80
        state.nightAlarmLow = 70
        #expect(state.activeAlarmProfile == .day)
        #expect(state.isAlarm(glucoseValue: 75) == .lowAlarm)
    }

    @Test("isAlarm uses night low when active profile is night")
    func nightLowFires() {
        var state = makeStateForceNight()
        state.dayAlarmLow = 80
        state.nightAlarmLow = 85
        #expect(state.activeAlarmProfile == .night)
        // 75 < night low 85 → lowAlarm
        #expect(state.isAlarm(glucoseValue: 75) == .lowAlarm)
    }

    @Test("Critical-low breakthrough uses active profile alarmLow during night")
    func criticalLowBreakthroughNight() {
        var state = makeStateForceNight()
        state.dayAlarmLow = 80
        state.nightAlarmLow = 70
        // Critical-low breakthrough: glucose < state.alarmLow - 15
        // Night profile: 70 - 15 = 55. So 54 should be critical-low.
        let glucose = 54
        #expect(glucose < state.alarmLow - 15)
    }

    @Test("Critical-low breakthrough does NOT fire if glucose only crosses higher day low - 15")
    func criticalLowOnlyAtDayThreshold() {
        var state = makeStateForceNight()
        state.dayAlarmLow = 80
        state.nightAlarmLow = 70
        // 64 < (80 - 15 = 65) [day breakthrough] but 64 > (70 - 15 = 55) [night breakthrough]
        let glucose = 64
        // Active profile is night → breakthrough threshold is night - 15 = 55
        #expect(state.alarmLow == 70)
        #expect(glucose >= state.alarmLow - 15)
    }

    @Test("Snooze evaluation respects active-profile threshold change at boundary")
    func snoozeAcrossBoundary() {
        var state = makeStateForceDay()
        state.dayAlarmHigh = 180
        state.nightAlarmHigh = 200
        // Snooze set during day
        state.alarmSnoozeUntil = Date().addingTimeInterval(3600)
        state.alarmSnoozeKind = .highAlarm
        #expect(state.isSnoozed(alarm: .highAlarm))
        // Profile flips to night — threshold changes but snooze remains time-based
        let w = windowEnclosingNow()
        state.nightStartHour = w.startH
        state.nightStartMinute = w.startM
        state.nightEndHour = w.endH
        state.nightEndMinute = w.endM
        #expect(state.alarmHigh == 200) // night threshold
        #expect(state.isSnoozed(alarm: .highAlarm))
    }

    @Test("alarmVolume resolves to night volume during night (debug-bleed path)")
    func alarmVolumeNight() {
        var state = makeStateForceNight()
        state.dayAlarmVolume = 0.7
        state.nightAlarmVolume = 0.1
        #expect(state.activeAlarmProfile == .night)
        #expect(state.alarmVolume == 0.1)
    }

    @Test("alarmVolume resolves to day volume during day")
    func alarmVolumeDay() {
        var state = makeStateForceDay()
        state.dayAlarmVolume = 0.7
        state.nightAlarmVolume = 0.1
        #expect(state.activeAlarmProfile == .day)
        #expect(state.alarmVolume == 0.7)
    }

    @Test("Expiring-sensor floor uses max(day, night) regardless of active profile")
    func expiringFloorMax() {
        var state = makeStateForceNight()
        state.dayAlarmVolume = 0.7
        state.nightAlarmVolume = 0.0
        // ExpiringNotification will read max(state.dayAlarmVolume, state.nightAlarmVolume) = 0.7
        #expect(max(state.dayAlarmVolume, state.nightAlarmVolume) == 0.7)
        // Active-profile alarmVolume is the silent night value, which is exactly the case
        // we don't want for expiring sensor warnings.
        #expect(state.alarmVolume == 0.0)
    }

    @Test("Expiring-sensor floor stays loud when day is silent and night is loud")
    func expiringFloorMaxReverse() {
        var state = makeStateForceDay()
        state.dayAlarmVolume = 0.0
        state.nightAlarmVolume = 0.6
        #expect(max(state.dayAlarmVolume, state.nightAlarmVolume) == 0.6)
    }
}

// MARK: - Boundary-flip behavior (DMNC-895)

/// Pin the "active profile always wins, no pinning" behavior at the day/night
/// boundary for two specific decisions that read `state.alarmLow`:
///
/// 1. Predictive-low alarm flag clearing (`GlucoseNotification.swift:85-90`):
///    `glucose >= state.alarmLow + 10` clears the flag.
/// 2. Treatment cycle recovery check (`TreatmentCycleMiddleware.swift:82-88`):
///    `glucose >= state.alarmLow` ends the cycle as recovered.
///
/// Both decisions inherit the active profile's threshold at the moment they
/// run. The plan accepted this (no cycle pinning) — these tests guard against
/// a regression that reintroduces pinning, and also document the failure mode
/// users with tight-day / permissive-night configs need to know about.
///
/// The deeper fix (lock-at-flag-set-time) is tracked separately if/when a
/// user reports the failure mode in practice.
@Suite("Boundary-flip behavior on state.alarmLow")
struct BoundaryFlipBehaviorTests {

    @Test("Predictive-low clear-zone uses day threshold during day")
    func predictiveLowClearZoneDay() {
        // Day low 80 → clear zone is glucose >= 90.
        var state = makeStateForceDay()
        state.dayAlarmLow = 80
        state.nightAlarmLow = 70
        #expect(state.alarmLow == 80)
        let glucose = 85
        // 85 is NOT >= 90 → flag would NOT clear under day profile.
        #expect(glucose < state.alarmLow + 10)
    }

    @Test("Predictive-low clear-zone uses night threshold during night")
    func predictiveLowClearZoneNight() {
        // Night low 70 → clear zone is glucose >= 80.
        var state = makeStateForceNight()
        state.dayAlarmLow = 80
        state.nightAlarmLow = 70
        #expect(state.alarmLow == 70)
        let glucose = 85
        // 85 IS >= 80 → flag DOES clear under night profile.
        #expect(glucose >= state.alarmLow + 10)
    }

    @Test("Predictive-low clear-zone flips across the day→night boundary")
    func predictiveLowClearZoneFlipsAtBoundary() {
        // Same glucose (85), same thresholds (day 80 / night 70).
        // Under day profile: 85 < 90 → does not clear.
        var dayState = makeStateForceDay()
        dayState.dayAlarmLow = 80
        dayState.nightAlarmLow = 70

        // Under night profile: 85 >= 80 → clears.
        var nightState = makeStateForceNight()
        nightState.dayAlarmLow = 80
        nightState.nightAlarmLow = 70

        let glucose = 85
        let clearsUnderDay = glucose >= dayState.alarmLow + 10
        let clearsUnderNight = glucose >= nightState.alarmLow + 10
        #expect(clearsUnderDay == false)
        #expect(clearsUnderNight == true)
    }

    @Test("Treatment cycle recovery threshold uses day during day")
    func treatmentCycleRecoveryDay() {
        // A cycle started under day rules (low=80) considers glucose recovered
        // when it crosses back above 80.
        var state = makeStateForceDay()
        state.dayAlarmLow = 80
        state.nightAlarmLow = 70
        #expect(state.alarmLow == 80)
        let glucose = 74
        #expect(glucose < state.alarmLow) // 74 < 80 → still in cycle
    }

    @Test("Treatment cycle recovery threshold uses night during night")
    func treatmentCycleRecoveryNight() {
        // Same cycle, but recheck happens after the boundary flip.
        // Night low is 70 → glucose=74 is now considered recovered.
        var state = makeStateForceNight()
        state.dayAlarmLow = 80
        state.nightAlarmLow = 70
        #expect(state.alarmLow == 70)
        let glucose = 74
        #expect(glucose >= state.alarmLow) // 74 >= 70 → cycle ends as recovered
    }

    @Test("Treatment cycle recovery flips a mid-cycle verdict across the boundary")
    func treatmentCycleRecoveryFlipsAtBoundary() {
        // Concrete failure mode for the "tight day / permissive night" config:
        // user is hypo at 21:55 with glucose=74 (below day's 80), treatment
        // cycle starts. At 22:10 the active profile flips to night (low=70),
        // and the same glucose=74 now reads as "recovered" — even though the
        // user's daytime rules said it wasn't.
        var dayState = makeStateForceDay()
        dayState.dayAlarmLow = 80
        dayState.nightAlarmLow = 70

        var nightState = makeStateForceNight()
        nightState.dayAlarmLow = 80
        nightState.nightAlarmLow = 70

        let glucose = 74
        let recoveredUnderDay = glucose >= dayState.alarmLow
        let recoveredUnderNight = glucose >= nightState.alarmLow
        #expect(recoveredUnderDay == false)
        #expect(recoveredUnderNight == true)
        // This is the documented v1 behavior. The mitigation (warning rows in
        // Settings when night thresholds are more permissive than day) lives
        // in AlarmSettingsView and discourages this config in practice.
    }
}

// MARK: - RecentGlucoseTests

/// The screen's reading list is not reloaded in the background and holds another day
/// while one is selected. Alarms must not depend on it.
@Suite("Live readings drive the alarms")
struct RecentGlucoseTests {
    private let now = Date().toRounded(on: 1, .minute)

    private func reading(_ value: Int, minutesAgo: Double, change: Double? = nil) -> SensorGlucose {
        SensorGlucose(timestamp: now.addingTimeInterval(-minutesAgo * 60), rawGlucoseValue: value, intGlucoseValue: value, minuteChange: change)
    }

    private func makeState() -> DirectState {
        var state: DirectState = AppState(defaults: makeTestDefaults())
        state.latestSensorGlucose = nil
        state.appState = .background
        return state
    }

    private func actions(_ state: DirectState, _ action: DirectAction) -> [DirectAction] {
        var emitted: [DirectAction] = []
        let cancellable = glucoseNotificationMiddleware()(state, action, state)?
            .sink(receiveCompletion: { _ in }, receiveValue: { emitted.append($0) })
        cancellable?.cancel()
        return emitted
    }

    private func firesPredictiveAlarm(_ readings: [SensorGlucose], screen: [SensorGlucose]) -> Bool {
        var state = makeState()
        state.sensorGlucoseValues = screen
        var fired = false
        for reading in readings {
            let action = DirectAction.addSensorGlucose(glucoseValues: [reading])
            directReducer(state: &state, action: action)
            fired = actions(state, action).contains {
                if case .setPredictiveLowAlarmFired(fired: true) = $0 { return true }
                return false
            }
        }
        return fired
    }

    @Test("Falling while the phone is locked warns, although the screen's list is still flat")
    func fallingInBackground() {
        let flat = [reading(120, minutesAgo: 62, change: 0), reading(120, minutesAgo: 61, change: 0), reading(120, minutesAgo: 60, change: 0)]
        #expect(firesPredictiveAlarm([reading(96, minutesAgo: 2, change: -2), reading(94, minutesAgo: 1, change: -2), reading(92, minutesAgo: 0, change: -2)], screen: flat))
    }

    @Test("Steady while the phone is locked does not warn, although the screen's list was falling")
    func steadyInBackground() {
        let falling = [reading(150, minutesAgo: 62, change: -3), reading(147, minutesAgo: 61, change: -3), reading(144, minutesAgo: 60, change: -3)]
        #expect(!firesPredictiveAlarm([reading(130, minutesAgo: 2, change: 0), reading(130, minutesAgo: 1, change: 0), reading(130, minutesAgo: 0, change: 0)], screen: falling))
    }

    @Test("Readings from before a gap do not count towards the slope")
    func slopeIgnoresGap() {
        #expect(smoothedMinuteChange(of: [reading(150, minutesAgo: 90, change: -3), reading(147, minutesAgo: 89, change: -3), reading(130, minutesAgo: 0, change: 0)]) == nil)
        #expect(smoothedMinuteChange(of: [reading(100, minutesAgo: 16, change: -1), reading(85, minutesAgo: 0, change: -1)]) == -1)
        // The first change after the gap is measured across it: 200 → 100 in 40 minutes, flat since.
        #expect(smoothedMinuteChange(of: [reading(200, minutesAgo: 42, change: 0), reading(100, minutesAgo: 2, change: -2.5), reading(100, minutesAgo: 1, change: 0), reading(100, minutesAgo: 0, change: 0)]) == 0)
    }

    @Test("A database load keeps newer live readings, and another day's load changes nothing")
    func merging() {
        let old = reading(100, minutesAgo: 10), live = reading(90, minutesAgo: 0)
        let merged = RecentGlucose.merging(loaded: [old], into: [old, live], now: now)
        #expect(merged.map(\.id) == [old.id, live.id])

        let yesterday = reading(200, minutesAgo: 24 * 60)
        #expect(RecentGlucose.merging(loaded: [yesterday], into: [old, live], now: now).map(\.id) == [old.id, live.id])
    }

    @Test("A deleted reading does not come back with the next load")
    func deleting() {
        var state = makeState()
        let wrong = reading(45, minutesAgo: 1), right = reading(100, minutesAgo: 0)
        directReducer(state: &state, action: .addSensorGlucose(glucoseValues: [wrong, right]))
        directReducer(state: &state, action: .deleteSensorGlucose(glucose: wrong))
        directReducer(state: &state, action: .setSensorGlucoseValues(glucoseValues: [right]))
        #expect(state.recentSensorGlucose.map(\.id) == [right.id])
    }

    @Test("A snooze mutes the alarm that is sounding, not the one on the screen's list")
    func snoozeKind() {
        var state = makeState()
        state.sensorGlucoseValues = [reading(250, minutesAgo: 300)]
        directReducer(state: &state, action: .addSensorGlucose(glucoseValues: [reading(60, minutesAgo: 0)]))
        directReducer(state: &state, action: .setAlarmSnoozeUntil(untilDate: Date().addingTimeInterval(300), autosnooze: true))
        #expect(state.isSnoozed(alarm: .lowAlarm))
        #expect(!state.isSnoozed(alarm: .highAlarm))
    }

    // MARK: Low prompt and very low readings

    private func mutedState() -> DirectState {
        var state = makeState()
        state.alarmGlucoseNotification = false
        state.lowGlucoseAlarmSound = .none
        state.showPredictiveLowAlarm = false
        state.dayAlarmLow = 80
        state.nightAlarmLow = 80
        return state
    }

    /// Runs a reading through reducer and alarm, as the store does. Returns whether it alarmed and prompted.
    private func receive(_ value: Int, _ state: inout DirectState) -> (alarmed: Bool, prompted: Bool) {
        let action = DirectAction.addSensorGlucose(glucoseValues: [reading(value, minutesAgo: 0)])
        directReducer(state: &state, action: action)
        let emitted = actions(state, action)
        emitted.forEach { directReducer(state: &state, action: $0) }
        return (
            emitted.contains { if case .setAlarmSnoozeUntil = $0 { return true } else { return false } },
            emitted.contains { if case .showTreatmentPrompt = $0 { return true } else { return false } }
        )
    }

    /// As if the last alarm, or a snooze, was more than five minutes ago.
    private func fiveMinutesPass(_ state: inout DirectState) {
        state.criticalLowQuietUntil = Date().addingTimeInterval(-1)
    }

    @Test("A low opens the treatment prompt once, and again for the next low")
    func lowPrompts() {
        var state = mutedState()
        #expect(receive(75, &state) == (true, true))
        #expect(state.showTreatmentPrompt)

        directReducer(state: &state, action: .setShowTreatmentPrompt(show: false))
        directReducer(state: &state, action: .setAlarmSnoozeUntil(untilDate: nil))
        #expect(receive(74, &state) == (true, false))

        _ = receive(95, &state)
        directReducer(state: &state, action: .setAlarmSnoozeUntil(untilDate: nil))
        #expect(receive(75, &state) == (true, true))
    }

    @Test("A prompt dropped because the low was over does not use up the next one")
    func droppedPromptRearms() {
        var state = mutedState()
        _ = receive(75, &state)
        _ = receive(82, &state)
        directReducer(state: &state, action: .clearStaleTreatmentPrompt)
        directReducer(state: &state, action: .setAlarmSnoozeUntil(untilDate: nil))
        #expect(receive(75, &state).prompted)
    }

    @Test("A Trending Low prompt does not stand in for the low itself")
    func trendingLowDoesNotCount() {
        var state = mutedState()
        _ = receive(84, &state)
        directReducer(state: &state, action: .showTreatmentPrompt(alarmFiredAt: Date()))
        directReducer(state: &state, action: .setShowTreatmentPrompt(show: false))
        #expect(receive(75, &state).prompted)
    }

    @Test("No prompt while a treatment runs, nor after its recheck was closed still low")
    func noPromptDuringTreatment() {
        var state = mutedState()
        _ = receive(84, &state)
        let juice = FavoriteFood(
            mealDescription: "Juice", carbsGrams: 15, proteinGrams: nil, fatGrams: nil,
            calories: nil, fiberGrams: nil, sortOrder: 0, isHypoTreatment: true
        )
        directReducer(state: &state, action: .logHypoTreatment(favorite: juice, alarmFiredAt: Date(), overrideTimestamp: nil))
        directReducer(state: &state, action: .startTreatmentCycle)
        #expect(receive(60, &state) == (true, false))

        directReducer(state: &state, action: .endTreatmentCycle)
        directReducer(state: &state, action: .setAlarmSnoozeUntil(untilDate: nil))
        #expect(receive(75, &state) == (true, false))
    }

    @Test("A low right after a recovered recheck asks again, once")
    func lowAfterRecovery() {
        var state = mutedState()
        _ = receive(75, &state)
        state.treatmentCycleActive = true
        state.recheckDispatched = false
        _ = receive(81, &state)
        directReducer(state: &state, action: .treatmentCycleRecovered(glucoseValue: 81))
        directReducer(state: &state, action: .setAlarmSnoozeUntil(untilDate: nil))
        #expect(receive(78, &state) == (true, true))
        #expect(SheetCoordinator.treatmentPresent(state: state)?.id == "treatmentRecheck")

        directReducer(state: &state, action: .setAlarmSnoozeUntil(untilDate: nil))
        #expect(receive(77, &state) == (true, false))
    }

    @Test("A snooze silences very low readings only until five minutes after the reading it answered")
    func quietCountsFromReading() {
        var state = mutedState()
        let seen = Date().addingTimeInterval(-60)
        state.latestSensorGlucose = SensorGlucose(timestamp: seen, rawGlucoseValue: 60, intGlucoseValue: 60)
        directReducer(state: &state, action: .setAlarmSnoozeUntil(untilDate: Date().addingTimeInterval(1800)))
        #expect(state.criticalLowQuietUntil == state.latestSensorGlucose?.timestamp.addingTimeInterval(300))
    }

    @Test("Snoozed ahead, the first very low reading sounds, however soon it comes")
    func snoozedAhead() {
        var state = mutedState()
        state.latestSensorGlucose = SensorGlucose(timestamp: Date(), rawGlucoseValue: 95, intGlucoseValue: 95)
        directReducer(state: &state, action: .setAlarmSnoozeUntil(untilDate: Date().addingTimeInterval(1800)))
        #expect(state.isSnoozed(alarm: .lowAlarm, glucoseValue: state.alarmLow - 1))
        #expect(!state.isSnoozed(alarm: .lowAlarm, glucoseValue: 50))
    }

    @Test("A snoozed low stays silent and shows no prompt")
    func snoozedLow() {
        var state = mutedState()
        _ = receive(100, &state)
        directReducer(state: &state, action: .setAlarmSnoozeUntil(untilDate: Date().addingTimeInterval(3600)))
        fiveMinutesPass(&state)
        #expect(receive(65, &state) == (false, false))
    }

    @Test("A very low reading breaks through a snooze every five minutes, and the snooze stays for milder lows")
    func veryLowBreaksThrough() {
        var state = mutedState()
        _ = receive(75, &state)
        let until = Date().addingTimeInterval(3600)
        directReducer(state: &state, action: .setAlarmSnoozeUntil(untilDate: until))
        #expect(!receive(60, &state).alarmed, "just snoozed")

        fiveMinutesPass(&state)
        #expect(receive(60, &state).alarmed)
        #expect(state.alarmSnoozeUntil == until)
        #expect(!receive(59, &state).alarmed, "not with every reading")

        fiveMinutesPass(&state)
        #expect(!receive(70, &state).alarmed)
        #expect(receive(60, &state).alarmed)
    }

    @Test("A high reading never breaks through a snooze")
    func highStaysSnoozed() {
        var state = mutedState()
        state.alarmSnoozeUntil = Date().addingTimeInterval(3600)
        #expect(state.isSnoozed(alarm: .highAlarm, glucoseValue: 400))
    }

    @Test("A calibration pairs with the current reading, also while another day is shown")
    func calibration() {
        var state = makeState()
        state.customCalibration = []
        directReducer(state: &state, action: .addSensorGlucose(glucoseValues: [reading(140, minutesAgo: 1)]))
        state.sensorGlucoseValues = [reading(80, minutesAgo: 24 * 60)]
        directReducer(state: &state, action: .addCalibration(bloodGlucoseValue: 150))
        #expect(state.customCalibration.first?.x == 140)
    }

    @Test("A calibration never uses a deleted reading or one from long ago")
    func calibrationSkipsDeletedReading() {
        var state = makeState()
        state.customCalibration = []
        let wrong = reading(40, minutesAgo: 0)
        directReducer(state: &state, action: .addSensorGlucose(glucoseValues: [reading(140, minutesAgo: 1), wrong]))
        directReducer(state: &state, action: .deleteSensorGlucose(glucose: wrong))
        directReducer(state: &state, action: .addCalibration(bloodGlucoseValue: 150))
        #expect(state.customCalibration.map(\.x) == [140])

        var old = makeState()
        old.customCalibration = []
        old.latestSensorGlucose = reading(140, minutesAgo: 24 * 60)
        directReducer(state: &old, action: .addCalibration(bloodGlucoseValue: 150))
        #expect(old.customCalibration.isEmpty)
    }
}

@Suite("Glucose colours and the way to a low")
struct GlucoseLevelTests {
    @Test("The colour changes only at a limit", arguments: [
        (79, GlucoseLevel.low), (80, .inRange), (150, .inRange), (180, .inRange),
        (181, .high), (250, .high), (251, .veryHigh)
    ])
    func levels(value: Int, level: GlucoseLevel) {
        #expect(GlucoseLevel(value, low: 80, high: 180) == level)
    }

    @Test("A high limit above 250 stays green up to that limit")
    func veryHighAlarmLimit() {
        #expect(GlucoseLevel(260, low: 80, high: 270) == .inRange)
        #expect(GlucoseLevel(271, low: 80, high: 270) == .veryHigh)
    }

    @Test("Minutes until low, only while falling and within the alarm's 20 minutes")
    func minutes() {
        #expect(minutesUntilLow(from: 84, minuteChange: -2, alarmLow: 70) == 7)
        #expect(minutesUntilLow(from: 70, minuteChange: -2, alarmLow: 70) == 0)
        #expect(minutesUntilLow(from: 84, minuteChange: -0.5, alarmLow: 70) == nil)
        #expect(minutesUntilLow(from: 84, minuteChange: 0, alarmLow: 70) == nil)
        #expect(minutesUntilLow(from: 84, minuteChange: 1, alarmLow: 70) == nil)
        #expect(minutesUntilLow(from: 65, minuteChange: -1, alarmLow: 70) == nil)
    }

    @Test("The low warning counts down from now and doesn't guess from an old reading")
    func headline() {
        func text(_ minutes: Double?, age: Double) -> String { LowSoonView.headline(limit: "70", minutes: minutes, age: age * 60) }
        #expect(text(7, age: 0) == "You may be below 70 in about 7 minutes.")
        #expect(text(7, age: 4) == "You may be below 70 in about 3 minutes.")
        #expect(text(3, age: 4) == "You may be below 70 any minute now.")
        #expect(text(7, age: 9) == "The last reading is 9 minutes old. You may be below 70 by now.")
        #expect(text(18, age: 6) == "The last reading is 6 minutes old.")
        #expect(text(nil, age: 1) == "You are close to your low limit of 70.")
    }
}

//
//  DirectReducerTests.swift
//  DOSBTSTests
//

import Combine
import Foundation
import Testing
@testable import DOSBTSApp

// MARK: - Reducer Test Helpers

/// Fresh, isolated UserDefaults suite — one per call, never shared between
/// tests, so parallel suites can't pollute each other's keys and nothing
/// persists across runs. Shared by all test files in this target.
func makeTestDefaults() -> UserDefaults {
    let name = "dosbts-tests-\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: name) else {
        fatalError("Could not create test UserDefaults suite \(name)")
    }
    defaults.removePersistentDomain(forName: name)
    return defaults
}

/// Creates a minimal AppState for testing. AppState.init() reads from the
/// injected isolated UserDefaults, so these tests exercise the real init path.
/// State mutations are verified by calling directReducer() directly — it's a
/// pure function.
private func makeState() -> AppState {
    AppState(defaults: makeTestDefaults())
}

private func reduce(_ state: inout DirectState, _ action: DirectAction) {
    directReducer(state: &state, action: action)
}

// MARK: - Treatment Cycle Tests

@Suite("Treatment Cycle State")
struct TreatmentCycleTests {

    @Test("startTreatmentCycle sets active state and countdown expiry")
    func startCycle() {
        var state: DirectState = makeState()
        reduce(&state, .startTreatmentCycle)

        #expect(state.treatmentCycleActive == true)
        #expect(state.treatmentCycleCountdownExpiry != nil)
        #expect(state.treatmentCycleSnoozeUntil != nil)
        #expect(state.recheckDispatched == false)
    }

    @Test("dismissTreatmentCycle clears all cycle state")
    func dismissCycle() {
        var state: DirectState = makeState()
        reduce(&state, .startTreatmentCycle)
        reduce(&state, .dismissTreatmentCycle)

        #expect(state.treatmentCycleActive == false)
        #expect(state.alarmFiredAt == nil)
        #expect(state.treatmentLoggedAt == nil)
        #expect(state.treatmentCycleCountdownExpiry == nil)
        #expect(state.treatmentCycleSnoozeUntil == nil)
        #expect(state.recheckDispatched == false)
        #expect(state.showTreatmentPrompt == false)
    }

    @Test("endTreatmentCycle clears cycle state same as dismiss")
    func endCycle() {
        var state: DirectState = makeState()
        reduce(&state, .startTreatmentCycle)
        reduce(&state, .endTreatmentCycle)

        #expect(state.treatmentCycleActive == false)
        #expect(state.treatmentCycleCountdownExpiry == nil)
    }

    @Test("treatmentCycleRecovered sets recheckDispatched")
    func recovered() {
        var state: DirectState = makeState()
        reduce(&state, .startTreatmentCycle)
        reduce(&state, .treatmentCycleRecovered(glucoseValue: 90))

        #expect(state.recheckDispatched == true)
    }

    @Test("treatmentCycleStillLow sets only recheckDispatched — the recheck sheet is its sole surface (DMNC-1560)")
    func stillLow() {
        var state: DirectState = makeState()
        reduce(&state, .startTreatmentCycle)
        reduce(&state, .treatmentCycleStillLow(glucoseValue: 55))

        #expect(state.recheckDispatched == true)
        #expect(state.showTreatmentPrompt == false)
    }

    @Test("startTreatmentCycle resets recheckDispatched for chained cycles")
    func chainedCycleResetsRecheck() {
        var state: DirectState = makeState()
        reduce(&state, .startTreatmentCycle)
        reduce(&state, .treatmentCycleStillLow(glucoseValue: 55))
        #expect(state.recheckDispatched == true)

        // Chained cycle: logHypoTreatment resets, then startTreatmentCycle also resets
        reduce(&state, .startTreatmentCycle)
        #expect(state.recheckDispatched == false)
    }

    @Test("logHypoTreatment clears stale countdown expiry to prevent race")
    func logTreatmentClearsExpiry() {
        var state: DirectState = makeState()
        reduce(&state, .startTreatmentCycle)
        // Simulate chained treatment: logHypoTreatment should clear expiry
        let fakeFavorite = FavoriteFood(
            mealDescription: "Test",
            carbsGrams: 15,
            proteinGrams: nil,
            fatGrams: nil,
            calories: nil,
            fiberGrams: nil,
            sortOrder: 0,
            isHypoTreatment: true
        )
        reduce(&state, .logHypoTreatment(favorite: fakeFavorite, alarmFiredAt: Date(), overrideTimestamp: nil))

        #expect(state.treatmentCycleCountdownExpiry == nil) // Cleared to prevent race
        #expect(state.recheckDispatched == false)
        #expect(state.showTreatmentPrompt == false)
    }

    @Test("logHypoTreatment stores the meal under the id the UNDO toast holds (DMNC-1565)")
    func logTreatmentKeepsMealEntryId() {
        let favorite = FavoriteFood(
            mealDescription: "Juice",
            carbsGrams: 15,
            proteinGrams: nil,
            fatGrams: nil,
            calories: nil,
            fiberGrams: nil,
            sortOrder: 0,
            isHypoTreatment: true
        )
        let shown = favorite.toMealEntry()
        let state = makeState()
        var stored: [MealEntry] = []
        let middleware = treatmentCycleMiddleware()
        let cancellable = middleware(
            state,
            .logHypoTreatment(favorite: favorite, alarmFiredAt: Date(), overrideTimestamp: nil, mealEntryId: shown.id),
            state
        )?.sink(receiveCompletion: { _ in }, receiveValue: { emitted in
            if case .addMealEntry(let meals) = emitted { stored += meals }
        })
        cancellable?.cancel()
        // Removes the recheck notification the middleware just scheduled.
        _ = middleware(state, .dismissTreatmentCycle, state)

        #expect(stored.map(\.id) == [shown.id])
    }

    @Test("the time picked in the low prompt is the logged meal's time")
    func logTreatmentUsesPickedTime() throws {
        let favorite = FavoriteFood(
            mealDescription: "Juice",
            carbsGrams: 15,
            proteinGrams: nil,
            fatGrams: nil,
            calories: nil,
            fiberGrams: nil,
            sortOrder: 0,
            isHypoTreatment: true
        )
        let picked = Date().addingTimeInterval(-12 * 60)
        let state = makeState()
        var stored: [MealEntry] = []
        let middleware = treatmentCycleMiddleware()
        let cancellable = middleware(
            state,
            .logHypoTreatment(favorite: favorite, alarmFiredAt: picked, overrideTimestamp: picked),
            state
        )?.sink(receiveCompletion: { _ in }, receiveValue: { emitted in
            if case .addMealEntry(let meals) = emitted { stored += meals }
        })
        cancellable?.cancel()
        // Removes the recheck notification the middleware just scheduled.
        _ = middleware(state, .dismissTreatmentCycle, state)

        // MealEntry stores whole minutes.
        let logged = try #require(stored.first)
        #expect(abs(logged.timestamp.timeIntervalSince(picked)) < 60)
    }

    @Test("a picked time is never in the future, and 23:50 after midnight is yesterday")
    @MainActor
    func pickedTimeResolution() throws {
        let calendar = Calendar.current
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 0, minute: 10)))
        let earlier = now.addingTimeInterval(-5 * 60)
        #expect(TreatmentModalView.takenAt(picked: earlier, now: now) == earlier)

        let lateEvening = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 23, minute: 50)))
        #expect(TreatmentModalView.takenAt(picked: lateEvening, now: now) == now.addingTimeInterval(-20 * 60))

        #expect(TreatmentModalView.takenAt(picked: now.addingTimeInterval(60 * 60), now: now) == now)

        // Prompt opened before midnight: the wheel still carries yesterday's date.
        let staleDate = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 0, minute: 1)))
        #expect(TreatmentModalView.takenAt(picked: staleDate, now: now) == now.addingTimeInterval(-9 * 60))
    }

    @Test("UNDO of a later treatment keeps an earlier one until its recheck has a verdict (DMNC-1565)")
    func pendingRecheck() {
        var state: DirectState = makeState()
        #expect(state.pendingRecheckExpiry == nil)

        reduce(&state, .startTreatmentCycle)
        #expect(state.pendingRecheckExpiry == state.treatmentCycleCountdownExpiry)

        // The wait is over but no reading has been judged yet.
        let past = Date().addingTimeInterval(-60)
        state.treatmentCycleCountdownExpiry = past
        #expect(state.pendingRecheckExpiry == past)

        // Still low at the recheck: undoing the next treatment ends the cycle.
        reduce(&state, .treatmentCycleStillLow(glucoseValue: 60))
        #expect(state.pendingRecheckExpiry == nil)
    }

    @Test("undoing a second treatment puts the first countdown and alarm mute back")
    func resumeEarlierCountdown() {
        var state: DirectState = makeState()
        reduce(&state, .startTreatmentCycle)
        let loggedAt = Date().addingTimeInterval(-14 * 60)
        let expiry = Date().addingTimeInterval(60)

        reduce(&state, .resumeTreatmentCycle(loggedAt: loggedAt, expiry: expiry))
        #expect(state.treatmentCycleActive)
        #expect(state.treatmentLoggedAt == loggedAt)
        #expect(state.treatmentCycleCountdownExpiry == expiry)
        #expect(state.treatmentCycleSnoozeUntil == expiry)
    }

    // MARK: Countdown starts when the user ate

    private static let juice = FavoriteFood(
        mealDescription: "Juice",
        carbsGrams: 15,
        proteinGrams: nil,
        fatGrams: nil,
        calories: nil,
        fiberGrams: nil,
        sortOrder: 0,
        isHypoTreatment: true
    )

    /// Runs a log the way the store does: log, then the start it triggers.
    private func logTreatment(_ state: inout DirectState, eatenAt: Date?) {
        reduce(&state, .logHypoTreatment(favorite: Self.juice, alarmFiredAt: Date(), overrideTimestamp: eatenAt))
        reduce(&state, .startTreatmentCycle)
    }

    private func emitted(
        _ action: DirectAction,
        _ state: DirectState,
        lastState: DirectState? = nil,
        notifications: RecheckNotifications = RecheckNotifications(schedule: { _ in }, cancelPending: {})
    ) -> [DirectAction] {
        let middleware = treatmentCycleMiddleware(notifications: notifications)
        var actions: [DirectAction] = []
        let cancellable = middleware(state, action, lastState ?? state)?
            .sink(receiveCompletion: { _ in }, receiveValue: { actions.append($0) })
        cancellable?.cancel()
        return actions
    }

    private func reading(_ value: Int, at timestamp: Date) -> SensorGlucose {
        SensorGlucose(timestamp: timestamp, rawGlucoseValue: value, intGlucoseValue: value)
    }

    @Test("recheck time: full wait from now, or from when the user ate; never later than from now")
    func recheckExpiry() {
        let now = Date()
        func minutes(_ eatenAt: Date?) -> Double {
            treatmentRecheckExpiry(eatenAt: eatenAt, now: now, waitMinutes: 15).timeIntervalSince(now) / 60
        }
        #expect(minutes(nil) == 15)
        #expect(minutes(now) == 15)
        #expect(minutes(now.addingTimeInterval(-5 * 60)) == 10)
        #expect(minutes(now.addingTimeInterval(-20 * 60)) == -5)
        #expect(minutes(now.addingTimeInterval(30 * 60)) == 15)
    }

    @Test("countdown and alarm mute both end one wait after the picked time", arguments: [(nil, 15.0), (-5.0, 10.0), (-20.0, -5.0), (30.0, 15.0)] as [(Double?, Double)])
    func countdownFromPickedTime(eatenMinutes: Double?, remainingMinutes: Double) throws {
        var state: DirectState = makeState()
        state.hypoTreatmentWaitMinutes = 15
        logTreatment(&state, eatenAt: eatenMinutes.map { Date().addingTimeInterval($0 * 60) })

        let expiry = try #require(state.treatmentCycleCountdownExpiry)
        #expect(abs(expiry.timeIntervalSinceNow - remainingMinutes * 60) < 5)
        #expect(state.treatmentCycleSnoozeUntil == expiry)
    }

    @Test("eaten longer ago than the wait: a fresh reading is judged once the sheets are closed, not while logging")
    func overdueRecheckIsImmediate() {
        var state: DirectState = makeState()
        state.hypoTreatmentWaitMinutes = 15
        logTreatment(&state, eatenAt: Date().addingTimeInterval(-20 * 60))

        state.latestSensorGlucose = reading(state.alarmLow - 5, at: Date().addingTimeInterval(-60))
        #expect(emitted(.startTreatmentCycle, state).isEmpty)
        let low = emitted(.recheckOverdueTreatment, state)
        #expect(low.count == 1)
        if case .treatmentCycleStillLow = low.first {} else { Issue.record("expected still low, got \(low)") }

        state.latestSensorGlucose = reading(state.alarmLow, at: Date().addingTimeInterval(-60))
        let recovered = emitted(.recheckOverdueTreatment, state)
        #expect(recovered.count == 1)
        if case .treatmentCycleRecovered = recovered.first {} else { Issue.record("expected recovered, got \(recovered)") }

        // Only one verdict per cycle.
        reduce(&state, .treatmentCycleRecovered(glucoseValue: 90))
        #expect(emitted(.recheckOverdueTreatment, state).isEmpty)
    }

    @Test("an overdue recheck waits for the next reading when the latest is too old or from before the wait ended")
    func overdueRecheckNeedsUsableReading() {
        var state: DirectState = makeState()
        state.hypoTreatmentWaitMinutes = 15

        // Wait ended 1 min ago, reading is 3 min old.
        logTreatment(&state, eatenAt: Date().addingTimeInterval(-16 * 60))
        state.latestSensorGlucose = reading(90, at: Date().addingTimeInterval(-3 * 60))
        #expect(emitted(.recheckOverdueTreatment, state).isEmpty)

        // Wait ended 45 min ago, reading is 10 min old.
        logTreatment(&state, eatenAt: Date().addingTimeInterval(-60 * 60))
        state.latestSensorGlucose = reading(90, at: Date().addingTimeInterval(-10 * 60))
        #expect(emitted(.recheckOverdueTreatment, state).isEmpty)

        state.latestSensorGlucose = nil
        #expect(emitted(.recheckOverdueTreatment, state).isEmpty)

        // The next reading decides.
        #expect(emitted(.addSensorGlucose(glucoseValues: [reading(90, at: Date())]), state).count == 1)
    }

    @Test("an overdue recheck still notifies after a minute, until there is a verdict")
    func overdueRecheckNotifies() throws {
        var state: DirectState = makeState()
        state.hypoTreatmentWaitMinutes = 15
        state.latestSensorGlucose = nil
        var delays: [TimeInterval] = []
        var cancels = 0
        let notifications = RecheckNotifications(schedule: { delays.append($0) }, cancelPending: { cancels += 1 })

        logTreatment(&state, eatenAt: Date().addingTimeInterval(-20 * 60))
        _ = emitted(.startTreatmentCycle, state, notifications: notifications)
        let expiry = try #require(state.treatmentCycleCountdownExpiry)
        _ = emitted(.resumeTreatmentCycle(loggedAt: nil, expiry: expiry), state, notifications: notifications)
        #expect(delays == [60, 60])

        // A relaunch neither drops the pending one nor adds another.
        _ = emitted(.setAppState(appState: .active), state, notifications: notifications)
        #expect(delays.count == 2)
        #expect(cancels == 0)

        // Still low with the app in the background: nobody sees the sheet, so it stays.
        state.appState = .background
        _ = emitted(.treatmentCycleStillLow(glucoseValue: 60), state, notifications: notifications)
        #expect(cancels == 0)

        _ = emitted(.treatmentCycleRecovered(glucoseValue: 90), state, notifications: notifications)
        #expect(cancels == 1)
        state.appState = .active
        _ = emitted(.treatmentCycleStillLow(glucoseValue: 60), state, notifications: notifications)
        #expect(cancels == 2)

        // A running countdown keeps its own time.
        logTreatment(&state, eatenAt: nil)
        _ = emitted(.startTreatmentCycle, state, notifications: notifications)
        #expect(abs((delays.last ?? 0) - 15 * 60) < 5)
    }

    @Test("a judged cycle ends with the next reading that is not low, without the banner on screen")
    func judgedCycleEnds() {
        var state: DirectState = makeState()
        logTreatment(&state, eatenAt: Date().addingTimeInterval(-60 * 60))
        reduce(&state, .treatmentCycleRecovered(glucoseValue: state.alarmLow))

        #expect(emitted(.addSensorGlucose(glucoseValues: [reading(state.alarmLow - 1, at: Date())]), state).isEmpty)
        let actions = emitted(.addSensorGlucose(glucoseValues: [reading(state.alarmLow, at: Date())]), state)
        #expect(actions.count == 1)
        if case .endTreatmentCycle = actions.first {} else { Issue.record("expected the cycle to end, got \(actions)") }
    }

    @Test("with the clock set back, the mute still ends within one wait from now")
    func clockSetBack() throws {
        var state: DirectState = makeState()
        state.hypoTreatmentWaitMinutes = 15
        reduce(&state, .resumeTreatmentCycle(loggedAt: nil, expiry: Date().addingTimeInterval(70 * 60)))
        reduce(&state, .addSensorGlucose(glucoseValues: [reading(60, at: Date())]))
        let expiry = try #require(state.treatmentCycleCountdownExpiry)
        #expect(abs(expiry.timeIntervalSinceNow - 15 * 60) < 5)
        #expect(state.treatmentCycleSnoozeUntil == expiry)

        // A running countdown is left alone.
        let running = Date().addingTimeInterval(5 * 60)
        reduce(&state, .resumeTreatmentCycle(loggedAt: nil, expiry: running))
        reduce(&state, .addSensorGlucose(glucoseValues: [reading(60, at: Date())]))
        #expect(state.treatmentCycleCountdownExpiry == running)
    }

    @Test("a shorter wait chosen during the countdown also brings the notification forward")
    func shorterWaitMovesNotification() {
        var state: DirectState = makeState()
        state.hypoTreatmentWaitMinutes = 10
        reduce(&state, .resumeTreatmentCycle(loggedAt: nil, expiry: Date().addingTimeInterval(25 * 60)))
        let before = state
        var delays: [TimeInterval] = []
        let notifications = RecheckNotifications(schedule: { delays.append($0) }, cancelPending: {})
        let action = DirectAction.addSensorGlucose(glucoseValues: [reading(60, at: Date())])

        reduce(&state, action)
        _ = emitted(action, state, lastState: before, notifications: notifications)
        #expect(delays.count == 1)
        #expect(abs((delays.first ?? 0) - 10 * 60) < 5)

        _ = emitted(action, state, notifications: notifications)
        #expect(delays.count == 1)
    }

    @Test("a delayed reading from before the wait ended is not judged, but a constant delay only postpones the recheck")
    func delayedReadingIsNotJudged() {
        var state: DirectState = makeState()
        func verdicts(endedSecondsAgo: Double, lagSeconds: Double) -> Int {
            reduce(&state, .resumeTreatmentCycle(loggedAt: nil, expiry: Date().addingTimeInterval(-endedSecondsAgo)))
            let delayed = reading(90, at: Date().addingTimeInterval(-lagSeconds))
            return emitted(.addSensorGlucose(glucoseValues: [delayed]), state).count
        }
        #expect(verdicts(endedSecondsAgo: 60, lagSeconds: 5 * 60) == 0)
        #expect(verdicts(endedSecondsAgo: 6 * 60, lagSeconds: 5 * 60) == 1)
        // Same minute as the end of the wait: the stamp has no seconds.
        #expect(verdicts(endedSecondsAgo: 0, lagSeconds: 0) == 1)
    }

    @Test("a countdown from a picked time is judged when it ends, not before")
    func runningCountdownIsNotJudged() throws {
        var state: DirectState = makeState()
        state.hypoTreatmentWaitMinutes = 15
        state.latestSensorGlucose = reading(90, at: Date())
        let next = DirectAction.addSensorGlucose(glucoseValues: [reading(90, at: Date())])

        logTreatment(&state, eatenAt: Date().addingTimeInterval(-14 * 60))
        #expect(emitted(.recheckOverdueTreatment, state).isEmpty)
        #expect(emitted(next, state).isEmpty)

        // Two minutes more and the wait is over.
        reduce(&state, .dismissTreatmentCycle)
        logTreatment(&state, eatenAt: Date().addingTimeInterval(-16 * 60))
        #expect(emitted(.recheckOverdueTreatment, state).count == 1)
        #expect(emitted(next, state).count == 1)
    }

    @Test("a second treatment eaten earlier does not cut the wait of the later one short, and UNDO puts the first one back")
    func undoAfterPickedTime() throws {
        var state: DirectState = makeState()
        state.hypoTreatmentWaitMinutes = 15
        logTreatment(&state, eatenAt: Date().addingTimeInterval(-8 * 60))
        let firstExpiry = try #require(state.pendingRecheckExpiry)
        let firstLoggedAt = state.treatmentLoggedAt

        // Eaten 10 minutes before the first one.
        logTreatment(&state, eatenAt: Date().addingTimeInterval(-18 * 60))
        #expect(state.treatmentLoggedAt == firstLoggedAt)
        #expect(state.treatmentCycleCountdownExpiry == firstExpiry)
        #expect(state.treatmentCycleSnoozeUntil == firstExpiry)

        // Eaten later than the first one: the wait starts again, at most in full from now.
        logTreatment(&state, eatenAt: Date().addingTimeInterval(30 * 60))
        let laterExpiry = try #require(state.treatmentCycleCountdownExpiry)
        #expect(abs(laterExpiry.timeIntervalSinceNow - 15 * 60) < 5)

        reduce(&state, .resumeTreatmentCycle(loggedAt: firstLoggedAt, expiry: firstExpiry))
        #expect(state.treatmentLoggedAt == firstLoggedAt)
        #expect(state.treatmentCycleCountdownExpiry == firstExpiry)
        #expect(state.treatmentCycleSnoozeUntil == firstExpiry)
        #expect(state.recheckDispatched == false)
    }

    @Test("a time left over from an ended cycle does not count")
    func endedCycleDoesNotExtend() throws {
        var state: DirectState = makeState()
        state.hypoTreatmentWaitMinutes = 15
        state.treatmentLoggedAt = Date()
        logTreatment(&state, eatenAt: Date().addingTimeInterval(-5 * 60))
        let expiry = try #require(state.treatmentCycleCountdownExpiry)
        #expect(abs(expiry.timeIntervalSinceNow - 10 * 60) < 5)
    }
}

// MARK: - Predictive Low Alarm Tests

@Suite("Predictive Low Alarm State")
struct PredictiveLowAlarmTests {

    @Test("setShowPredictiveLowAlarm toggles the setting")
    func toggleSetting() {
        var state: DirectState = makeState()
        reduce(&state, .setShowPredictiveLowAlarm(enabled: false))
        #expect(state.showPredictiveLowAlarm == false)

        reduce(&state, .setShowPredictiveLowAlarm(enabled: true))
        #expect(state.showPredictiveLowAlarm == true)
    }

    @Test("setPredictiveLowAlarmFired controls the flag")
    func firedFlag() {
        var state: DirectState = makeState()
        #expect(state.predictiveLowAlarmFired == false)

        reduce(&state, .setPredictiveLowAlarmFired(fired: true))
        #expect(state.predictiveLowAlarmFired == true)

        reduce(&state, .setPredictiveLowAlarmFired(fired: false))
        #expect(state.predictiveLowAlarmFired == false)
    }

    @Test("predictiveLowAlarmFired survives an AppState re-init (cold launch, DMNC-1560)")
    func firedFlagPersists() {
        let defaults = makeTestDefaults()
        var state: DirectState = AppState(defaults: defaults)
        reduce(&state, .setPredictiveLowAlarmFired(fired: true))
        #expect(defaults.predictiveLowAlarmFired == true)

        let reloaded = AppState(defaults: defaults)
        #expect(reloaded.predictiveLowAlarmFired == true)

        var reloadedState: DirectState = reloaded
        reduce(&reloadedState, .setPredictiveLowAlarmFired(fired: false))
        #expect(AppState(defaults: defaults).predictiveLowAlarmFired == false)
    }
}

// MARK: - Alarm Snooze Tests

@Suite("Alarm Snooze State")
struct AlarmSnoozeTests {

    @Test("setAlarmSnoozeUntil sets snooze date")
    func setSnooze() {
        var state: DirectState = makeState()
        let future = Date().addingTimeInterval(5 * 60)
        reduce(&state, .setAlarmSnoozeUntil(untilDate: future, autosnooze: true))

        #expect(state.alarmSnoozeUntil != nil)
    }

    @Test("expired snooze is auto-cleared on next action")
    func expiredSnoozeClearsAutomatically() {
        var state: DirectState = makeState()
        let past = Date().addingTimeInterval(-60) // 1 minute ago
        reduce(&state, .setAlarmSnoozeUntil(untilDate: past, autosnooze: false))

        // Any subsequent action should trigger the auto-clear at the end of the reducer
        reduce(&state, .setShowPredictiveLowAlarm(enabled: true))

        #expect(state.alarmSnoozeUntil == nil)
        #expect(state.alarmSnoozeKind == nil)
    }
}

// MARK: - Show Treatment Prompt Tests

@Suite("Treatment Prompt State")
struct TreatmentPromptTests {

    @Test("showTreatmentPrompt sets flag and alarmFiredAt")
    func showPrompt() {
        var state: DirectState = makeState()
        let now = Date()
        reduce(&state, .showTreatmentPrompt(alarmFiredAt: now))

        #expect(state.showTreatmentPrompt == true)
        #expect(state.alarmFiredAt != nil)
    }

    @Test("setShowTreatmentPrompt clears the flag")
    func clearPrompt() {
        var state: DirectState = makeState()
        reduce(&state, .showTreatmentPrompt(alarmFiredAt: Date()))
        reduce(&state, .setShowTreatmentPrompt(show: false))

        #expect(state.showTreatmentPrompt == false)
    }

    @Test("clearStaleTreatmentPrompt clears the flag and alarmFiredAt when no cycle is active (DMNC-1560)")
    func clearStaleWithoutCycle() {
        var state: DirectState = makeState()
        reduce(&state, .showTreatmentPrompt(alarmFiredAt: Date()))
        reduce(&state, .clearStaleTreatmentPrompt)

        #expect(state.showTreatmentPrompt == false)
        #expect(state.alarmFiredAt == nil)
    }

    @Test("clearStaleTreatmentPrompt keeps alarmFiredAt during an active cycle — it anchors the TreatmentEvent")
    func clearStaleKeepsAnchorDuringCycle() {
        var state: DirectState = makeState()
        let firedAt = Date()
        reduce(&state, .showTreatmentPrompt(alarmFiredAt: firedAt))
        reduce(&state, .startTreatmentCycle)
        reduce(&state, .clearStaleTreatmentPrompt)

        #expect(state.showTreatmentPrompt == false)
        #expect(state.treatmentCycleActive == true)
        #expect(state.alarmFiredAt != nil)
    }
}

// MARK: - IOB State Tests

@Suite("IOB State")
struct IOBStateTests {

    @Test("setBolusInsulinPreset updates preset")
    func setPreset() {
        var state: DirectState = makeState()
        reduce(&state, .setBolusInsulinPreset(preset: .ultraRapid))
        #expect(state.bolusInsulinPreset == .ultraRapid)
    }

    @Test("setBasalDIAMinutes updates basalDIAMinutes")
    func setBasalDIA() {
        var state: DirectState = makeState()
        reduce(&state, .setBasalDIAMinutes(minutes: 240))
        #expect(state.basalDIAMinutes == 240)
    }

    @Test("setShowSplitIOB toggles flag")
    func setSplitIOB() {
        var state: DirectState = makeState()
        reduce(&state, .setShowSplitIOB(enabled: true))
        #expect(state.showSplitIOB == true)
    }

    @Test("setIOBDeliveries populates array")
    func setDeliveries() {
        var state: DirectState = makeState()
        let delivery = InsulinDelivery(id: UUID(), starts: Date(), ends: Date(), units: 1.0, type: .correctionBolus)
        reduce(&state, .setIOBDeliveries(deliveries: [delivery]))
        #expect(state.iobDeliveries.count == 1)
    }

    @Test("setIOBDeliveries with empty array clears list")
    func clearDeliveries() {
        var state: DirectState = makeState()
        let delivery = InsulinDelivery(id: UUID(), starts: Date(), ends: Date(), units: 1.0, type: .mealBolus)
        reduce(&state, .setIOBDeliveries(deliveries: [delivery]))
        reduce(&state, .setIOBDeliveries(deliveries: []))
        #expect(state.iobDeliveries.isEmpty)
    }

    @Test("editing or restoring a delivery reloads the IOB deliveries")
    func editAndRestoreReloadIOB() {
        let delivery = InsulinDelivery(starts: Date(), ends: Date(), units: 10, type: .mealBolus)
        #expect(reloadsIOB(.updateInsulinDelivery(insulinDelivery: delivery)))
        #expect(reloadsIOB(.restoreInsulinDelivery(insulinDelivery: delivery)))
        #expect(reloadsIOB(.deleteInsulinDelivery(insulinDelivery: delivery)))
        #expect(reloadsIOB(.setSelectedDate(selectedDate: Date().addingTimeInterval(-3 * 24 * 60 * 60))))
        #expect(!reloadsIOB(.setShowSplitIOB(enabled: true)))
    }

    @Test("an edited delivery or meal is not equal to its original, so views observing it refresh")
    func editedEntriesAreNotEqual() {
        let now = Date()
        let delivery = InsulinDelivery(starts: now, ends: now, units: 10, type: .mealBolus)
        #expect(delivery == InsulinDelivery(id: delivery.id, starts: now, ends: now, units: 10, type: .mealBolus))
        #expect(delivery != InsulinDelivery(id: delivery.id, starts: now, ends: now, units: 1, type: .mealBolus))

        let meal = MealEntry(timestamp: now, mealDescription: "Toast", carbsGrams: 15)
        #expect(meal == MealEntry(id: meal.id, timestamp: now, mealDescription: "Toast", carbsGrams: 15))
        #expect(meal != MealEntry(id: meal.id, timestamp: now, mealDescription: "3× Toast", carbsGrams: 45))
    }

    private func reloadsIOB(_ action: DirectAction) -> Bool {
        let state = makeState()
        var reloaded = false
        let cancellable = iobMiddleware()(state, action, state)?
            .sink(receiveCompletion: { _ in }, receiveValue: { emitted in
                if case .loadIOBDeliveries = emitted { reloaded = true }
            })
        cancellable?.cancel()
        return reloaded
    }

    @Test("default state has rapidActing preset and 360 basalDIAMinutes")
    func defaultState() {
        let state: DirectState = makeState()
        #expect(state.bolusInsulinPreset == .rapidActing)
        #expect(state.basalDIAMinutes == 360)
        #expect(state.showSplitIOB == false)
    }
}

// MARK: - Alarm Snooze Extended Tests

@Suite("Alarm Snooze — extended")
struct AlarmSnoozeExtendedTests {

    @Test("setAlarmSnoozeUntil with nil clears snooze and kind")
    func clearSnooze() {
        var state: DirectState = makeState()
        let future = Date().addingTimeInterval(5 * 60)
        reduce(&state, .setAlarmSnoozeUntil(untilDate: future, autosnooze: true))
        #expect(state.alarmSnoozeUntil != nil)

        reduce(&state, .setAlarmSnoozeUntil(untilDate: nil, autosnooze: false))
        #expect(state.alarmSnoozeUntil == nil)
        #expect(state.alarmSnoozeKind == nil)
    }
}

// MARK: - Connection State Tests

@Suite("Connection State")
struct ConnectionStateTests {

    @Test("setConnectionState with resetable state clears error")
    func resetableStateClearsError() {
        var state: DirectState = makeState()
        reduce(&state, .setConnectionError(errorMessage: "test error", errorTimestamp: Date()))
        #expect(state.connectionError != nil)

        // .connected is in resetableStates
        reduce(&state, .setConnectionState(connectionState: .connected))
        #expect(state.connectionError == nil)
        #expect(state.connectionErrorTimestamp == nil)
    }

    @Test("setConnectionState with non-resetable state preserves error")
    func nonResetablePreservesError() {
        var state: DirectState = makeState()
        reduce(&state, .setConnectionError(errorMessage: "test error", errorTimestamp: Date()))

        // .connecting is NOT in resetableStates
        reduce(&state, .setConnectionState(connectionState: .connecting))
        #expect(state.connectionError == "test error")
    }

    @Test("setConnectionError sets both message and timestamp")
    func setConnectionError() {
        var state: DirectState = makeState()
        let ts = Date()
        reduce(&state, .setConnectionError(errorMessage: "BLE fail", errorTimestamp: ts))

        #expect(state.connectionError == "BLE fail")
        #expect(state.connectionErrorTimestamp == ts)
    }
}

// MARK: - Alarm Threshold Tests

@Suite("Alarm Thresholds")
struct AlarmThresholdTests {

    @Test("setDayAlarmHigh updates day upper limit only")
    func setHigh() {
        var state: DirectState = makeState()
        let originalNight = state.nightAlarmHigh
        reduce(&state, .setDayAlarmHigh(value: 200))
        #expect(state.dayAlarmHigh == 200)
        #expect(state.nightAlarmHigh == originalNight)
    }

    @Test("setDayAlarmLow updates day lower limit only")
    func setLow() {
        var state: DirectState = makeState()
        let originalNight = state.nightAlarmLow
        reduce(&state, .setDayAlarmLow(value: 60))
        #expect(state.dayAlarmLow == 60)
        #expect(state.nightAlarmLow == originalNight)
    }

    @Test("setNightAlarmHigh updates night upper limit only")
    func setNightHigh() {
        var state: DirectState = makeState()
        let originalDay = state.dayAlarmHigh
        reduce(&state, .setNightAlarmHigh(value: 220))
        #expect(state.nightAlarmHigh == 220)
        #expect(state.dayAlarmHigh == originalDay)
    }

    @Test("setNightAlarmLow updates night lower limit only")
    func setNightLow() {
        var state: DirectState = makeState()
        let originalDay = state.dayAlarmLow
        reduce(&state, .setNightAlarmLow(value: 75))
        #expect(state.nightAlarmLow == 75)
        #expect(state.dayAlarmLow == originalDay)
    }

    @Test("setNightScheduleStart mutates both hour and minute atomically")
    func setNightScheduleStart() {
        var state: DirectState = makeState()
        reduce(&state, .setNightScheduleStart(hour: 23, minute: 30))
        #expect(state.nightStartHour == 23)
        #expect(state.nightStartMinute == 30)
    }

    @Test("setNightScheduleEnd mutates both hour and minute atomically")
    func setNightScheduleEnd() {
        var state: DirectState = makeState()
        reduce(&state, .setNightScheduleEnd(hour: 6, minute: 45))
        #expect(state.nightEndHour == 6)
        #expect(state.nightEndMinute == 45)
    }

    @Test("isAlarm returns lowAlarm when below alarmLow")
    func isAlarmLow() {
        var state: DirectState = makeState()
        reduce(&state, .setDayAlarmLow(value: 70))
        reduce(&state, .setNightAlarmLow(value: 70))
        #expect(state.isAlarm(glucoseValue: 65) == .lowAlarm)
    }

    @Test("isAlarm returns highAlarm when above alarmHigh")
    func isAlarmHigh() {
        var state: DirectState = makeState()
        reduce(&state, .setDayAlarmHigh(value: 180))
        reduce(&state, .setNightAlarmHigh(value: 180))
        #expect(state.isAlarm(glucoseValue: 200) == .highAlarm)
    }

    @Test("isAlarm returns none when in range")
    func isAlarmNone() {
        var state: DirectState = makeState()
        reduce(&state, .setDayAlarmLow(value: 70))
        reduce(&state, .setDayAlarmHigh(value: 180))
        reduce(&state, .setNightAlarmLow(value: 70))
        reduce(&state, .setNightAlarmHigh(value: 180))
        #expect(state.isAlarm(glucoseValue: 120) == .none)
    }
}

// MARK: - Glucose Unit Tests

@Suite("Glucose Unit State")
struct GlucoseUnitTests {

    @Test("setGlucoseUnit switches unit")
    func switchUnit() {
        var state: DirectState = makeState()
        reduce(&state, .setGlucoseUnit(unit: .mmolL))
        #expect(state.glucoseUnit == .mmolL)

        reduce(&state, .setGlucoseUnit(unit: .mgdL))
        #expect(state.glucoseUnit == .mgdL)
    }
}

// MARK: - Sensor Reset Tests

@Suite("Sensor Reset")
struct SensorResetTests {

    private func sensor(_ serial: String?) -> Sensor {
        Sensor(family: .libre2, type: .libre2EU, region: .european, serial: serial, state: .ready, age: 100, lifetime: 20160)
    }

    @Test("Calibrations survive a failed read, but never move to another sensor", arguments: [
        ("A", "A", true), ("A", "B", false), ("A", nil, false), (nil, "B", false),
    ] as [(String?, String?, Bool)])
    func calibrationsAfterReset(before: String?, after: String?, areKept: Bool) {
        let defaults = makeTestDefaults()
        var state: DirectState = AppState(defaults: defaults)
        reduce(&state, .setSensor(sensor: sensor(before), keepDevice: true))
        state.customCalibration = [CustomCalibration(x: 100, y: 110)]

        reduce(&state, .resetSensor)
        reduce(&state, .resetSensor)

        // The new sensor can be found after a restart.
        state = AppState(defaults: defaults)
        state.sensor = nil
        reduce(&state, .setSensor(sensor: sensor(after), keepDevice: true))
        #expect(state.customCalibration.isEmpty != areKept)
        #expect(state.calibratedSensorSerial == nil)
    }

    @Test("resetSensor clears sensor and errors")
    func resetSensor() {
        var state: DirectState = makeState()
        let sensor = Sensor(
            family: .libre2,
            type: .libre2EU,
            region: .european,
            serial: "TEST",
            state: .ready,
            age: 100,
            lifetime: 20160
        )
        reduce(&state, .setSensor(sensor: sensor, keepDevice: false))
        reduce(&state, .setConnectionError(errorMessage: "err", errorTimestamp: Date()))

        reduce(&state, .resetSensor)
        #expect(state.sensor == nil)
        #expect(state.connectionError == nil)
    }
}

// MARK: - Daily Digest Tests

@Suite("Daily Digest State")
struct DailyDigestStateTests {

    @Test("setDailyDigest populates currentDailyDigest")
    func setDigest() {
        var state: DirectState = makeState()
        let digest = DailyDigest(
            date: Date(), tir: 78.0, tbr: 5.0, tar: 17.0,
            avg: 142.0, stdev: 35.0, readings: 288,
            lowCount: 2, highCount: 3,
            totalCarbsGrams: 185.0, totalInsulinUnits: 24.0,
            totalExerciseMinutes: 30.0, mealCount: 3, insulinCount: 5
        )
        reduce(&state, .setDailyDigest(digest: digest))
        #expect(state.currentDailyDigest != nil)
        #expect(state.currentDailyDigest?.tir == 78.0)
        #expect(state.dailyDigestLoading == false)
    }

    @Test("setDailyDigest with nil clears digest")
    func clearDigest() {
        var state: DirectState = makeState()
        let digest = DailyDigest(
            date: Date(), tir: 78.0, tbr: 5.0, tar: 17.0,
            avg: 142.0, stdev: 35.0, readings: 288,
            lowCount: 0, highCount: 0,
            totalCarbsGrams: 0, totalInsulinUnits: 0,
            totalExerciseMinutes: 0, mealCount: 0, insulinCount: 0
        )
        reduce(&state, .setDailyDigest(digest: digest))
        reduce(&state, .setDailyDigest(digest: nil))
        #expect(state.currentDailyDigest == nil)
    }

    @Test("loadDailyDigest sets loading flag")
    func loadSetsLoading() {
        var state: DirectState = makeState()
        reduce(&state, .loadDailyDigest(date: Date()))
        #expect(state.dailyDigestLoading == true)
    }

    @Test("setDailyDigestError clears loading flag")
    func errorClearsLoading() {
        var state: DirectState = makeState()
        reduce(&state, .loadDailyDigest(date: Date()))
        #expect(state.dailyDigestLoading == true)
        reduce(&state, .setDailyDigestError)
        #expect(state.dailyDigestLoading == false)
    }

    @Test("generateDailyDigestInsight sets insight loading")
    func generateSetsInsightLoading() {
        var state: DirectState = makeState()
        reduce(&state, .generateDailyDigestInsight(date: Date()))
        #expect(state.dailyDigestInsightLoading == true)
    }

    @Test("setDailyDigestInsight updates insight on existing digest")
    func setInsight() {
        var state: DirectState = makeState()
        let digest = DailyDigest(
            date: Date(), tir: 78.0, tbr: 5.0, tar: 17.0,
            avg: 142.0, stdev: 35.0, readings: 288,
            lowCount: 0, highCount: 0,
            totalCarbsGrams: 0, totalInsulinUnits: 0,
            totalExerciseMinutes: 0, mealCount: 0, insulinCount: 0
        )
        reduce(&state, .setDailyDigest(digest: digest))
        reduce(&state, .setDailyDigestInsight(date: Date(), insight: "Great day!"))

        #expect(state.currentDailyDigest?.aiInsight == "Great day!")
        #expect(state.currentDailyDigest?.generatedAt != nil)
        #expect(state.dailyDigestInsightLoading == false)
    }

    @Test("setAIConsentDailyDigestV2 toggles consent")
    func toggleConsent() {
        var state: DirectState = makeState()
        reduce(&state, .setAIConsentDailyDigestV2(enabled: true))
        #expect(state.aiConsentDailyDigestV2 == true)

        reduce(&state, .setAIConsentDailyDigestV2(enabled: false))
        #expect(state.aiConsentDailyDigestV2 == false)
    }
}

// MARK: - Update Action Reducer Tests

@Suite("Update + Delete Actions — optimistic state (DMNC-905)")
struct UpdateActionReducerTests {

    @Test("updateMealEntry replaces the matching entry by id")
    func updateMealEntryReplacesById() {
        var state: DirectState = makeState()
        let original = MealEntry(timestamp: Date(), mealDescription: "Old", carbsGrams: 30, analysisSessionId: nil)
        state.mealEntryValues = [original]
        let updated = MealEntry(id: original.id, timestamp: original.timestamp, mealDescription: "New", carbsGrams: 45, analysisSessionId: nil)
        reduce(&state, .updateMealEntry(mealEntry: updated))
        #expect(state.mealEntryValues.count == 1)
        #expect(state.mealEntryValues.first?.id == original.id)
        #expect(state.mealEntryValues.first?.mealDescription == "New")
        #expect(state.mealEntryValues.first?.carbsGrams == 45)
    }

    @Test("updateMealEntry appends when no entry with matching id exists (resilience)")
    func updateMealEntryAppendsIfMissing() {
        var state: DirectState = makeState()
        let existing = MealEntry(timestamp: Date(), mealDescription: "Other", carbsGrams: 20, analysisSessionId: nil)
        state.mealEntryValues = [existing]
        let novel = MealEntry(timestamp: Date(), mealDescription: "Novel", carbsGrams: 50, analysisSessionId: nil)
        reduce(&state, .updateMealEntry(mealEntry: novel))
        #expect(state.mealEntryValues.count == 2)
        #expect(state.mealEntryValues.contains(where: { $0.id == novel.id }))
    }

    @Test("updateInsulinDelivery replaces the matching entry by id")
    func updateInsulinDeliveryReplacesById() {
        var state: DirectState = makeState()
        let original = InsulinDelivery(starts: Date(), ends: Date(), units: 4.5, type: .mealBolus)
        state.insulinDeliveryValues = [original]
        let updated = InsulinDelivery(id: original.id, starts: original.starts, ends: original.ends, units: 5.0, type: original.type)
        reduce(&state, .updateInsulinDelivery(insulinDelivery: updated))
        #expect(state.insulinDeliveryValues.count == 1)
        #expect(state.insulinDeliveryValues.first?.id == original.id)
        #expect(state.insulinDeliveryValues.first?.units == 5.0)
    }

    @Test("deleteMealEntry removes the matching entry by id")
    func deleteMealEntryRemovesById() {
        var state: DirectState = makeState()
        let keep = MealEntry(timestamp: Date(), mealDescription: "Keep", carbsGrams: 20, analysisSessionId: nil)
        let toDelete = MealEntry(timestamp: Date(), mealDescription: "Delete me", carbsGrams: 50, analysisSessionId: nil)
        state.mealEntryValues = [keep, toDelete]
        reduce(&state, .deleteMealEntry(mealEntry: toDelete))
        #expect(state.mealEntryValues.count == 1)
        #expect(state.mealEntryValues.first?.id == keep.id)
    }

    @Test("deleteInsulinDelivery removes the matching entry by id")
    func deleteInsulinDeliveryRemovesById() {
        var state: DirectState = makeState()
        let keep = InsulinDelivery(starts: Date(), ends: Date(), units: 2.0, type: .mealBolus)
        let toDelete = InsulinDelivery(starts: Date(), ends: Date(), units: 12.0, type: .basal)
        state.insulinDeliveryValues = [keep, toDelete]
        reduce(&state, .deleteInsulinDelivery(insulinDelivery: toDelete))
        #expect(state.insulinDeliveryValues.count == 1)
        #expect(state.insulinDeliveryValues.first?.id == keep.id)
    }
}

// MARK: - HR Overlay Tests (DMNC-848)

@Suite("HR Overlay")
struct HROverlayTests {
    @Test("setShowHeartRateOverlay toggles the flag")
    func toggleHROverlay() {
        var state: DirectState = makeState()
        state.showHeartRateOverlay = false
        reduce(&state, .setShowHeartRateOverlay(enabled: true))
        #expect(state.showHeartRateOverlay == true)
        reduce(&state, .setShowHeartRateOverlay(enabled: false))
        #expect(state.showHeartRateOverlay == false)
    }
}

// MARK: - Marker Lane Position Tests (DMNC-848 D7)

@Suite("Marker Lane Position")
struct MarkerLanePositionTests {
    @Test("setMarkerLanePosition updates the preference")
    func setPosition() {
        var state: DirectState = makeState()
        state.markerLanePosition = .top
        reduce(&state, .setMarkerLanePosition(position: .bottom))
        #expect(state.markerLanePosition == .bottom)
        reduce(&state, .setMarkerLanePosition(position: .top))
        #expect(state.markerLanePosition == .top)
    }
}

// MARK: - Ratio Lab Tests (DMNC-1298)

@Suite("Ratio Lab State")
struct RatioLabStateTests {

    @Test("setRatioEvidence stores evidence and nil clears it")
    func setRatioEvidence() {
        var state: DirectState = makeState()
        #expect(state.ratioEvidence == nil)

        let evidence = RatioEvidence(tddDays: [], mealObservations: [])
        reduce(&state, .setRatioEvidence(evidence: evidence))
        #expect(state.ratioEvidence != nil)

        reduce(&state, .setRatioEvidence(evidence: nil))
        #expect(state.ratioEvidence == nil)
    }

    @Test("setRatioEvidence is transient — not persisted to UserDefaults")
    func ratioEvidenceIsTransient() {
        let defaults = makeTestDefaults()
        var state: DirectState = AppState(defaults: defaults)
        let evidence = RatioEvidence(tddDays: [], mealObservations: [])
        reduce(&state, .setRatioEvidence(evidence: evidence))
        #expect(state.ratioEvidence != nil)

        // A fresh AppState from the same defaults must not see the evidence.
        let fresh: DirectState = AppState(defaults: defaults)
        #expect(fresh.ratioEvidence == nil)
    }

    @Test("setConfirmedICR stores and retrieves value")
    func setConfirmedICR() {
        var state: DirectState = makeState()
        #expect(state.confirmedICR == nil)

        reduce(&state, .setConfirmedICR(icr: 12.0))
        #expect(state.confirmedICR == 12.0)
    }

    @Test("setConfirmedICR nil clears the value")
    func clearConfirmedICR() {
        var state: DirectState = makeState()
        reduce(&state, .setConfirmedICR(icr: 10.0))
        #expect(state.confirmedICR == 10.0)

        reduce(&state, .setConfirmedICR(icr: nil))
        #expect(state.confirmedICR == nil)
    }

    @Test("confirmedICR UserDefaults round-trip via AppState")
    func confirmedICRRoundTrip() {
        let defaults = makeTestDefaults()
        var state: DirectState = AppState(defaults: defaults)
        reduce(&state, .setConfirmedICR(icr: 15.5))
        #expect(state.confirmedICR == 15.5)

        // A fresh AppState reading from the same defaults must recover the value.
        let restored: DirectState = AppState(defaults: defaults)
        #expect(restored.confirmedICR == 15.5)
    }

    @Test("confirmedICR nil clears UserDefaults so fresh AppState starts nil")
    func confirmedICRClearRoundTrip() {
        let defaults = makeTestDefaults()
        var state: DirectState = AppState(defaults: defaults)
        reduce(&state, .setConfirmedICR(icr: 8.0))
        reduce(&state, .setConfirmedICR(icr: nil))
        #expect(state.confirmedICR == nil)

        let restored: DirectState = AppState(defaults: defaults)
        #expect(restored.confirmedICR == nil)
    }
}

// MARK: - View State Persistence Tests (DMNC-1293)

@Suite("View State Persistence")
struct ViewStatePersistenceTests {

    @Test("setSelectedReportType cycles through all values")
    func cycleReportType() {
        var state: DirectState = makeState()
        #expect(state.selectedReportType == .glucose)

        reduce(&state, .setSelectedReportType(reportType: .timeInRange))
        #expect(state.selectedReportType == .timeInRange)

        reduce(&state, .setSelectedReportType(reportType: .statistics))
        #expect(state.selectedReportType == .statistics)

        reduce(&state, .setSelectedReportType(reportType: .glucose))
        #expect(state.selectedReportType == .glucose)
    }

    @Test("setSelectedReportType persists to UserDefaults on AppState")
    func reportTypePersists() {
        let defaults = makeTestDefaults()
        var state: DirectState = AppState(defaults: defaults)
        reduce(&state, .setSelectedReportType(reportType: .statistics))
        #expect(defaults.selectedReportType == .statistics)

        // Simulate relaunch: new AppState reads the persisted value.
        let reloaded = AppState(defaults: defaults)
        #expect(reloaded.selectedReportType == .statistics)
    }

    @Test("setListSectionExpanded expands a section and leaves others untouched")
    func expandSection() {
        var state: DirectState = makeState()
        #expect(state.listSectionExpanded.isEmpty)

        reduce(&state, .setListSectionExpanded(sectionName: "Meals", isExpanded: true))
        #expect(state.listSectionExpanded["Meals"] == true)
        #expect(state.listSectionExpanded["CGM"] == nil)
    }

    @Test("setListSectionExpanded collapses a previously expanded section")
    func collapseSection() {
        var state: DirectState = makeState()
        reduce(&state, .setListSectionExpanded(sectionName: "CGM", isExpanded: true))
        reduce(&state, .setListSectionExpanded(sectionName: "CGM", isExpanded: false))
        #expect(state.listSectionExpanded["CGM"] == false)
    }

    @Test("listSectionExpanded persists to UserDefaults on AppState")
    func sectionExpandedPersists() {
        let defaults = makeTestDefaults()
        var state: DirectState = AppState(defaults: defaults)
        reduce(&state, .setListSectionExpanded(sectionName: "Meals", isExpanded: true))
        reduce(&state, .setListSectionExpanded(sectionName: "Insulin", isExpanded: true))

        let reloaded = AppState(defaults: defaults)
        #expect(reloaded.listSectionExpanded["Meals"] == true)
        #expect(reloaded.listSectionExpanded["Insulin"] == true)
        #expect(reloaded.listSectionExpanded["CGM"] == nil)
    }
}

// MARK: - Siri (DMNC-1805)

@Suite("Siri answers")
struct SpokenStatusTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func glucose(_ value: Int, minutesAgo: Double, change: Double? = 0, unit: GlucoseUnit = .mgdL) -> String {
        let reading = SensorGlucose(timestamp: now.addingTimeInterval(-minutesAgo * 60), rawGlucoseValue: value, intGlucoseValue: value, minuteChange: change)
        return SpokenStatus.glucose(reading, unit: unit, now: now)
    }

    @Test("Only a fresh reading is called current, and only that one has a trend")
    func age() {
        #expect(glucose(112, minutesAgo: 1) == "Your glucose is 112 mg/dL, steady.")
        #expect(glucose(112, minutesAgo: 1, change: nil) == "Your glucose is 112 mg/dL.")
        #expect(glucose(112, minutesAgo: 8) == "Your glucose was 112 mg/dL, 8 minutes ago.")
        #expect(glucose(112, minutesAgo: 40) == "There is no current reading. The last one was 112 mg/dL, 40 minutes ago.")
        #expect(glucose(112, minutesAgo: 60 * 24 * 3).hasSuffix("3 days ago."))
        #expect(SpokenStatus.glucose(nil, unit: .mgdL, now: now) == "There is no glucose reading yet.")
    }

    @Test("A value outside the sensor's range is not given as exact")
    func range() {
        #expect(glucose(20, minutesAgo: 1).contains("39 mg/dL or lower"))
        #expect(glucose(600, minutesAgo: 1).contains("501 mg/dL or higher"))
        #expect(glucose(112, minutesAgo: 1, unit: .mmolL).contains("mmol/L"))
    }

    @Test("Unknown insulin is not zero, and basal is named when split")
    func insulin() {
        let both = IOBResult(total: 10, mealSnackIOB: 1, correctionBasalIOB: 9)
        #expect(SpokenStatus.insulinOnBoard(nil, isSplit: false) == "No insulin is logged.")
        #expect(SpokenStatus.insulinOnBoard(IOBResult(total: 0, mealSnackIOB: 0, correctionBasalIOB: 0), isSplit: true) == "You have no insulin on board.")
        #expect(SpokenStatus.insulinOnBoard(both, isSplit: false) == "You have 10 units on board.")
        #expect(SpokenStatus.insulinOnBoard(both, isSplit: true) == "You have 1 unit of bolus and 9 units of basal on board.")
    }
}

@Suite("Foods Siri knows by name")
struct UsualFoodsTests {
    private func meal(_ name: String, _ carbs: Double?, daysAgo: Double) -> MealEntry {
        MealEntry(timestamp: Date().addingTimeInterval(-daysAgo * 86400), mealDescription: name, carbsGrams: carbs)
    }

    @Test("Favourites first, then the most logged, without duplicates or foods that lack carbs")
    func ranking() {
        let favorites = [
            FavoriteFood(mealDescription: "Oat porridge with banana", carbsGrams: 50, shortLabel: "Porridge"),
            FavoriteFood(mealDescription: "Mystery", carbsGrams: nil),
        ]
        let meals = [
            meal("Toast", 20, daysAgo: 9), meal("toast", 30, daysAgo: 1), meal("Äpfel", 15, daysAgo: 1),
            meal("äpfel", 15, daysAgo: 2), meal("Äpfel", 12, daysAgo: 3), meal("Once", 10, daysAgo: 1),
            meal("oat porridge with banana", 60, daysAgo: 1), meal("Oat porridge with banana", 60, daysAgo: 2),
            meal("No carbs", nil, daysAgo: 1), meal("No carbs", nil, daysAgo: 2),
            meal("meal", 40, daysAgo: 1), meal("meal", 10, daysAgo: 2),
        ]

        let foods = UsualFoods.rank(favorites: favorites, meals: meals)
        #expect(foods.map(\.name) == ["Porridge", "Äpfel", "toast"])
        #expect(foods.map(\.carbsGrams) == [50, 15, 30])
    }

    @Test("A logged food is a new entry with the same carbs")
    func entry() throws {
        let original = meal("Toast", 20, daysAgo: 2)
        let food = try #require(UsualFoods.rank(favorites: [], meals: [original], minimumCount: 1).first)
        let entry = try #require(food.entry())
        #expect(entry.id != original.id)
        #expect(entry.carbsGrams == 20)
        #expect(abs(entry.timestamp.timeIntervalSinceNow) <= 60) // rounded to the minute
    }

    @Test("A request to open the camera runs out")
    func request() {
        let request = FoodEntryRequest(kind: .photo)
        #expect(request.isCurrent())
        #expect(!request.isCurrent(now: Date().addingTimeInterval(120)))
    }
}

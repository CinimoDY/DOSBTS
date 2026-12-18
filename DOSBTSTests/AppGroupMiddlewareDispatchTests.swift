//
//  AppGroupMiddlewareDispatchTests.swift
//  DOSBTSTests
//
//  Verifies that the AppGroupSharing middleware writes profile data to
//  UserDefaults.shared on the trigger actions: .startup, .addSensorGlucose,
//  and the per-profile setters. This is the load-bearing path for widget +
//  Live Activity sync — a regression that drops a key or omits a setter
//  trigger arm would silently break cross-target rendering.
//

import Foundation
import Combine
import Testing
@testable import DOSBTSApp

private func clearSharedAlarmKeys() {
    for key in AppGroupAlarmProfileKeys.allRequired {
        UserDefaults.shared.removeObject(forKey: key)
    }
}

private func makeMockState() -> AppState {
    var state = AppState(defaults: makeTestDefaults())
    state.dayAlarmHigh = 175
    state.dayAlarmLow = 75
    state.nightAlarmHigh = 220
    state.nightAlarmLow = 65
    state.nightStartHour = 23
    state.nightStartMinute = 30
    state.nightEndHour = 6
    state.nightEndMinute = 45
    return state
}

private func dispatch(_ action: DirectAction, state: AppState) {
    let middleware = appGroupSharingMiddleware()
    _ = middleware(state, action, state)
}

@Suite("AppGroupSharing writes profile data on triggers", .serialized)
struct AppGroupMiddlewareDispatchTests {

    @Test("Writes all 8 profile keys on .startup")
    func startupSeedsKeys() {
        clearSharedAlarmKeys()
        let state = makeMockState()

        dispatch(.startup, state: state)

        #expect(UserDefaults.shared.integer(forKey: AppGroupAlarmProfileKeys.dayAlarmHigh) == 175)
        #expect(UserDefaults.shared.integer(forKey: AppGroupAlarmProfileKeys.dayAlarmLow) == 75)
        #expect(UserDefaults.shared.integer(forKey: AppGroupAlarmProfileKeys.nightAlarmHigh) == 220)
        #expect(UserDefaults.shared.integer(forKey: AppGroupAlarmProfileKeys.nightAlarmLow) == 65)
        #expect(UserDefaults.shared.integer(forKey: AppGroupAlarmProfileKeys.nightStartHour) == 23)
        #expect(UserDefaults.shared.integer(forKey: AppGroupAlarmProfileKeys.nightStartMinute) == 30)
        #expect(UserDefaults.shared.integer(forKey: AppGroupAlarmProfileKeys.nightEndHour) == 6)
        #expect(UserDefaults.shared.integer(forKey: AppGroupAlarmProfileKeys.nightEndMinute) == 45)
    }

    @Test("Writes profile keys on each non-volume per-profile setter")
    func nonVolumeSettersWriteKeys() {
        for action in [
            DirectAction.setDayAlarmHigh(value: 175),
            DirectAction.setDayAlarmLow(value: 75),
            DirectAction.setNightAlarmHigh(value: 220),
            DirectAction.setNightAlarmLow(value: 65),
            DirectAction.setNightScheduleStart(hour: 23, minute: 30),
            DirectAction.setNightScheduleEnd(hour: 6, minute: 45)
        ] {
            clearSharedAlarmKeys()
            dispatch(action, state: makeMockState())

            // The middleware writes ALL profile keys regardless of which setter
            // fired (it mirrors the whole snapshot, not just the changed key).
            for key in AppGroupAlarmProfileKeys.allRequired {
                #expect(
                    UserDefaults.shared.object(forKey: key) != nil,
                    "Key '\(key)' should be present after \(action)"
                )
            }
        }
    }

    @Test("Volume setters do NOT write profile keys (excluded by design)")
    func volumeSettersDoNotWriteKeys() {
        // Volume isn't rendered on widget or Live Activity, so volume slider
        // drags must not flood the App Group / push budget.
        for action in [
            DirectAction.setDayAlarmVolume(value: 0.6),
            DirectAction.setNightAlarmVolume(value: 0.3)
        ] {
            clearSharedAlarmKeys()
            dispatch(action, state: makeMockState())

            for key in AppGroupAlarmProfileKeys.allRequired {
                #expect(
                    UserDefaults.shared.object(forKey: key) == nil,
                    "Key '\(key)' should NOT be written by \(action) — volume setters are excluded"
                )
            }
        }
    }

    // MARK: IOB

    private static let now = Date()
    private static let dose = InsulinDelivery(starts: now.addingTimeInterval(-60 * 60), ends: now.addingTimeInterval(-60 * 60), units: 5, type: .mealBolus)

    @Test("Loaded doses reach the widget with the Overview's IOB, and decay from there")
    func sharesIOB() throws {
        UserDefaults.shared.sharedIOBDoses = nil
        var state = makeMockState()
        state.bolusInsulinPreset = .ultraRapid
        state.basalDIAMinutes = 1440
        let basal = InsulinDelivery(starts: Self.dose.starts, ends: Self.dose.ends, units: 10, type: .basal)

        dispatch(.setIOBDeliveries(deliveries: [Self.dose, basal]), state: state)

        let shared = try #require(UserDefaults.shared.sharedIOBDoses)
        let overview = computeIOB(deliveries: [Self.dose, basal], bolusModel: InsulinPreset.ultraRapid.model, basalModel: .basal(diaMinutes: 1440), at: Self.now)
        #expect(shared.iob(at: Self.now) == overview.total)
        #expect(try #require(shared.iob(at: Self.now.addingTimeInterval(30 * 60))) < overview.total)
        #expect(shared.iob(at: Self.now.addingTimeInterval(48 * 60 * 60)) == 0)
    }

    @Test("A changed dose or insulin setting makes the shared IOB unknown until the reload")
    func doseChangeClearsIOB() {
        for action in [
            DirectAction.addInsulinDelivery(insulinDeliveryValues: [Self.dose]),
            .updateInsulinDelivery(insulinDelivery: Self.dose),
            .deleteInsulinDelivery(insulinDelivery: Self.dose),
            .restoreInsulinDelivery(insulinDelivery: Self.dose),
            .setBolusInsulinPreset(preset: .ultraRapid),
            .setBasalDIAMinutes(minutes: 720)
        ] {
            dispatch(.setIOBDeliveries(deliveries: []), state: makeMockState())
            #expect(UserDefaults.shared.sharedIOBDoses != nil)

            dispatch(action, state: makeMockState())
            #expect(UserDefaults.shared.sharedIOBDoses == nil, "\(action) must not leave an IOB without it")
        }
    }

    @Test("Losing the sensor or launching keeps the doses")
    func sensorLossKeepsIOB() {
        dispatch(.setIOBDeliveries(deliveries: [Self.dose]), state: makeMockState())
        dispatch(.disconnectConnection, state: makeMockState())
        dispatch(.startup, state: makeMockState())
        #expect(UserDefaults.shared.sharedIOBDoses?.deliveries == [Self.dose])
    }

    @Test("IOB is hidden for someone who never logged insulin, and 0 once the doses have run out")
    func zeroOrHidden() {
        var state = makeMockState()
        state.latestInsulinDelivery = nil
        UserDefaults.shared.sharedIOBDoses = nil
        UserDefaults.shared.unloadedDoses = []
        dispatch(.setIOBDeliveries(deliveries: []), state: state)
        #expect(UserDefaults.shared.sharedIOBDoses != nil)
        #expect(UserDefaults.shared.sharedIOBDoses?.iob(at: Self.now) == nil)

        // Logged by Siri only, so the state has no latest dose.
        dispatch(.setIOBDeliveries(deliveries: [Self.dose]), state: state)
        dispatch(.setIOBDeliveries(deliveries: []), state: state)
        #expect(UserDefaults.shared.sharedIOBDoses?.iob(at: Self.now) == 0)

        UserDefaults.shared.sharedIOBDoses = nil
        state.latestInsulinDelivery = Self.dose
        dispatch(.setIOBDeliveries(deliveries: []), state: state)
        #expect(UserDefaults.shared.sharedIOBDoses?.iob(at: Self.now) == 0)
        state.latestInsulinDelivery = nil
    }

    @Test("a Siri dose counts at once, survives a load that missed it, and never counts twice")
    @MainActor func siriDose() {
        let state = makeMockState()
        let siri = InsulinDelivery(starts: Self.now, ends: Self.now, units: 2, type: .snackBolus)
        func shared() -> [InsulinDelivery]? { UserDefaults.shared.sharedIOBDoses?.deliveries }
        UserDefaults.shared.unloadedDoses = []

        dispatch(.setIOBDeliveries(deliveries: [Self.dose]), state: state)
        UserDefaults.shared.shareDoseStoredOutsideStore(siri)
        #expect(shared() == [Self.dose, siri])

        // Read from the database before Siri stored the dose, delivered after.
        dispatch(.setIOBDeliveries(deliveries: [Self.dose]), state: state)
        #expect(shared() == [Self.dose, siri])

        // Loaded by now, also when the load arrives before Siri shares the dose.
        dispatch(.setIOBDeliveries(deliveries: [Self.dose, siri]), state: state)
        UserDefaults.shared.shareDoseStoredOutsideStore(siri)
        #expect(shared() == [Self.dose, siri])

        dispatch(.deleteInsulinDelivery(insulinDelivery: siri), state: state)
        #expect(shared() == nil)
        dispatch(.setIOBDeliveries(deliveries: [Self.dose]), state: state)
        #expect(shared() == [Self.dose])
    }

    @Test("a changed dose or insulin setting updates the Live Activity at once, before any reload")
    func liveActivityFollowsDoses() {
        final class Activity: ActivityGlucoseService {
            var updates = 0
            override var isActivated: Bool { true }
            override var startRequired: Bool { false }
            override func update(alarmLow: Int, alarmHigh: Int, sensorState: SensorState?, connectionState: SensorConnectionState, glucose: SensorGlucose?, glucoseUnit: GlucoseUnit, profile: AlarmProfilePayload) {
                updates += 1
            }
        }
        let activity = Activity()
        let middleware = widgetCenterMiddleware(service: LazyService(initialization: { activity }))
        var state = makeMockState()
        state.glucoseLiveActivity = true

        for action in [
            DirectAction.addInsulinDelivery(insulinDeliveryValues: [Self.dose]),
            .updateInsulinDelivery(insulinDelivery: Self.dose),
            .deleteInsulinDelivery(insulinDelivery: Self.dose),
            .restoreInsulinDelivery(insulinDelivery: Self.dose),
            .setBolusInsulinPreset(preset: .ultraRapid),
            .setBasalDIAMinutes(minutes: 720),
            .setIOBDeliveries(deliveries: [])
        ] {
            activity.updates = 0
            _ = middleware(state, action, state)
            #expect(activity.updates == 1, "\(action)")
        }
    }
}

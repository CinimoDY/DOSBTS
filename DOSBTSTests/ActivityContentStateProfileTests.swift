//
//  ActivityContentStateProfileTests.swift
//  DOSBTSTests
//
//  Coverage of the Live Activity ContentState's effective-threshold
//  resolution lives alongside the AppGroupSharingProfileTests file
//  (since the helper in question is widget-target-private). This file
//  retains a small surface for any app-target-visible behavior that
//  ContentState owns.
//

import Foundation
import Testing
@testable import DOSBTSApp

@Suite("ContentState type contract")
struct ContentStateTypeContractTests {

    @Test("ContentState exposes optional profile fields")
    func optionalFieldsExist() {
        let state = SensorGlucoseActivityAttributes.ContentState(
            alarmLow: 80,
            alarmHigh: 180
        )
        // All eight new fields are optional and default to nil — tested via construction
        // through the implicit memberwise init that fills them with nil.
        #expect(state.dayAlarmHigh == nil)
        #expect(state.dayAlarmLow == nil)
        #expect(state.nightAlarmHigh == nil)
        #expect(state.nightAlarmLow == nil)
        #expect(state.nightStartHour == nil)
        #expect(state.nightStartMinute == nil)
        #expect(state.nightEndHour == nil)
        #expect(state.nightEndMinute == nil)
    }
}

@Suite("Live Activity staleness")
struct LiveActivityStalenessTests {
    private let reading = Date(timeIntervalSince1970: 1_700_000_000)

    @Test("content goes stale 5 minutes after the reading, not after the update")
    func staleDateFollowsReading() {
        let glucose = SensorGlucose(timestamp: reading, rawGlucoseValue: 100, intGlucoseValue: 100)
        let state = SensorGlucoseActivityAttributes.ContentState(alarmLow: 80, alarmHigh: 180, glucose: glucose)
        #expect(state.activityContent.staleDate == glucose.timestamp.addingTimeInterval(5 * 60))
        #expect(SensorGlucoseActivityAttributes.ContentState(alarmLow: 80, alarmHigh: 180).activityContent.staleDate == nil)
    }

    @Test("the system's stale flag never reads as fresh, and age still escalates")
    func tiers() {
        func tier(_ minutes: Double, _ isStale: Bool) -> GlucoseStaleness {
            .ofLiveActivity(readingTimestamp: reading, isStale: isStale, now: reading.addingTimeInterval(minutes * 60))
        }
        #expect(tier(1, false) == .fresh)
        #expect(tier(4.99, true) == .stale(minutes: 5))
        #expect(tier(6, false) == .stale(minutes: 6))
        #expect(tier(20, true) == .veryStale(minutes: 20))
    }

    @Test("a new IOB changes nothing else, so an old reading stays stale")
    func newIOBKeepsReading() {
        let glucose = SensorGlucose(timestamp: reading, rawGlucoseValue: 100, intGlucoseValue: 100)
        let state = SensorGlucoseActivityAttributes.ContentState(alarmLow: 80, alarmHigh: 180, glucose: glucose, iob: 1)
        var expected = state
        expected.iob = 3
        #expect(state.withIOB(3) == expected)
        #expect(state.withIOB(nil).iob == nil)
        #expect(state.withIOB(3).activityContent.staleDate == state.activityContent.staleDate)
    }
}

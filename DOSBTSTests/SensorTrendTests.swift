//
//  SensorTrendTests.swift
//  DOSBTSTests
//

import Foundation
import Testing
@testable import DOSBTSApp

// MARK: - Slope Classification

@Suite("SensorTrend slope classification")
struct SensorTrendSlopeTests {

    @Test("slope > 3.5 is rapidlyRising")
    func rapidlyRising() {
        #expect(SensorTrend(slope: 4.0) == .rapidlyRising)
    }

    @Test("slope > 2.0 and <= 3.5 is fastRising")
    func fastRising() {
        #expect(SensorTrend(slope: 2.5) == .fastRising)
    }

    @Test("slope > 1.0 and <= 2.0 is rising")
    func rising() {
        #expect(SensorTrend(slope: 1.5) == .rising)
    }

    @Test("slope < -3.5 is rapidlyFalling")
    func rapidlyFalling() {
        #expect(SensorTrend(slope: -4.0) == .rapidlyFalling)
    }

    @Test("slope < -2.0 and >= -3.5 is fastFalling")
    func fastFalling() {
        #expect(SensorTrend(slope: -2.5) == .fastFalling)
    }

    @Test("slope < -1.0 and >= -2.0 is falling")
    func falling() {
        #expect(SensorTrend(slope: -1.5) == .falling)
    }

    @Test("slope between -1.0 and 1.0 is constant")
    func constant() {
        #expect(SensorTrend(slope: 0.0) == .constant)
        #expect(SensorTrend(slope: 0.5) == .constant)
        #expect(SensorTrend(slope: -0.5) == .constant)
    }

    @Test("exact boundary 3.5 is fastRising not rapidlyRising")
    func boundaryRapidRising() {
        // > 3.5 is rapidlyRising, so exactly 3.5 falls to fastRising
        #expect(SensorTrend(slope: 3.5) == .fastRising)
    }

    @Test("exact boundary -3.5 is fastFalling not rapidlyFalling")
    func boundaryRapidFalling() {
        #expect(SensorTrend(slope: -3.5) == .fastFalling)
    }

    @Test("exact boundary 1.0 is constant")
    func boundaryRising() {
        // > 1.0 is rising, so exactly 1.0 falls to constant
        #expect(SensorTrend(slope: 1.0) == .constant)
    }

    @Test("exact boundary -1.0 is constant")
    func boundaryFalling() {
        #expect(SensorTrend(slope: -1.0) == .constant)
    }

    @Test("default init is unknown")
    func defaultInit() {
        #expect(SensorTrend() == .unknown)
    }
}

// MARK: - Nightscout Conversions

@Suite("SensorTrend Nightscout conversion")
struct SensorTrendNightscoutTests {

    @Test("toNightscoutTrend maps all cases correctly")
    func nightscoutTrend() {
        #expect(SensorTrend.rapidlyRising.toNightscoutTrend() == 1)
        #expect(SensorTrend.fastRising.toNightscoutTrend() == 2)
        #expect(SensorTrend.rising.toNightscoutTrend() == 3)
        #expect(SensorTrend.constant.toNightscoutTrend() == 4)
        #expect(SensorTrend.falling.toNightscoutTrend() == 5)
        #expect(SensorTrend.fastFalling.toNightscoutTrend() == 6)
        #expect(SensorTrend.rapidlyFalling.toNightscoutTrend() == 7)
        #expect(SensorTrend.unknown.toNightscoutTrend() == 0)
    }

    @Test("toNightscoutDirection maps all cases correctly")
    func nightscoutDirection() {
        #expect(SensorTrend.rapidlyRising.toNightscoutDirection() == "DoubleUp")
        #expect(SensorTrend.fastRising.toNightscoutDirection() == "SingleUp")
        #expect(SensorTrend.rising.toNightscoutDirection() == "FortyFiveUp")
        #expect(SensorTrend.constant.toNightscoutDirection() == "Flat")
        #expect(SensorTrend.falling.toNightscoutDirection() == "FortyFiveDown")
        #expect(SensorTrend.fastFalling.toNightscoutDirection() == "SingleDown")
        #expect(SensorTrend.rapidlyFalling.toNightscoutDirection() == "DoubleDown")
        #expect(SensorTrend.unknown.toNightscoutDirection() == "NONE")
    }
}

// MARK: - ShownTrendTests

@Suite("Arrow and curve")
struct ShownTrendTests {
    private let now = Date().toRounded(on: 1, .minute)

    private func reading(_ value: Int, minutesAgo: Double, change: Double?) -> SensorGlucose {
        SensorGlucose(timestamp: now.addingTimeInterval(-minutesAgo * 60), rawGlucoseValue: value, intGlucoseValue: value, minuteChange: change)
    }

    private func point(_ minutes: Double, _ level: String) -> GlucoseDatapoint {
        GlucoseDatapoint(id: "\(minutes)", time: now.addingTimeInterval(minutes * 60), value: 100, info: "", level: level)
    }

    @Test("One step up while glucose falls doesn't turn the arrow, and the alarms keep the measured steps")
    func arrowFollowsTheDirection() {
        var state: any DirectState = AppState(defaults: makeTestDefaults())
        for step in [reading(258, minutesAgo: 2, change: -5), reading(251, minutesAgo: 1, change: -4.5), reading(252, minutesAgo: 0, change: 1.5)] {
            directReducer(state: &state, action: .addSensorGlucose(glucoseValues: [step]))
        }

        #expect(state.latestSensorGlucose?.glucoseValue == 252)
        #expect(state.latestSensorGlucose?.trend == .fastFalling)
        #expect(state.recentSensorGlucose.last?.minuteChange == 1.5)
    }

    @Test("The first reading keeps its own change")
    func firstReading() {
        var state: any DirectState = AppState(defaults: makeTestDefaults())
        directReducer(state: &state, action: .addSensorGlucose(glucoseValues: [reading(120, minutesAgo: 0, change: nil)]))
        #expect(state.latestSensorGlucose?.trend == .unknown)
    }

    @Test("With 15 minutes between readings the last step counts, so a turn shows at once")
    func longStepsAreNotSmoothed() {
        var state: any DirectState = AppState(defaults: makeTestDefaults())
        for step in [reading(160, minutesAgo: 30, change: 0), reading(175, minutesAgo: 15, change: 1), reading(130, minutesAgo: 0, change: -3)] {
            directReducer(state: &state, action: .addSensorGlucose(glucoseValues: [step]))
        }
        #expect(state.latestSensorGlucose?.trend == .fastFalling)
    }

    @Test("Readings loaded after a relaunch correct the arrow")
    func loadCorrectsArrow() {
        var state: any DirectState = AppState(defaults: makeTestDefaults())
        let newest = reading(252, minutesAgo: 0, change: 1.5)
        directReducer(state: &state, action: .addSensorGlucose(glucoseValues: [newest]))
        #expect(state.latestSensorGlucose?.trend == .rising)
        directReducer(state: &state, action: .setSensorGlucoseValues(glucoseValues: [reading(258, minutesAgo: 2, change: -5), reading(251, minutesAgo: 1, change: -4.5), newest]))
        #expect(state.latestSensorGlucose?.trend == .fastFalling)
    }

    @Test("The first reading after a long break has no direction")
    func noDirectionAcrossBreak() {
        let old = reading(240, minutesAgo: 600, change: 0)
        #expect(reading(100, minutesAgo: 0, change: nil).populateChange(previousGlucose: old).trend == .unknown)
        #expect(reading(100, minutesAgo: 585, change: nil).populateChange(previousGlucose: old).trend != .unknown)
    }

    @Test("The widget's line starts after the last break, and runs are numbered")
    func linesWithoutBreaks() {
        let readings = [600.0, 599, 10, 5, 0].map { reading(100, minutesAgo: $0, change: nil) }
        #expect(RecentGlucose.sinceLastGap(readings).map(\.id) == readings.suffix(3).map(\.id))
        #expect(RecentGlucose.sinceLastGap(Array(readings.suffix(3))).count == 3)
        #expect([0.0, 5, 40, 45].numberedRuns(maxGap: 25) { $0 }.map(\.run) == [0, 0, 1, 1])
    }

    @Test("The curve stops where readings are missing and goes on after them")
    func curveBreaks() {
        let segments = segmentGlucoseSeries([point(0, "inRange"), point(1, "inRange"), point(600, "high"), point(601, "high")])
        #expect(segments.map { $0.points.count } == [2, 2])
        #expect(segments.map(\.level) == ["inRange", "high"])
        #expect(Set(segments.map(\.id)).count == 2)
    }

    @Test("One missed reading of a 15-minute transmitter doesn't break it, and a new level still connects")
    func shortBreak() {
        #expect(segmentGlucoseSeries([point(0, "inRange"), point(30, "inRange")]).count == 1)
        let segments = segmentGlucoseSeries([point(0, "inRange"), point(5, "high"), point(100, "high")])
        #expect(segments.map { $0.points.count } == [2, 2, 1])
    }
}

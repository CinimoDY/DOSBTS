//
//  DisplayedGlucoseTests.swift
//  DOSBTSTests
//

import Foundation
import HealthKit
import Testing
@testable import DOSBTSApp

@Suite("Finger-prick in the glucose display")
struct DisplayedGlucoseTests {
    private let now = Date(timeIntervalSince1970: 1_750_000_020)

    private func sensor(minutesAgo: Double) -> SensorGlucose {
        SensorGlucose(timestamp: now.addingTimeInterval(-minutesAgo * 60), rawGlucoseValue: 150, intGlucoseValue: 150, minuteChange: 1)
    }

    private func manual(minutesAgo: Double, value: Int = 104) -> BloodGlucose {
        BloodGlucose(timestamp: now.addingTimeInterval(-minutesAgo * 60), glucoseValue: value)
    }

    private func displayed(_ sensor: SensorGlucose?, _ manual: BloodGlucose?) -> DisplayedGlucose? {
        DisplayedGlucose.of(sensor: sensor, manual: manual, now: now)
    }

    @Test("Without a sensor the finger-prick shows, however old")
    func noSensor() {
        let old = manual(minutesAgo: 3 * 24 * 60)
        #expect(displayed(nil, old) == .manual(old))
        #expect(displayed(nil, nil) == nil)
    }

    @Test("A sensor that is still sending is never covered")
    func sendingSensorWins() {
        let reading = sensor(minutesAgo: 3)
        #expect(displayed(reading, manual(minutesAgo: 0)) == .sensor(reading))
    }

    @Test("Once the sensor is silent, the value measured last shows")
    func newestWins() {
        let silent = sensor(minutesAgo: 120)
        let after = manual(minutesAgo: 10)
        #expect(displayed(silent, after) == .manual(after))
        #expect(displayed(silent, manual(minutesAgo: 180)) == .sensor(silent))
    }

    @Test("An entry made this minute shows at once, one dated in the future does not")
    func futureEntries() {
        #expect(displayed(nil, manual(minutesAgo: -0.6))?.isManual == true)
        #expect(displayed(nil, manual(minutesAgo: -30)) == nil)
    }

    @Test("A finger-prick has a value but no trend, and ages like a reading")
    func strip() {
        let model = GlucoseStatusBarModel.make(
            hasSensor: false, latestGlucose: .manual(manual(minutesAgo: 120)), glucoseUnit: .mgdL,
            treatmentCycleActive: false, now: now
        )
        #expect(model.mode == .reading(valueText: "104", isManual: true, trendText: nil, staleness: .veryStale(minutes: 120), showsCountdown: false))
    }

    @Test("The setting that hides finger-pricks hides them here too")
    func hiddenBySetting() {
        var state: DirectState = AppState(defaults: makeTestDefaults())
        state.latestSensorGlucose = nil
        state.latestBloodGlucose = manual(minutesAgo: 1)
        #expect(state.displayedGlucose(now: now)?.isManual == true)

        state.showBloodGlucoseInput = false
        #expect(state.displayedGlucose(now: now) == nil)
    }

    @Test("Latest means measured last, and a deleted value is gone at once")
    func latestInState() {
        var state: DirectState = AppState(defaults: makeTestDefaults())
        state.latestBloodGlucose = nil
        let recent = manual(minutesAgo: 5)
        let backdated = manual(minutesAgo: 90, value: 60)

        directReducer(state: &state, action: .addBloodGlucose(glucoseValues: [recent]))
        directReducer(state: &state, action: .addBloodGlucose(glucoseValues: [backdated]))
        #expect(state.latestBloodGlucose == recent)

        directReducer(state: &state, action: .deleteBloodGlucose(glucose: backdated))
        #expect(state.latestBloodGlucose == recent)

        directReducer(state: &state, action: .deleteBloodGlucose(glucose: recent))
        #expect(state.latestBloodGlucose == nil)
    }

    @Test("The Health question covers every nutrient a meal writes")
    func healthTypes() {
        let meal = MealEntry(
            timestamp: now, mealDescription: "Pizza", carbsGrams: 1, proteinGrams: 1, fatGrams: 1,
            calories: 1, fiberGrams: 1, sugarGrams: 1
        )
        let written = Set(meal.toHealthNutritionSamples().map(\.sampleType))
        #expect(written.count == 6)
        #expect(written.isSubset(of: HealthExportTypes.all))
    }
}

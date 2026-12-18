//
//  HypoFilteredEntryTests.swift
//  DOSBTSTests
//
//  Pins the no-dead-end guarantee for the hypo-filtered food entry sheet
//  (DMNC-1028): during a treatment cycle the MEAL button routes to the
//  filtered sheet, and a user with zero hypo favourites + zero recents must
//  still have a way to log carbs (the "LOG OTHER FOOD" escape row).
//

import Foundation
import GRDB
@testable import DOSBTSApp
import Testing

@Suite("HypoFilteredEntryModel")
struct HypoFilteredEntryModelTests {

    @Test("filtered + zero hypo favourites: empty message AND escape row (no dead-end)")
    func filteredEmpty() {
        let model = HypoFilteredEntryModel.make(
            hypoFavoriteCount: 0,
            filterToHypoTreatments: true
        )
        #expect(model.showsEmptyHypoMessage == true)
        #expect(model.showsEscapeRow == true)
    }

    @Test("filtered + some hypo favourites: no empty message, escape row still present")
    func filteredWithFavorites() {
        let model = HypoFilteredEntryModel.make(
            hypoFavoriteCount: 2,
            filterToHypoTreatments: true
        )
        #expect(model.showsEmptyHypoMessage == false)
        #expect(model.showsEscapeRow == true)
    }

    @Test("unfiltered: no empty message, no escape row (manual entry lives in actions section)")
    func unfiltered() {
        let model = HypoFilteredEntryModel.make(
            hypoFavoriteCount: 0,
            filterToHypoTreatments: false
        )
        #expect(model.showsEmptyHypoMessage == false)
        #expect(model.showsEscapeRow == false)
    }

    @Test("filtered + other favourites exist: OTHER FAVOURITES shown (DMNC-1564)")
    func filteredWithOtherFavorites() {
        let model = HypoFilteredEntryModel.make(
            hypoFavoriteCount: 1,
            otherFavoriteCount: 3,
            filterToHypoTreatments: true
        )
        #expect(model.showsOtherFavourites == true)
        #expect(model.showsEmptyHypoMessage == false)
    }

    @Test("filtered + no hypo favourites but other favourites: empty message AND other section")
    func filteredNoHypoButOthers() {
        let model = HypoFilteredEntryModel.make(
            hypoFavoriteCount: 0,
            otherFavoriteCount: 2,
            filterToHypoTreatments: true
        )
        #expect(model.showsEmptyHypoMessage == true)
        #expect(model.showsOtherFavourites == true)
        #expect(model.showsEscapeRow == true)
    }

    @Test("filtered + no other favourites: no OTHER FAVOURITES section")
    func filteredNoOthers() {
        let model = HypoFilteredEntryModel.make(
            hypoFavoriteCount: 2,
            otherFavoriteCount: 0,
            filterToHypoTreatments: true
        )
        #expect(model.showsOtherFavourites == false)
    }

    @Test("unfiltered: never shows OTHER FAVOURITES")
    func unfilteredNoOthers() {
        let model = HypoFilteredEntryModel.make(
            hypoFavoriteCount: 0,
            otherFavoriteCount: 5,
            filterToHypoTreatments: false
        )
        #expect(model.showsOtherFavourites == false)
    }
}

// MARK: - Hypo Recap

@Suite("Hypo Recap")
struct HypoRecapTests {
    private let start = Date(timeIntervalSince1970: 1_700_000_040) // a whole minute
    private var longAfter: Date { start.addingTimeInterval(24 * 60 * 60) }

    private func at(_ minutes: Double) -> Date {
        start.addingTimeInterval(minutes * 60)
    }

    private func treatment(_ minutes: Double, _ food: String = "Juice", _ grams: Double? = 15) -> HypoTreatment {
        HypoTreatment(eatenAt: at(minutes), food: food, grams: grams)
    }

    /// A reading every 5 minutes over the range.
    private func readings(_ range: ClosedRange<Int>, _ value: (Int) -> Int) -> [SensorGlucose] {
        stride(from: range.lowerBound, through: range.upperBound, by: 5).map {
            SensorGlucose(timestamp: at(Double($0)), rawGlucoseValue: value($0), intGlucoseValue: value($0))
        }
    }

    private func lows(_ treatments: [HypoTreatment], _ readings: [SensorGlucose], now: Date? = nil) -> [HypoLow] {
        HypoRecap.lows(from: treatments, now: now ?? longAfter, lowLimit: { _ in 70 }) { window in
            readings.filter { window.contains($0.timestamp) }
        }
    }

    private func low(_ food: String, _ minutes: Double?, grams: Double? = 15) -> HypoLow {
        HypoLow(
            start: start,
            outcome: minutes.map { .recovered(minutes: $0) } ?? .noData,
            treatments: [treatment(0, food, grams)]
        )
    }

    @Test("recovery is the first reading at the limit that then holds for 15 minutes")
    func recoveryHolds() {
        // 70 at 10 min bounces back down; 20 min is the real recovery.
        let result = lows([treatment(0)], readings(-15 ... 60) { $0 == 10 || $0 >= 20 ? 70 : 60 })
        #expect(result.map(\.outcome) == [.recovered(minutes: 20)])
    }

    @Test("a sensor gap before recovery is confirmed means unknown")
    func gapIsUnknown() {
        let before = readings(-15 ... 5) { _ in 60 }
        #expect(lows([treatment(0)], before + readings(30 ... 90) { _ in 100 }).map(\.outcome) == [.noData])
        // Back at 10, but the sensor drops out before 15 minutes have passed.
        #expect(lows([treatment(0)], before + readings(10 ... 15) { _ in 80 }).map(\.outcome) == [.noData])
        #expect(lows([treatment(0)], []).map(\.outcome) == [.noData])
    }

    @Test("after a sensor gap, a later low with clean data stays its own low")
    func gapDoesNotSwallowLaterLow() {
        // Gap from 5 to 30, fine until 70, low again until 90.
        let values = readings(-15 ... 5) { _ in 60 } + readings(30 ... 150) { $0 >= 70 && $0 < 90 ? 60 : 100 }
        let result = lows([treatment(0), treatment(75, "Dextro")], values)
        #expect(result.map(\.outcome) == [.noData, .recovered(minutes: 15)])

        // Never seen back at the limit in between: still one low.
        let stillLow = readings(-15 ... 5) { _ in 60 } + readings(30 ... 150) { $0 < 90 ? 60 : 100 }
        #expect(lows([treatment(0), treatment(75)], stillLow).count == 1)
    }

    @Test("a low that is still running is neither recovered nor unknown")
    func ongoing() {
        let result = lows([treatment(0)], readings(-15 ... 10) { _ in 60 }, now: at(12))
        #expect(result.map(\.outcome) == [.ongoing])
        let recap = HypoRecap(lows: result, since: at(-60))
        #expect(recap.lowCount == 0)
        #expect(recap.ongoingCount == 1)
    }

    @Test("treated early and never below the limit is not a low, also when a low follows an hour later")
    func neverLow() {
        let result = lows([treatment(0)], readings(-15 ... 90) { $0 >= 60 ? 60 : 78 })
        #expect(result.map(\.outcome) == [.neverLow])
        let recap = HypoRecap(lows: result, since: at(-60))
        #expect(recap.lowCount == 0)
        #expect(recap.neverLowCount == 1)
        #expect(recap.foods.isEmpty)
    }

    @Test("still low after two hours counts as the two-hour maximum, not as missing")
    func cappedRecovery() {
        let result = lows([treatment(0)], readings(-15 ... 150) { _ in 60 })
        #expect(result.map(\.outcome) == [.recovered(minutes: 120)])
    }

    @Test("a second treatment while low belongs to the same low; foods eaten together are one treatment")
    func secondTreatment() {
        let values = readings(-15 ... 300) { $0 >= 30 && $0 < 200 || $0 >= 220 ? 90 : 60 }
        let result = lows([treatment(200), treatment(16, "Dextro"), treatment(3, "Biscuit"), treatment(0)], values)
        #expect(result.count == 2)
        #expect(result.first?.treatments.count == 3)
        #expect(result.first?.wasTreatedAgain == true)
        #expect(result.first?.firstTreatment.map(\.food) == ["Juice", "Biscuit"])
        #expect(result.last?.wasTreatedAgain == false)
        #expect(result.last?.outcome == .recovered(minutes: 20))

        // Together at the start, or a snack right after recovery: not treated again.
        let snack = lows([treatment(0), treatment(5), treatment(35)], values)
        #expect(snack.count == 1)
        #expect(snack.first?.wasTreatedAgain == false)
    }

    @Test("medians need three lows; unknown recoveries are counted, not guessed")
    func sampleSizeGate() {
        let two = HypoRecap(lows: [low("Juice", 10), low("Juice", 20), low("Juice", nil)], since: at(-1))
        #expect(two.lowCount == 3)
        #expect(two.noDataCount == 1)
        #expect(two.recoveryCount == 2)
        #expect(two.medianRecoveryMinutes == nil)
        #expect(two.foods.first?.medianRecoveryMinutes == nil)
        #expect(two.foods.first?.timesUsed == 3)
        #expect(two.foods.first?.typicalGrams == 15)

        let three = HypoRecap(lows: [low("Juice", 10), low("Juice", 12), low("Juice", 50)], since: at(-1))
        #expect(three.medianRecoveryMinutes == 12)
        #expect(three.foods.first?.medianRecoveryMinutes == 12)
    }

    @Test("foods group by name regardless of case, most used first, and recovery counts for the food eaten first")
    func foodTable() throws {
        let again = HypoLow(
            start: start,
            outcome: .recovered(minutes: 40),
            treatments: [treatment(0, "Juice"), treatment(16, "Dextro", 6)]
        )
        let recap = HypoRecap(lows: [low("Dextro", 10), low("juice ", 12), again, low("Juice", nil)], since: at(-1))
        #expect(recap.foods.map(\.name) == ["JUICE", "DEXTRO"])
        let juice = try #require(recap.foods.first)
        #expect(juice.timesUsed == 3)
        #expect(juice.recoveryCount == 2)
        #expect(recap.foods.last?.timesUsed == 2)
        #expect(recap.foods.last?.recoveryCount == 1)
        #expect(recap.treatedAgainCount == 1)
    }

    @Test("only lows inside the period count")
    func period() {
        let old = HypoLow(start: at(-100), outcome: .recovered(minutes: 10), treatments: [treatment(-100)])
        #expect(HypoRecap(lows: [old, low("Juice", 10)], since: at(-50)).lowCount == 1)
    }

    @Test("loaded lows live in memory only")
    func transientState() {
        let defaults = makeTestDefaults()
        var state: DirectState = AppState(defaults: defaults)
        #expect(state.hypoLows == nil)
        directReducer(state: &state, action: .setHypoLows(lows: [low("Juice", 10)]))
        #expect(state.hypoLows?.count == 1)
        #expect(AppState(defaults: defaults).hypoLows == nil)
    }
}

// MARK: - Treatment event storage

@Suite("Treatment event storage")
struct TreatmentEventStorageTests {
    @Test("a treatment logged from a notification before the app is active is stored")
    func storedWhileInactive() async throws {
        let dbQueue = try #require(DataStore.shared.dbQueue)
        var state = AppState(defaults: makeTestDefaults())
        state.appState = .inactive
        let event = TreatmentEvent(
            mealEntryId: UUID(), alarmFiredAt: Date(), treatmentLoggedAt: Date(),
            treatmentType: "Test", glucoseAtTreatment: 60, countdownMinutes: 15
        )
        let middleware = treatmentEventStoreMiddleware()
        _ = middleware(state, .startup, state)
        _ = middleware(state, .addTreatmentEvent(treatmentEvent: event), state)

        // Deleting reports whether it was there, and leaves nothing behind.
        let wasStored = try await dbQueue.write { try event.delete($0) }
        #expect(wasStored)
    }
}

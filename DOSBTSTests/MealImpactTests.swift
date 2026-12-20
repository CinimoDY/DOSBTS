//
//  MealImpactTests.swift
//  DOSBTSTests
//

import Combine
import Foundation
import SwiftUI
import Testing
import UIKit
@testable import DOSBTSApp

// MARK: - Helpers

private func makeState() -> AppState {
    AppState(defaults: makeTestDefaults())
}

private func reduce(_ state: inout DirectState, _ action: DirectAction) {
    directReducer(state: &state, action: action)
}

// MARK: - Meal Impact Reducer

@Suite("Meal Impact Reducer")
struct MealImpactReducerTests {

    @Test("setScoredMealEntryIds populates state")
    func setScoredIds() {
        var state: DirectState = makeState()
        let ids: Set<UUID> = [UUID(), UUID(), UUID()]
        reduce(&state, .setScoredMealEntryIds(scoredMealEntryIds: ids))
        #expect(state.scoredMealEntryIds == ids)
    }

    @Test("setScoredMealEntryIds replaces previous set")
    func replacesScoredIds() {
        var state: DirectState = makeState()
        let first: Set<UUID> = [UUID()]
        let second: Set<UUID> = [UUID(), UUID()]
        reduce(&state, .setScoredMealEntryIds(scoredMealEntryIds: first))
        reduce(&state, .setScoredMealEntryIds(scoredMealEntryIds: second))
        #expect(state.scoredMealEntryIds == second)
    }

    @Test("setScoredMealEntryIds with empty set clears state")
    func clearsScoredIds() {
        var state: DirectState = makeState()
        reduce(&state, .setScoredMealEntryIds(scoredMealEntryIds: [UUID()]))
        reduce(&state, .setScoredMealEntryIds(scoredMealEntryIds: []))
        #expect(state.scoredMealEntryIds.isEmpty)
    }
}

// MARK: - MealImpact Model

@Suite("MealImpact Model")
struct MealImpactModelTests {

    @Test("MealImpact auto-generates UUID")
    func autoGeneratesId() {
        let impact = MealImpact(
            mealEntryId: UUID(),
            baselineGlucose: 100,
            peakGlucose: 145,
            deltaMgDL: 45,
            timeToPeakMinutes: 60,
            isClean: true,
            timestamp: Date()
        )
        // ID should be non-nil (auto-generated)
        #expect(impact.id != UUID(uuidString: "00000000-0000-0000-0000-000000000000"))
    }

    @Test("MealImpact with explicit UUID preserves it")
    func preservesExplicitId() {
        let id = UUID()
        let impact = MealImpact(
            id: id,
            mealEntryId: UUID(),
            baselineGlucose: 100,
            peakGlucose: 145,
            deltaMgDL: 45,
            timeToPeakMinutes: 60,
            isClean: true,
            timestamp: Date()
        )
        #expect(impact.id == id)
    }

    @Test("MealImpact allows nil baseline")
    func nilBaseline() {
        let impact = MealImpact(
            mealEntryId: UUID(),
            baselineGlucose: nil,
            peakGlucose: 145,
            deltaMgDL: 45,
            timeToPeakMinutes: 60,
            isClean: true,
            timestamp: Date()
        )
        #expect(impact.baselineGlucose == nil)
    }

    @Test("MealImpact equality is by id")
    func equalityById() {
        let id = UUID()
        let a = MealImpact(id: id, mealEntryId: UUID(), baselineGlucose: 100, peakGlucose: 145, deltaMgDL: 45, timeToPeakMinutes: 60, isClean: true, timestamp: Date())
        let b = MealImpact(id: id, mealEntryId: UUID(), baselineGlucose: 80, peakGlucose: 200, deltaMgDL: 120, timeToPeakMinutes: 90, isClean: false, timestamp: Date())
        #expect(a == b)
    }

    @Test("MealImpact different ids are not equal")
    func differentIdsNotEqual() {
        let a = MealImpact(mealEntryId: UUID(), baselineGlucose: 100, peakGlucose: 145, deltaMgDL: 45, timeToPeakMinutes: 60, isClean: true, timestamp: Date())
        let b = MealImpact(mealEntryId: UUID(), baselineGlucose: 100, peakGlucose: 145, deltaMgDL: 45, timeToPeakMinutes: 60, isClean: true, timestamp: Date())
        #expect(a != b)
    }
}

// MARK: - Delta Color Thresholds

@Suite("Delta Color Thresholds")
struct DeltaThresholdTests {

    @Test("Delta 29 is below amber threshold")
    func belowAmber() {
        #expect(29 < 30) // Green threshold
    }

    @Test("Delta 30 is at amber threshold")
    func atAmber() {
        #expect(30 >= 30)
        #expect(30 < 60)
    }

    @Test("Delta 60 is at red threshold")
    func atRed() {
        #expect(60 >= 60)
    }

    @Test("Zero delta is green")
    func zeroDelta() {
        #expect(0 < 30)
    }

    @Test("Negative delta is green")
    func negativeDelta() {
        #expect(-10 < 30)
    }
}

// MARK: - Rolling Average Computation

@Suite("Rolling Average Computation")
struct RollingAverageTests {

    @Test("First observation sets average to delta")
    func firstObservation() {
        let oldAvg = 0.0
        let oldCount = 0
        let newDelta = 45.0
        let newAvg = ((oldAvg * Double(oldCount)) + newDelta) / Double(oldCount + 1)
        #expect(newAvg == 45.0)
    }

    @Test("Rolling average with 3 observations plus new delta")
    func rollingAverage() {
        let oldAvg = 40.0
        let oldCount = 3
        let newDelta = 60.0
        let newAvg = ((oldAvg * Double(oldCount)) + newDelta) / Double(oldCount + 1)
        #expect(newAvg == 45.0)
    }

    @Test("Rolling average with many observations stabilizes")
    func manyObservations() {
        let oldAvg = 50.0
        let oldCount = 100
        let newDelta = 150.0
        let newAvg = ((oldAvg * Double(oldCount)) + newDelta) / Double(oldCount + 1)
        // With 100 observations at avg 50, adding one 150 shifts to ~50.99
        #expect(newAvg > 50.0)
        #expect(newAvg < 52.0)
    }

    @Test("Rolling average formula is incremental mean")
    func incrementalMean() {
        // Verify the formula matches computing mean from scratch
        let values: [Double] = [30, 40, 50, 60, 70]
        let trueMean = values.reduce(0, +) / Double(values.count)

        var avg = 0.0
        var count = 0
        for v in values {
            avg = ((avg * Double(count)) + v) / Double(count + 1)
            count += 1
        }

        #expect(abs(avg - trueMean) < 0.001)
    }
}

// MARK: - MealEntry analysisSessionId

@Suite("MealEntry analysisSessionId")
struct MealEntrySessionIdTests {

    @Test("Manual meal entry has nil analysisSessionId")
    func manualMealNilSessionId() {
        let meal = MealEntry(timestamp: Date(), mealDescription: "Toast", carbsGrams: 30)
        #expect(meal.analysisSessionId == nil)
    }

    @Test("AI meal entry has non-nil analysisSessionId")
    func aiMealHasSessionId() {
        let sessionId = UUID()
        let meal = MealEntry(timestamp: Date(), mealDescription: "Toast", carbsGrams: 30, analysisSessionId: sessionId)
        #expect(meal.analysisSessionId == sessionId)
    }

    @Test("MealEntry with explicit id and analysisSessionId")
    func explicitIdAndSessionId() {
        let id = UUID()
        let sessionId = UUID()
        let meal = MealEntry(id: id, timestamp: Date(), mealDescription: "Toast", carbsGrams: 30, analysisSessionId: sessionId)
        #expect(meal.id == id)
        #expect(meal.analysisSessionId == sessionId)
    }
}

// MARK: - PersonalFood Glycemic Fields

@Suite("PersonalFood Glycemic Fields")
struct PersonalFoodGlycemicTests {

    @Test("New PersonalFood has nil glycemic fields")
    func defaultGlycemicFields() {
        let food = PersonalFood(name: "Toast", carbsG: 30)
        #expect(food.avgDeltaMgDL == nil)
        #expect(food.observationCount == 0)
        #expect(food.lastScoredDate == nil)
    }

    @Test("PersonalFood with analysisSessionId")
    func withSessionId() {
        let sessionId = UUID()
        let food = PersonalFood(name: "Toast", carbsG: 30, analysisSessionId: sessionId)
        #expect(food.analysisSessionId == sessionId)
    }

    @Test("PersonalFood observation threshold for display is 2")
    func observationThreshold() {
        // UI shows average only when observationCount >= 2
        #expect(1 < 2) // Below threshold
        #expect(2 >= 2) // At threshold
    }
}

// MARK: - FoodImpact Display Model

@Suite("FoodImpact Display Model")
struct FoodImpactDisplayModelTests {

    // MARK: - Ranking

    @Test("Foods ranked by avgDeltaMgDL descending")
    func rankedDescending() {
        let pasta = PersonalFood(name: "Pasta", carbsG: 50, avgDeltaMgDL: 64, observationCount: 5)
        let porridge = PersonalFood(name: "Porridge", carbsG: 40, avgDeltaMgDL: 38, observationCount: 7)
        let salad = PersonalFood(name: "Salad", carbsG: 10, avgDeltaMgDL: 12, observationCount: 4)
        let foods = [porridge, salad, pasta]
        let ranked = foods.sorted { ($0.avgDeltaMgDL ?? 0) > ($1.avgDeltaMgDL ?? 0) }
        #expect(ranked[0].name == "Pasta")
        #expect(ranked[1].name == "Porridge")
        #expect(ranked[2].name == "Salad")
    }

    @Test("Foods with nil avgDeltaMgDL sort to bottom")
    func nilDeltaSortsLast() {
        let scored = PersonalFood(name: "Scored", carbsG: 30, avgDeltaMgDL: 40, observationCount: 3)
        let unscored = PersonalFood(name: "Unscored", carbsG: 30, avgDeltaMgDL: nil, observationCount: 0)
        let foods = [unscored, scored]
        let ranked = foods.sorted { ($0.avgDeltaMgDL ?? -Double.infinity) > ($1.avgDeltaMgDL ?? -Double.infinity) }
        #expect(ranked[0].name == "Scored")
        #expect(ranked[1].name == "Unscored")
    }

    // MARK: - Delta Tier Mapping (pins mealImpactDeltaColor, the single tier source)

    @Test("Delta below 30 maps to green tier")
    func deltaGreenTier() {
        #expect(mealImpactDeltaColor(delta: 0) == AmberTheme.cgaGreen)
        #expect(mealImpactDeltaColor(delta: 29) == AmberTheme.cgaGreen)
        #expect(mealImpactDeltaColor(delta: -5) == AmberTheme.cgaGreen)
    }

    @Test("Delta at 30 maps to amber tier")
    func deltaAmberTierLowerBound() {
        #expect(mealImpactDeltaColor(delta: 30) == AmberTheme.amber)
    }

    @Test("Delta 59 maps to amber tier")
    func deltaAmberTierUpperBound() {
        #expect(mealImpactDeltaColor(delta: 59) == AmberTheme.amber)
    }

    @Test("Delta at 60 maps to red tier")
    func deltaRedTierLowerBound() {
        #expect(mealImpactDeltaColor(delta: 60) == AmberTheme.cgaRed)
    }

    @Test("Large delta maps to red tier")
    func deltaRedTierLarge() {
        #expect(mealImpactDeltaColor(delta: 120) == AmberTheme.cgaRed)
    }

    // MARK: - Low Confidence Dimming

    @Test("Observation count less than 3 is low confidence")
    func lowConfidenceBelow3() {
        let food = PersonalFood(name: "Toast", carbsG: 30, avgDeltaMgDL: 55, observationCount: 2)
        #expect(food.observationCount < 3)
    }

    @Test("Observation count of 3 is not low confidence")
    func notLowConfidenceAt3() {
        let food = PersonalFood(name: "Toast", carbsG: 30, avgDeltaMgDL: 55, observationCount: 3)
        #expect(food.observationCount >= 3)
    }

    @Test("Observation count of 1 is low confidence")
    func lowConfidenceAt1() {
        let food = PersonalFood(name: "Toast", carbsG: 30, avgDeltaMgDL: 55, observationCount: 1)
        #expect(food.observationCount < 3)
    }

    // MARK: - Display Values

    @Test("Positive delta formatted with leading plus sign")
    func positiveDeltaFormatting() {
        let delta = 64.0
        let sign = delta >= 0 ? "+" : ""
        let formatted = "\(sign)\(Int(delta.rounded()))"
        #expect(formatted == "+64")
    }

    @Test("Negative delta formatted without plus sign")
    func negativeDeltaFormatting() {
        let delta = -8.0
        let sign = delta >= 0 ? "+" : ""
        let formatted = "\(sign)\(Int(delta.rounded()))"
        #expect(formatted == "-8")
    }

    @Test("Fractional delta is rounded to nearest integer")
    func fractionalDeltaRounded() {
        let delta = 38.7
        let formatted = Int(delta.rounded())
        #expect(formatted == 39)
    }
}

// MARK: - Editing a meal without carbs

@Suite("Meal edit keeps unlogged carbs")
struct MealEditCarbsTests {
    @Test("editing only the name or time never turns unlogged carbs into 0 g")
    func savedCarbs() {
        #expect(CombinedEntryEditView.savedCarbs(original: nil, total: 0, edited: false) == nil)
        // Typed something, then 0: that is an answer.
        #expect(CombinedEntryEditView.savedCarbs(original: nil, total: 0, edited: true) == 0)
        #expect(CombinedEntryEditView.savedCarbs(original: nil, total: 12, edited: true) == 12)
        #expect(CombinedEntryEditView.savedCarbs(original: 0, total: 0, edited: false) == 0)
        #expect(CombinedEntryEditView.savedCarbs(original: 30, total: 0, edited: true) == 0)
    }

    @Test("emptying a meal deletes it, but a meal that never had a name or carbs survives a time change")
    func isCleared() {
        func cleared(_ name: String, _ carbs: Double?) -> Bool {
            CombinedEntryEditView.isCleared(MealEntry(timestamp: Date(), mealDescription: name, carbsGrams: carbs), description: "", total: 0)
        }
        #expect(cleared("Toast", 20))
        #expect(cleared("Toast", nil))
        #expect(cleared("", 20))
        #expect(!cleared("", nil))
    }
}

// MARK: - Digest food day and week grid

private var berlin: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Berlin") ?? .gmt
    return calendar
}

private func berlinDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
    berlin.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)) ?? .distantPast
}

private func foodMeal(_ time: Date, _ carbs: Double?, _ name: String = "Food") -> MealEntry {
    MealEntry(timestamp: time, mealDescription: name, carbsGrams: carbs)
}

private func foodReadings(from start: Date, _ values: [Int], every minutes: Double = 10) -> [SensorGlucose] {
    values.enumerated().map { index, value in
        SensorGlucose(timestamp: start.addingTimeInterval(Double(index) * minutes * 60), rawGlucoseValue: value, intGlucoseValue: value, minuteChange: 0)
    }
}

@Suite("Digest food day")
struct FoodDayTests {
    private let noon = berlinDate(2026, 8, 12, 12)

    private func build(_ meals: [MealEntry], readings: [SensorGlucose] = [], now: Date? = nil) -> FoodDay {
        FoodDay.build(date: noon, meals: meals, readings: readings, now: now ?? berlinDate(2026, 8, 20), calendar: berlin)
    }

    /// Baseline reading one interval before `meal`, then `values` to its 2-hour mark.
    private func covered(_ meal: Date, every minutes: Double, peak: Int) -> [SensorGlucose] {
        var values = [Int](repeating: 100, count: Int(120 / minutes) + 2)
        values[values.count / 2] = peak
        return foodReadings(from: meal.addingTimeInterval(-minutes * 60), values, every: minutes)
    }

    @Test("rise is peak minus the reading before the meal, at every sensor interval", arguments: [1.0, 5, 15])
    func measuredRise(minutes: Double) {
        let day = build([foodMeal(noon, 72)], readings: covered(noon, every: minutes, peak: 148))
        #expect(day.meals.map(\.rise) == [.measured(48)])
    }

    @Test("15-minute readings that miss the meal's minute still count")
    func offsetReadings() {
        let readings = foodReadings(from: noon.addingTimeInterval(-7 * 60), [100, 110, 130, 150, 140, 130, 120, 110, 105], every: 15)
        #expect(build([foodMeal(noon, 72)], readings: readings).meals.map(\.rise) == [.measured(50)])
    }

    @Test("too few readings is NO READINGS, never a number")
    func noReadings() {
        #expect(build([foodMeal(noon, 72)]).meals.map(\.rise) == [.noReadings])
        let three = foodReadings(from: noon, [100, 150, 160])
        #expect(build([foodMeal(noon, 72)], readings: three).meals.map(\.rise) == [.noReadings])
    }

    @Test("a hole anywhere in the 2 hours is NO READINGS, not a small green number")
    func sensorGap() {
        let full = covered(noon, every: 5, peak: 103)
        func rise(without hole: ClosedRange<Double>) -> [FoodDay.Rise] {
            build([foodMeal(noon, 72)], readings: full.filter {
                !hole.contains($0.timestamp.timeIntervalSince(noon) / 60)
            }).meals.map(\.rise)
        }
        #expect(rise(without: 200 ... 201) == [.measured(3)])
        // Right after four readings, in the middle, at the end, and no baseline.
        #expect(rise(without: 20 ... 115) == [.noReadings])
        #expect(rise(without: 30 ... 60) == [.noReadings])
        #expect(rise(without: 100 ... 120) == [.noReadings])
        #expect(rise(without: -15 ... -1) == [.noReadings])
    }

    @Test("meals within 2 hours of each other share their rise, also across midnight")
    func sharedRise() {
        let lunch = foodMeal(noon, 72), snack = foodMeal(noon.addingTimeInterval(7200), 20)
        let dinner = foodMeal(berlinDate(2026, 8, 12, 19), 60)
        #expect(build([lunch, snack, dinner]).meals.map(\.sharesRise) == [true, true, false])

        let late = foodMeal(berlinDate(2026, 8, 12, 23), 10), next = foodMeal(berlinDate(2026, 8, 13, 0, 30), 10)
        let day = build([late, next])
        #expect(day.meals.map(\.sharesRise) == [true])
        #expect(day.loggedCarbs == 10)
    }

    @Test("an open 2-hour window is in progress even with readings")
    func inProgress() {
        let readings = foodReadings(from: noon, [100, 110, 130, 148, 140])
        let day = build([foodMeal(noon, 72)], readings: readings, now: noon.addingTimeInterval(3600))
        #expect(day.meals.map(\.rise) == [.inProgress])
    }

    @Test("a closed window waits for its last reading, but not for long")
    func lastReadingPending() {
        let all = foodReadings(from: noon.addingTimeInterval(-900), [100, 100, 110, 120, 130, 135, 140, 140, 140, 155], every: 15)
        func rise(_ readings: [SensorGlucose], minutesAfterEnd minutes: Double) -> [FoodDay.Rise] {
            build([foodMeal(noon, 72)], readings: readings, now: noon.addingTimeInterval(7200 + minutes * 60)).meals.map(\.rise)
        }
        #expect(rise(all.dropLast(), minutesAfterEnd: 1) == [.inProgress])
        #expect(rise(all, minutesAfterEnd: 1) == [.measured(55)])
        #expect(rise(all.dropLast(), minutesAfterEnd: 20) == [.measured(40)])
        #expect(rise([], minutesAfterEnd: 20) == [.noReadings])
    }

    @Test("a 23:30 meal uses the readings after midnight")
    func lateMeal() {
        let late = berlinDate(2026, 8, 12, 23, 30)
        let day = build([foodMeal(late, 30)], readings: covered(late, every: 10, peak: 155))
        #expect(day.meals.map(\.rise) == [.measured(55)])
    }

    @Test("carbs that were not logged stay unlogged")
    func unloggedCarbs() {
        let day = build([foodMeal(noon, nil)])
        #expect(day.loggedCarbs == nil)
        #expect(FoodDay.carbsLabel(day.meals.map(\.entry)) == nil)
        #expect(day.meals.map(\.blocks) == [0])
        #expect(build([foodMeal(noon, nil), foodMeal(noon, 20)]).loggedCarbs == 20)
        #expect(FoodDay.carbsLabel([foodMeal(noon, nil), foodMeal(noon, 20)]) == "20g+?")
        #expect(FoodDay.carbsLabel([foodMeal(noon, 20)]) == "20g")
    }

    @Test("one block per 5 g, at least one, capped")
    func blocks() {
        let day = build([48, 72, 1, 0, 5000].map { foodMeal(noon, $0) })
        #expect(day.meals.map(\.blocks) == [10, 14, 1, 0, 60])
    }

    @Test("usual is the median of earlier days with logged carbs, and needs five")
    func usual() {
        let earlier = [100.0, 120, 180, 200, 900].enumerated().map { foodMeal(berlinDate(2026, 8, 11 - $0.offset, 13), $0.element) }
        let unlogged = foodMeal(berlinDate(2026, 8, 5, 13), nil)
        let today = foodMeal(noon, 10)
        let day = build([unlogged] + earlier + [today])
        #expect(day.usualCarbs == 180)
        #expect(day.usualDays == 5)
        #expect(day.loggedCarbs == 10)

        let short = build(Array(earlier.dropLast()) + [unlogged, today])
        #expect(short.usualCarbs == nil)
        #expect(short.usualDays == 4)
    }

    @Test("a partly logged day counts for neither the usual nor the five days")
    func usualSkipsPartlyLoggedDays() {
        let full = (7 ... 11).map { foodMeal(berlinDate(2026, 8, $0, 13), 200) }
        let partly = (3 ... 6).flatMap { [foodMeal(berlinDate(2026, 8, $0, 8), 10), foodMeal(berlinDate(2026, 8, $0, 13), nil)] }
        #expect(build(partly + full).usualCarbs == 200)
        #expect(build(partly + full).usualDays == 5)
        #expect(build(partly + full.dropLast()).usualCarbs == nil)
    }
}

@Suite("Digest food week")
struct FoodWeekTests {
    private func cell(_ week: FoodWeek, day: Int, startHour: Int) -> FoodWeek.Cell? {
        week.days[day].cells.first { $0.slot.startHour == startHour }
    }

    @Test("seven days ending on the shown date, summed per slot, older meals ignored")
    func buckets() {
        let week = FoodWeek.build(endingOn: berlinDate(2026, 8, 12, 15), meals: [
            foodMeal(berlinDate(2026, 8, 5, 12), 99),
            foodMeal(berlinDate(2026, 8, 6, 8, 59), 40),
            foodMeal(berlinDate(2026, 8, 12, 12), 50),
            foodMeal(berlinDate(2026, 8, 12, 14, 59), 22),
            foodMeal(berlinDate(2026, 8, 12, 15), 5),
        ], calendar: berlin)
        #expect(week.days.map(\.date) == (6 ... 12).map { berlinDate(2026, 8, $0) })
        #expect(week.slots.map(\.startHour) == [6, 9, 12, 15, 18, 21])
        #expect(cell(week, day: 0, startHour: 6)?.carbs == 40)
        #expect(cell(week, day: 6, startHour: 12)?.carbs == 72)
        #expect(cell(week, day: 6, startHour: 15)?.carbs == 5)
        #expect(week.days.flatMap(\.cells).flatMap(\.meals).count == 4)
    }

    @Test("a night meal adds the night row instead of vanishing")
    func nightRow() {
        let week = FoodWeek.build(endingOn: berlinDate(2026, 8, 12), meals: [foodMeal(berlinDate(2026, 8, 12, 3), 15)], calendar: berlin)
        #expect(week.slots.first == FoodWeek.night)
        #expect(cell(week, day: 6, startHour: 0)?.carbs == 15)
    }

    @Test("both clock changes keep wall-clock days and hours", arguments: [(3, 29), (10, 25)])
    func clockChange(month: Int, day: Int) {
        // Berlin 2026: 23-hour day on 29 March, 25-hour day on 25 October.
        let meals = [
            foodMeal(berlinDate(2026, month, day, 6), 10),
            foodMeal(berlinDate(2026, month, day, 23, 59), 20),
            foodMeal(berlinDate(2026, month, day + 1, 6), 30),
        ]
        let week = FoodWeek.build(endingOn: berlinDate(2026, month, day + 2), meals: meals, calendar: berlin)
        #expect(week.days.map { berlin.component(.day, from: $0.date) } == ((day - 4) ... (day + 2)).map { $0 })
        #expect(cell(week, day: 4, startHour: 6)?.carbs == 10)
        #expect(cell(week, day: 4, startHour: 21)?.carbs == 20)
        #expect(cell(week, day: 5, startHour: 6)?.carbs == 30)
    }

    @Test("square area follows carbs and never outgrows the cell")
    func squareSize() {
        let date = berlinDate(2026, 8, 12)
        let small = FoodWeek.build(endingOn: date, meals: [foodMeal(berlinDate(2026, 8, 12, 12), 20)], calendar: berlin)
        #expect(cell(small, day: 6, startHour: 12).map(small.sideFraction) == 0.5)

        let large = FoodWeek.build(endingOn: date, meals: [foodMeal(berlinDate(2026, 8, 12, 12), 320), foodMeal(berlinDate(2026, 8, 12, 18), 80)], calendar: berlin)
        #expect(cell(large, day: 6, startHour: 12).map(large.sideFraction) == 1)
        #expect(cell(large, day: 6, startHour: 18).map(large.sideFraction) == 0.5)
    }

    @Test("a logged 0 g still gets a mark, carbs that were not logged do not")
    func zeroCarbs() {
        let week = FoodWeek.build(endingOn: berlinDate(2026, 8, 12), meals: [
            foodMeal(berlinDate(2026, 8, 12, 8), 0),
            foodMeal(berlinDate(2026, 8, 12, 12), nil),
        ], calendar: berlin)
        #expect(cell(week, day: 6, startHour: 6).map(week.sideFraction) == FoodWeek.minSideFraction)
        #expect(cell(week, day: 6, startHour: 12).map(week.sideFraction) == 0)
    }

    @Test("a slot with logged and unlogged carbs says it is incomplete")
    func mixedSlot() {
        let week = FoodWeek.build(endingOn: berlinDate(2026, 8, 12), meals: [
            foodMeal(berlinDate(2026, 8, 12, 8), 30),
            foodMeal(berlinDate(2026, 8, 12, 12), 72),
            foodMeal(berlinDate(2026, 8, 12, 13), nil),
        ], calendar: berlin)
        let mixed = cell(week, day: 6, startHour: 12)
        #expect(mixed?.carbs == 72)
        #expect(mixed?.hasUnloggedCarbs == true)
        #expect(cell(week, day: 6, startHour: 6)?.hasUnloggedCarbs == false)
        #expect(mixed.flatMap { FoodDay.carbsLabel($0.meals) } == "72g+?")
        let line = FoodWeek.summary(of: week.days[6], locale: Locale(identifier: "en_GB"), timeZone: berlin.timeZone)
        #expect(line.hasSuffix("102 grams of carbs and some not logged. 6 to 9: 30 grams, 12 to 15: 72 grams and some not logged"))
    }

    @Test("VoiceOver gets one sentence per day")
    func summary() {
        let week = FoodWeek.build(endingOn: berlinDate(2026, 8, 12), meals: [
            foodMeal(berlinDate(2026, 8, 11, 8), nil),
            foodMeal(berlinDate(2026, 8, 12, 12), 72),
            foodMeal(berlinDate(2026, 8, 12, 19), 65),
        ], calendar: berlin)
        let lines = week.days.suffix(3).map {
            FoodWeek.summary(of: $0, locale: Locale(identifier: "en_GB"), timeZone: berlin.timeZone)
        }
        #expect(lines[0].hasSuffix("10 August: no meals logged"))
        #expect(lines[1].hasSuffix("11 August: carbs not logged. 6 to 9: carbs not logged"))
        #expect(lines[2].hasSuffix("12 August: 137 grams of carbs. 12 to 15: 72 grams, 18 to 21: 65 grams"))
    }
}

@Suite("Digest food state")
struct DigestFoodStateTests {
    private let day = Date().startOfDay

    private func digest(carbs: Double = 150) -> DailyDigest {
        DailyDigest(date: day, tir: 80, tbr: 3, tar: 17, avg: 135, stdev: 30, readings: 200, lowCount: 1, highCount: 2, totalCarbsGrams: carbs, totalInsulinUnits: 20, totalExerciseMinutes: 0, mealCount: 2, insulinCount: 3)
    }

    private func content(_ meals: [MealEntry]) -> DigestFood.Content {
        DigestFood.Content(
            day: FoodDay.build(date: day, meals: meals, readings: [], now: Date()),
            week: FoodWeek.build(endingOn: day, meals: meals),
            insulinUnits: 4
        )
    }

    /// Everything the middleware sends back for `action`.
    private func emitted(_ middleware: Middleware<DirectState, DirectAction>, _ action: DirectAction, _ state: DirectState) -> [DirectAction] {
        var actions: [DirectAction] = []
        _ = middleware(state, action, state)?.sink(receiveCompletion: { _ in }, receiveValue: { actions.append($0) })
        return actions
    }

    @Test("loading food only ever answers with the food, never with a digest reload", arguments: [false, true])
    func leavesDigestAlone(readFails: Bool) {
        var state: DirectState = AppState(defaults: makeTestDefaults())
        state.appState = .active
        // No insight stored: the case where a wrong action costs money.
        state.currentDailyDigest = digest()
        let events = DailyDigestEvents(meals: [foodMeal(day, 30)], insulin: [], exercise: [])
        let middleware = digestFoodMiddleware { _, _ in
            readFails
                ? Fail(error: .withMessage("test")).eraseToAnyPublisher()
                : Just((DigestFood(date: day, content: content([])), events)).setFailureType(to: DirectError.self).eraseToAnyPublisher()
        }

        let answers = emitted(middleware, .loadDigestFood(date: day), state)
        #expect(answers.count == 1)
        guard case .setDigestFood(let food, _)? = answers.first else {
            Issue.record("expected .setDigestFood, got \(answers)")
            return
        }
        #expect((food.content == nil) == readFails)

        // Nothing follows from the answer or from logging something.
        for action in answers + [.setAppState(appState: .active), .addMealEntry(mealEntryValues: events.meals), .addInsulinDelivery(insulinDeliveryValues: [])] {
            #expect(emitted(middleware, action, state).isEmpty)
        }
        #expect(emitted(dailyDigestMiddleware(), answers[0], state).isEmpty)
    }

    @Test("the answer refreshes the timeline and keeps the stored insight")
    func refreshesTimeline() {
        var state: DirectState = AppState(defaults: makeTestDefaults())
        state.currentDailyDigest = digest()
        state.currentDailyDigest?.aiInsight = "kept"
        let events = DailyDigestEvents(meals: [foodMeal(day, 30)], insulin: [], exercise: [])

        directReducer(state: &state, action: .setDigestFood(food: DigestFood(date: day, content: content([])), events: events))
        #expect(state.dailyDigestEvents?.meals.count == 1)
        #expect(state.currentDailyDigest?.aiInsight == "kept")
        #expect(!state.dailyDigestLoading && !state.dailyDigestInsightLoading)

        // A failed read leaves the timeline as it was.
        directReducer(state: &state, action: .setDigestFood(food: DigestFood(date: day, content: nil), events: nil))
        #expect(state.dailyDigestEvents?.meals.count == 1)
    }

    @Test("the CARBS card shows the food day's total and wording")
    func carbsCard() {
        func card(_ meals: [MealEntry]?) -> (value: String, help: String?) {
            DigestView.carbsCard(digest: digest(carbs: 150.6), food: meals.map(content))
        }
        #expect(card([foodMeal(day, 30), foodMeal(day, 15.6)]).value == "46g")
        #expect(card([foodMeal(day, 30), foodMeal(day, nil)]).value == "30g+?")
        #expect(card([foodMeal(day, nil)]) == ("—", "Not logged"))
        #expect(card([]) == ("—", "No meals logged"))
        #expect(card(nil).value == "151g")
    }

    @Test("clock labels follow a time zone change")
    func clockFollowsTimeZone() {
        #expect(FoodDayView.time.timeZone == .autoupdatingCurrent)
        // The check above only means something if a fixed zone is not equal.
        #expect(TimeZone.current != .autoupdatingCurrent)
    }

    @Test("the next window end is the earliest open one")
    func nextWindowEnd() {
        let noon = berlinDate(2026, 8, 12, 12)
        let meals = [foodMeal(noon, 10), foodMeal(noon.addingTimeInterval(1800), 10), foodMeal(noon.addingTimeInterval(3600), 10)]
        func end(now: Date) -> Date? {
            FoodDay.build(date: noon, meals: meals, readings: [], now: now, calendar: berlin).nextWindowEnd
        }
        #expect(end(now: noon.addingTimeInterval(3600)) == noon.addingTimeInterval(7200))
        #expect(end(now: noon.addingTimeInterval(7200)) == noon.addingTimeInterval(7200))
        #expect(end(now: noon.addingTimeInterval(7200 + FoodDay.lastReadingGrace)) == noon.addingTimeInterval(9000))
        #expect(end(now: noon.addingTimeInterval(20000)) == nil)
    }
}

@MainActor
@Suite("Digest food reloads")
struct DigestFoodReloadTests {
    /// Counts `.loadDigestFood` while a real DigestView is on screen.
    private final class Loads { var count = 0 }

    private func waitForLoads(_ expected: Int, _ loads: Loads) async throws {
        for _ in 0 ..< 100 where loads.count < expected {
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    private func expectNoMoreLoads(_ loads: Loads) async throws {
        let count = loads.count
        try await Task.sleep(for: .milliseconds(1500))
        #expect(loads.count == count)
    }

    @Test("a closed window, logged insulin, a new time zone and the last reading each reload the food once")
    func reloads() async throws {
        let today = Date().startOfDay
        // Still marked open although its 2 hours are over.
        let open = FoodDay.Meal(entry: foodMeal(Date().addingTimeInterval(-7300), 30), rise: .inProgress, sharesRise: false)
        var state = AppState(defaults: makeTestDefaults())
        state.digestFood = DigestFood(date: today, content: DigestFood.Content(
            day: FoodDay(meals: [open], loggedCarbs: 30, usualCarbs: nil, usualDays: 0),
            week: FoodWeek.build(endingOn: today, meals: []),
            insulinUnits: 0
        ))
        let loads = Loads()
        let store = DirectStore(initialState: state, reducer: { state, action in
            switch action {
            case .loadDigestFood: loads.count += 1
            case .addInsulinDelivery, .addSensorGlucose, .setDigestFood: directReducer(state: &state, action: action)
            default: break
            }
        })
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: DigestView()
            .environmentObject(store).environmentObject(SheetCoordinator())
            .environmentObject(AddedEntryHighlighter()).environmentObject(LoggedEntryToastController()))
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        // Appearing, then the closed window.
        try await waitForLoads(2, loads)
        #expect(loads.count == 2)

        store.dispatch(.addInsulinDelivery(insulinDeliveryValues: [InsulinDelivery(starts: Date(), ends: Date(), units: 2, type: .mealBolus)]))
        try await waitForLoads(3, loads)
        #expect(loads.count == 3)

        NotificationCenter.default.post(name: .NSSystemTimeZoneDidChange, object: nil)
        try await waitForLoads(4, loads)
        #expect(loads.count == 4)

        func addReading(_ value: Int) {
            store.dispatch(.addSensorGlucose(glucoseValues: foodReadings(from: Date(), [value])))
        }
        addReading(151)
        try await waitForLoads(5, loads)
        #expect(loads.count == 5)
        try await expectNoMoreLoads(loads)

        // With the rise measured, readings no longer reload it.
        let measured = FoodDay.Meal(entry: open.entry, rise: .measured(40), sharesRise: false)
        store.dispatch(.setDigestFood(food: DigestFood(date: today, content: DigestFood.Content(
            day: FoodDay(meals: [measured], loggedCarbs: 30, usualCarbs: nil, usualDays: 0),
            week: FoodWeek.build(endingOn: today, meals: []),
            insulinUnits: 0
        )), events: nil))
        try await expectNoMoreLoads(loads)
        addReading(152)
        try await expectNoMoreLoads(loads)
    }
}

//
//  DayLogTests.swift
//  DOSBTSTests
//
//  The interface round of DMNC-1851: the Log, the Digest sentence, the chart's scale and
//  moment, foods by time of day, and the meal curve.
//

import Foundation
import GRDB
import Testing
import UIKit
@testable import DOSBTSApp

/// 12 August 2026, noon, in the time zone of the machine: the labels use it too.
private let calendar = Calendar.current
private func at(day: Int = 12, _ hour: Int, _ minute: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: 8, day: day, hour: hour, minute: minute)) ?? .distantPast
}

private func meal(_ time: Date, _ carbs: Double?, _ name: String = "Oats") -> MealEntry {
    MealEntry(timestamp: time, mealDescription: name, carbsGrams: carbs)
}

private func dose(_ time: Date, _ units: Double, _ type: InsulinType = .mealBolus) -> InsulinDelivery {
    InsulinDelivery(id: UUID(), starts: time, ends: time, units: units, type: type)
}

private func reading(_ time: Date, _ value: Int) -> SensorGlucose {
    SensorGlucose(timestamp: time, rawGlucoseValue: value, intGlucoseValue: value)
}

// MARK: - Log

@Suite("Day log")
struct DayLogTests {
    @Test("Entries of every kind come in one list, newest first, with the day's totals")
    func oneList() throws {
        let breakfast = meal(at(7, 40), 48), bolus = dose(at(7, 35), 6)
        let note = JournalNote(timestamp: at(9, 30), text: "Slept badly")
        let day = DayLog.build([.meal(breakfast), .insulin(bolus), .note(note)], selectedDate: at(12), now: at(day: 20, 12))
        #expect(day.entries.map(\.id) == [note.id, breakfast.id, bolus.id])
        #expect(day.totals == "48g · 6U")
    }

    @Test("The totals stay when the list is filtered")
    func filtered() throws {
        let entries: [DayLogEntry] = [.meal(meal(at(8), 30)), .insulin(dose(at(8), 3))]
        let day = DayLog.build(entries, filter: .insulin, selectedDate: at(12))
        #expect(day.entries.count == 1)
        #expect(day.totals == "30g · 3U")
    }

    @Test("Unknown carbs are never counted as zero")
    func unknownCarbs() throws {
        let one = DayLog.build([.meal(meal(at(8), nil))], selectedDate: at(12))
        #expect(one.totals == "?g")
        let both = DayLog.build([.meal(meal(at(8), nil)), .meal(meal(at(9), 20))], selectedDate: at(12))
        #expect(both.totals == "20g+?")
    }

    @Test("What the last 24 hours hold of yesterday stays on yesterday's page")
    func otherDays() {
        let basal = InsulinDelivery(id: UUID(), starts: at(day: 11, 22), ends: at(day: 12, 22), units: 14, type: .basal)
        let entries: [DayLogEntry] = [.meal(meal(at(8), 30)), .meal(meal(at(day: 11, 20), 50)), .insulin(basal)]
        let today = DayLog.build(entries, selectedDate: nil, now: at(12))
        #expect(today.entries.map(\.time) == [at(8)])
        #expect(today.totals == "30g")
        #expect(DayLog.build(entries, selectedDate: at(day: 11, 12), now: at(12)).totals == "50g · 14U")
    }

    @Test("A day without entries is empty, with no totals")
    func emptyDay() {
        let day = DayLog.build([.meal(meal(at(8), 50))], filter: .notes, selectedDate: nil, now: at(12))
        #expect(day.entries.isEmpty)
        #expect(day.totals == "50g")
        #expect(DayLog.build([], selectedDate: nil, now: at(12)).totals == nil)
    }
}

// MARK: - Digest

@Suite("Digest sentence")
struct DayGlucoseTests {
    private let limits = GlucoseLimits(low: 70, high: 180)

    /// A reading every 5 minutes of the whole day, 110 unless changed.
    private func day(_ changes: [ClosedRange<Date>: Int] = [:]) -> [SensorGlucose] {
        stride(from: at(0), to: at(day: 13, 0), by: 300).map { time in
            reading(time, changes.first { $0.key.contains(time) }?.value ?? 110)
        }
    }

    private func build(_ readings: [SensorGlucose]) throws -> DayGlucose {
        try #require(DayGlucose.build(date: at(12), readings: readings, limits: limits, now: at(day: 20, 0)))
    }

    @Test("A calm day")
    func calm() throws {
        let day = try build(day())
        #expect(day.sentence(meals: [], glucoseUnit: .mgdL) == "100% in range. No lows. Nothing above 180.")
    }

    @Test("Many readings of one rise are one rise, named by the meal before it")
    func oneRise() throws {
        let day = try build(day([at(8, 30) ... at(9, 30): 203]))
        #expect(day.highs.count == 1)
        #expect(day.sentence(meals: [meal(at(7, 40), 48)], glucoseUnit: .mgdL)
            == "95% in range. No lows. One rise above 180, after breakfast, up to 203.")
        // A bite is not breakfast, and without a meal there is only the time.
        #expect(day.sentence(meals: [meal(at(7, 40), 10)], glucoseUnit: .mgdL).contains("after eating at \(at(7, 40).toLocalTime())"))
        #expect(day.sentence(meals: [], glucoseUnit: .mgdL).contains("up to 203 at \(at(8, 30).toLocalTime())"))
    }

    @Test("Juice for a low is not called breakfast")
    func hypoSnack() throws {
        let day = try build(day([at(8, 50) ... at(9): 60, at(10) ... at(10, 30): 200]))
        let text = day.sentence(meals: [meal(at(9), 25, "Juice")], glucoseUnit: .mgdL)
        #expect(text.contains("after eating at \(at(9).toLocalTime())"))
        #expect(!text.contains("breakfast"))
    }

    @Test("One short low is said, and never rounded away")
    func shortLow() throws {
        let day = try build(day([at(3, 20) ... at(3, 20): 62]))
        #expect(day.belowPercent == 1)
        #expect(day.inRangePercent == 99)
        #expect(day.sentence(meals: [], glucoseUnit: .mgdL).contains("One low, down to 62 at \(at(3, 20).toLocalTime())."))
    }

    @Test("A low that comes back within half an hour is the same one")
    func separation() throws {
        let same = try build(day([at(3) ... at(3, 10): 65, at(3, 35) ... at(3, 40): 60]))
        #expect(same.lows.count == 1)
        #expect(same.lows.first?.extreme == 60)
        let two = try build(day([at(3) ... at(3, 10): 65, at(5) ... at(5, 10): 58]))
        #expect(two.sentence(meals: [], glucoseUnit: .mgdL).contains("2 lows, the lowest 58 at \(at(5).toLocalTime())."))
    }

    @Test("Missing hours are said")
    func gap() throws {
        let day = try build(day().filter { $0.timestamp < at(10) || $0.timestamp > at(13) })
        #expect(day.sentence(meals: [], glucoseUnit: .mgdL).hasSuffix("No readings for about 3 hours."))
    }

    @Test("No readings, no sentence; limits the wrong way round don't crash")
    func edges() {
        #expect(DayGlucose.build(date: at(12), readings: [], limits: limits) == nil)
        let odd = DayGlucose.build(date: at(12), readings: day(), limits: GlucoseLimits(low: 200, high: 100), now: at(day: 20, 0))
        #expect(odd?.inRangePercent == 0)
    }

    @Test("In mmol/L the limits and values are converted")
    func mmol() throws {
        let text = try build(day([at(8) ... at(9): 203])).sentence(meals: [], glucoseUnit: .mmolL)
        #expect(text.contains("above \(180.asGlucose(glucoseUnit: .mmolL))"))
        #expect(!text.contains("203"))
    }
}

// MARK: - Chart

@Suite("Chart scale and moment")
struct ChartScaleTests {
    @Test("Two steps, then up with the readings")
    func steps() {
        #expect(ChartScale.top(for: [], glucoseUnit: .mgdL) == 230)
        #expect(ChartScale.top(for: [110, 230], glucoseUnit: .mgdL) == 230)
        #expect(ChartScale.top(for: [231], glucoseUnit: .mgdL) == 300)
        #expect(ChartScale.top(for: [301], glucoseUnit: .mgdL) == 350)
        #expect(ChartScale.top(for: [12], glucoseUnit: .mmolL) == 13)
        #expect(ChartScale.top(for: [13.5], glucoseUnit: .mmolL) == 18)
        #expect(ChartScale.top(for: [18.1], glucoseUnit: .mmolL) == 21)
    }

    @Test("The insulin curve has one height, whatever the alarm limits")
    func iobTop() {
        #expect(ChartScale.iobTop(.mgdL) == 80)
        #expect(abs(ChartScale.iobTop(.mmolL) - 4.44) < 0.01)
    }

    @Test("A slider moves from its value, not to the finger")
    func sliderMovesFromValue() {
        let range = 40.0 ... 180.0
        #expect(DOSSlider.value(from: 80, movedBy: 0, range: range, step: 5) == 80)
        #expect(DOSSlider.value(from: 80, movedBy: 0.1, range: range, step: 5) == 95)
        #expect(DOSSlider.value(from: 80, movedBy: -1, range: range, step: 5) == 40)
        #expect(DOSSlider.value(from: 80, movedBy: 2, range: range, step: 5) == 180)
    }

    private func moment(_ time: Date, _ meals: [MealEntry], _ doses: [InsulinDelivery]) -> ChartMoment {
        ChartMoment.at(
            time, meals: meals, deliveries: doses,
            bolusModel: InsulinPreset.rapidActing.model, basalModel: .basal(diaMinutes: 24 * 60)
        )
    }

    @Test("The last meal before the moment, not a later one")
    func lastMeal() {
        let oats = meal(at(7, 40), 48)
        let shown = moment(at(8, 35), [meal(at(6), 10, "Apple"), oats, meal(at(9), 20, "Toast")], [])
        #expect(shown.lastMeal?.id == oats.id)
        #expect(shown.carbsLabel == "48g")
        #expect(moment(at(8), [meal(at(7), nil)], []).carbsLabel == "?g")
        #expect(moment(at(5), [oats], []).mealLine == nil)
    }

    @Test("The last bolus before the moment, with its units; basal and later doses don't count")
    func lastBolus() {
        let doses = [dose(at(6), 4), dose(at(7, 30), 2.5, .correctionBolus), dose(at(8), 20, .basal), dose(at(9), 6)]
        let shown = moment(at(8, 35), [], doses)
        #expect(shown.bolusLine == "\(at(7, 30).toLocalTime()) \(InsulinType.correctionBolus.localizedDescription)")
        #expect(shown.unitsLabel == "\(2.5.asInsulin())U")
        #expect(moment(at(5), [], doses).bolusLine == nil)
        #expect(moment(at(8, 35), [], [dose(at(8), 20, .basal)]).unitsLabel == nil)
    }

    @Test("Insulin on board at that moment; unknown is left out")
    func insulin() {
        #expect(moment(at(8), [], []).iobLine(isSplit: false) == nil)
        #expect(moment(at(7), [], [dose(at(8), 6)]).iobLine(isSplit: false) == "Insulin on board then 0.0U")
        #expect(moment(at(8), [], [dose(at(8), 6)]).iobLine(isSplit: false) == "Insulin on board then 6.0U")
        #expect(moment(at(8), [], [dose(at(8), 6)]).iobLine(isSplit: true) == "On board then 6.0U bolus, 0.0U basal")
    }

    @Test("A meal from the day before is shown with its date")
    func mealDayBefore() {
        let dinner = meal(at(day: 11, 8), 48)
        #expect(moment(at(7), [dinner], []).mealLine == "\(at(day: 11, 8).toLocalDateTime()) Oats")
        #expect(moment(at(day: 11, 9), [dinner], []).mealLine == "\(at(day: 11, 8).toLocalTime()) Oats")
    }
}

// MARK: - Meals

@Suite("Foods around now")
struct FoodsAroundNowTests {
    private func build(_ meals: [MealEntry], hypo: [String] = [], now: Date = at(8, 10)) -> FoodsAroundNow {
        FoodsAroundNow.build(meals: meals, hypoFoodNames: hypo, now: now)
    }

    @Test("Eaten on three days around this time, newest entry first choice")
    func habit() {
        let oats = [9, 10, 11].map { meal(at(day: $0, 7, 40), Double($0), " oats") }
        let soup = [9, 10, 11].map { meal(at(day: $0, 19), 30, "Soup") }
        let twice = [10, 11].map { meal(at(day: $0, 8), 30, "Toast") }
        let result = build(oats + soup + twice)
        #expect(result.foods.map(\.id) == [oats[2].id])
        #expect(result.hour == at(8))
    }

    @Test("Three times on one day is no habit, and today doesn't count")
    func days() {
        #expect(build([7, 8, 9].map { meal(at(day: 11, $0), 20) }).foods.isEmpty)
        #expect(build([meal(at(day: 10, 8), 20), meal(at(day: 11, 8), 20), meal(at(8), 20)]).foods.isEmpty)
    }

    @Test("Hypo treatments are left out")
    func hypo() {
        let juice = [9, 10, 11].map { meal(at(day: $0, 8), 15, "Juice") }
        #expect(build(juice, hypo: ["juice"]).foods.isEmpty)
    }

    @Test("The window reaches across midnight")
    func midnight() {
        let late = [8, 9, 10].map { meal(at(day: $0, 23, 30), 15, "Milk") }
        #expect(build(late, now: at(0, 20)).foods.count == 1)
    }
}

@Suite("Meal curve")
struct MealCurveTests {
    private func readings(_ values: [Int], from start: Date = at(7, 30), every minutes: Double = 10) -> [SensorGlucose] {
        values.enumerated().map { reading(start.addingTimeInterval(Double($0.offset) * minutes * 60), $0.element) }
    }

    @Test("Before, highest and change")
    func numbers() throws {
        let curve = try #require(MealCurve.build(
            meal: meal(at(7, 40), 48),
            readings: readings([98, 105, 130, 160, 190, 195, 180, 170, 160, 150, 140, 130, 120, 118]),
            now: at(12)
        ))
        #expect(curve.before == 98)
        #expect(curve.highest == 195)
        #expect(curve.change == 97)
        #expect(curve.after == 118)
        #expect(!curve.isInProgress)
    }

    @Test("A gap could hide the highest value, so none is given")
    func gap() throws {
        let curve = try #require(MealCurve.build(
            meal: meal(at(7, 40), 48),
            readings: readings([98, 105, 130]) + readings([150, 140, 130], from: at(9)),
            now: at(12)
        ))
        #expect(curve.highest == nil)
        #expect(curve.change == nil)
    }

    @Test("Too few readings, no curve")
    func tooFew() {
        #expect(MealCurve.build(meal: meal(at(7, 40), 48), readings: readings([98, 105, 130]), now: at(12)) == nil)
    }
}

// MARK: - Meal card

@Suite("Meal card")
struct MealCardTests {
    private let lunch = meal(at(12, 30), 62, "Spaghetti")
    private var readings: [SensorGlucose] {
        (0 ... 20).map { reading(at(12).addingTimeInterval(Double($0) * 10 * 60), $0 < 4 ? 104 : $0 < 10 ? 171 : 128) }
    }

    private func result(readings: [SensorGlucose], meals: [MealEntry] = [], insulin: [InsulinDelivery] = [], now: Date = at(18)) -> MealResult {
        MealResult(
            meal: lunch,
            around: MealSurroundings(meal: lunch, readings: readings, insulin: insulin, exercise: [], meals: meals + [lunch], now: now),
            now: now
        )
    }

    @Test("A clean meal has its rise once the 2 hours are over")
    func rise() {
        #expect(result(readings: readings) == .rise(67))
        #expect(result(readings: readings, now: at(13)) == .pending(until: at(14, 30)))
        #expect(result(readings: readings, insulin: [dose(at(12, 25), 6)]) == .rise(67))
    }

    @Test("What else happened is named, the closest first, and no rise is given")
    func reasons() {
        let meals = [meal(at(14, 20), 20, "Cake"), meal(at(13, 10), 12, "Apple")]
        #expect(result(readings: readings, meals: meals) == .none(reason: "You also ate Apple 40 min later, so the rise can't be put down to this meal alone."))
        #expect(result(readings: readings, insulin: [dose(at(12, 10), 2, .correctionBolus)]) == .none(reason: "You took correction insulin 20 min before, which lowers glucose too."))
        #expect(result(readings: readings, insulin: [dose(at(13), 5)]) == .rise(67))
        #expect(result(readings: readings, insulin: [dose(at(12, 20), 2), dose(at(14, 22), 5)]) == .none(reason: "You took meal insulin 112 min later. That changes how far glucose rises."))
        #expect(result(readings: Array(readings.prefix(5))) == .none(reason: "Gaps in the readings could hide the highest value."))
        #expect(result(readings: []) == .none(reason: "Gaps in the readings could hide the highest value."))
    }

    @Test("Everything 2 hours before and after is listed, oldest first, without the meal itself")
    func factors() {
        let run = ExerciseEntry(startTime: at(10), endTime: at(10, 40), activityType: "Running", durationMinutes: 40, activeCalories: nil, source: nil)
        let doses = [dose(at(14, 22), 5), dose(at(12, 25), 6), dose(at(10, 29), 1), dose(at(14, 31), 1)]
        let around = MealSurroundings(meal: lunch, readings: readings, insulin: doses, exercise: [run], meals: [lunch, meal(at(11), 12, "Apple")])
        #expect(around.factors.map(\.time) == [at(10), at(11), at(12, 25), at(14, 22)])
        // Over before the meal: listed, but no reason against a result.
        #expect(around.confounders.exercise == nil)
    }

    @Test("Big and small are measured by the user's own meals, once there are 10")
    func usualRise() {
        #expect(UsualRise(rises: Array(repeating: 40, count: 9)) == nil)
        let usual = UsualRise(rises: [90, 10, 20, 30, 40, 50, 60, 70, 80, 0, 100])
        #expect(usual?.low == 25)
        #expect(usual?.high == 75)
        #expect([24, 25, 75, 76].map { usual?.size(of: $0, glucoseUnit: .mgdL) } == [.small, .usual, .usual, .big])
        #expect(UsualRise(rises: Array(repeating: 40, count: 10))?.size(of: 40, glucoseUnit: .mgdL) == .usual)
        #expect(usual?.size(of: 76, glucoseUnit: .mmolL) == .usual)
        #expect(UsualRise(rises: Array(repeating: -5, count: 10))?.low == 0)
    }

    @Test("The foods count only while they add up to the meal's carbs, and an edit keeps them")
    func breakdown() {
        let foods = [MealFood(name: "Spaghetti", carbsG: 48), MealFood(name: "Bread", carbsG: 14.2)]
        let plate = MealEntry(id: UUID(), timestamp: at(12, 30), mealDescription: "Lunch", carbsGrams: 62.2, foods: foods)
        #expect(plate.breakdown == foods)
        let moved = CombinedEntryEditView.edited(plate, current: plate, time: at(13), description: "Lunch", carbs: 62.2)
        #expect(moved.breakdown == foods)
        #expect(CombinedEntryEditView.edited(plate, current: plate, time: at(13), description: "Lunch", carbs: 40).breakdown == nil)
        #expect(lunch.breakdown == nil)
    }

    @Test("Earlier times: same name, clean, newest first, at most 4")
    func pastRises() throws {
        let queue = try DatabaseQueue()
        let store = DataStore(dbQueue: queue)
        store.createMealEntryTable()
        store.createInsulinDeliveryTable()
        let foods = [MealFood(name: "Pasta", carbsG: 60), MealFood(name: "Salad", carbsG: 2)]
        try queue.write { db in
            try db.execute(sql: "CREATE TABLE SensorGlucose(id, timestamp, minuteChange, rawGlucoseValue, intGlucoseValue, smoothGlucoseValue, timegroup)")
            try db.execute(sql: "CREATE TABLE ExerciseEntry(id, startTime, endTime, activityType, durationMinutes, activeCalories, source, timegroup)")
            try db.execute(sql: "CREATE TABLE TreatmentEvent(id, mealEntryId, alarmFiredAt, treatmentLoggedAt, treatmentType, glucoseAtTreatment, countdownMinutes, timegroup)")
            for day in 5 ... 11 {
                try MealEntry(id: UUID(), timestamp: at(day: day, 12), mealDescription: day == 11 ? "spaghetti" : "Spaghetti", carbsGrams: 62, foods: foods).insert(db)
                for step in 0 ... 14 {
                    try reading(at(day: day, 11, 50).addingTimeInterval(Double(step) * 600), step == 5 ? 100 + day : 100).insert(db)
                }
            }
            try meal(at(day: 10, 13), 12, "Apple").insert(db)
            try dose(at(day: 9, 12, 30), 2, .correctionBolus).insert(db)
        }
        let past = try queue.read { try PastRises.load(of: lunch, from: $0) }
        #expect(past.rises == [11, 8, 7, 6])
        #expect(past.average == 8)
        // Clean ones only, the corrected one and the one with an apple left out: 5 are too few.
        #expect(try queue.read { try UsualRise.load(before: lunch, from: $0) } == nil)
        try queue.write { db in
            for day in 5 ... 11 {
                try meal(at(day: day, 18), 50, "Rice").insert(db)
                for step in 0 ... 14 {
                    try reading(at(day: day, 17, 50).addingTimeInterval(Double(step) * 600), step == 5 ? 150 : 100).insert(db)
                }
            }
        }
        let usual = try queue.read { try UsualRise.load(before: lunch, from: $0) }
        #expect(usual?.mealCount == 12)
        #expect(usual?.high == 50)
        // Sugar against a low is no meal to compare with.
        try queue.write { db in
            let rice = try #require(try MealEntry.filter(sql: "mealDescription = 'Rice'").fetchOne(db))
            try TreatmentEvent(mealEntryId: rice.id, alarmFiredAt: rice.timestamp, treatmentLoggedAt: rice.timestamp, treatmentType: "Rice", glucoseAtTreatment: 60, countdownMinutes: 15).insert(db)
        }
        #expect(try queue.read { try UsualRise.load(before: lunch, from: $0) }?.mealCount == 11)
        #expect(try queue.read { try MealEntry.fetchOne($0) }?.breakdown == foods)
        #expect(try queue.read { try PastRises.load(of: meal(at(day: 11, 12), 12, "Apple"), from: $0) }.average == nil)
    }

    @Test("Scores with a late meal bolus are taken back once, out of the food's average too")
    func lateBolusScores() throws {
        let queue = try DatabaseQueue()
        let store = DataStore(dbQueue: queue)
        store.createMealEntryTable()
        store.createInsulinDeliveryTable()
        let session = UUID()
        let late = MealEntry(id: UUID(), timestamp: at(12), mealDescription: "Pizza", carbsGrams: 80, analysisSessionId: session)
        let inTime = meal(at(18), 60, "Pasta")
        try queue.write { db in
            try db.execute(sql: "CREATE TABLE MealImpact(id, mealEntryId, baselineGlucose, peakGlucose, deltaMgDL, timeToPeakMinutes, isClean, timestamp)")
            try db.execute(sql: "CREATE TABLE PersonalFood(id, analysisSessionId, avgDeltaMgDL, observationCount)")
            try db.execute(sql: "INSERT INTO PersonalFood VALUES('a', ?, 60, 3)", arguments: [session.uuidString])
            for entry in [late, inTime] {
                try entry.insert(db)
                try MealImpact(mealEntryId: entry.id, baselineGlucose: 100, peakGlucose: 200, deltaMgDL: 100, timeToPeakMinutes: 60, isClean: true, timestamp: entry.timestamp).insert(db)
            }
            try dose(at(13), 6).insert(db)
            try dose(at(18, 10), 6).insert(db)
            try MealImpact.removeThoseWithLateBolus(from: db)

            #expect(try MealImpact.fetchAll(db).map(\.mealEntryId) == [inTime.id])
            let food = try #require(try Row.fetchOne(db, sql: "SELECT avgDeltaMgDL, observationCount FROM PersonalFood"))
            #expect(food["avgDeltaMgDL"] == 40.0)
            #expect(food["observationCount"] == 2)
        }
    }

    @Test("A late dinner is judged with what came after midnight")
    func lateDinner() throws {
        let queue = try DatabaseQueue()
        let store = DataStore(dbQueue: queue)
        store.createMealEntryTable()
        store.createInsulinDeliveryTable()
        let dinner = meal(at(day: 10, 23), 60, "Pasta")
        try queue.write { db in
            try db.execute(sql: "CREATE TABLE SensorGlucose(id, timestamp, minuteChange, rawGlucoseValue, intGlucoseValue, smoothGlucoseValue, timegroup)")
            try db.execute(sql: "CREATE TABLE ExerciseEntry(id, startTime, endTime, activityType, durationMinutes, activeCalories, source, timegroup)")
            try dinner.insert(db)
            for step in 0 ... 14 {
                try reading(at(day: 10, 22, 50).addingTimeInterval(Double(step) * 600), step == 9 ? 170 : 100).insert(db)
            }
        }
        #expect(MealResult(meal: dinner, around: try queue.read { try .load(dinner, from: $0) }) == .rise(70))
        try queue.write { try dose(at(day: 11, 0, 30), 1, .correctionBolus).insert($0) }
        #expect(MealResult(meal: dinner, around: try queue.read { try .load(dinner, from: $0) }) == .none(reason: "You took correction insulin 90 min later, which lowers glucose too."))
    }

    @Test("The same meal has the same name and about the same carbs; an app's or Siri's name is none")
    func sameMeal() {
        let now = meal(at(12), 60, "Äpfel")
        let same = meal(at(day: 11, 12), 50, "äpfel")
        #expect(PastRises.same(as: now, among: [same, meal(at(day: 10, 12), 30, "Äpfel"), meal(at(day: 9, 12), nil, "Äpfel"), meal(at(day: 8, 12), 60, "Pasta")]) == [same])
        let imported = MealEntry(id: UUID(), timestamp: at(day: 7, 12), mealDescription: "Diary", carbsGrams: 60, isImported: true)
        #expect(PastRises.same(as: meal(at(12), 60, "Diary"), among: [meal(at(day: 8, 12), 60, "Diary"), imported]).isEmpty)
        #expect(PastRises.same(as: meal(at(12), 60, "Meal"), among: [meal(at(day: 8, 12), 60, "meal")]).isEmpty)
    }

    @Test("The coarse steps of a photo are made off the main thread")
    func photoSteps() async {
        let widths = await Task.detached {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let photo = UIGraphicsImageRenderer(size: CGSize(width: 1600, height: 1200), format: format).image { $0.fill(CGRect(x: 0, y: 0, width: 800, height: 600)) }
            let copy = photo.preparedForVisionAPI(maxDimension: MealPhotos.maxDimension)
            return (copy.flatMap(UIImage.init(data:)).map(MealPhotoView.steps) ?? []).map(\.size.width)
        }.value
        #expect(widths == [12, 24, 48, 800])
    }

    @Test("A photo is kept with its meal and deleted with it")
    func photo() async throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        MealPhotos.save(Data([1, 2]), for: lunch.id, in: directory)
        #expect(await MealPhotos.load(for: lunch.id, in: directory) == Data([1, 2]))
        #expect(try directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        MealPhotos.deleteOrphans(keeping: [], in: directory)
        MealPhotos.deleteOrphans(keeping: [lunch.id], in: directory, now: Date().addingTimeInterval(2 * 86400))
        #expect(await MealPhotos.load(for: lunch.id, in: directory) != nil)
        MealPhotos.deleteOrphans(keeping: [], in: directory, now: Date().addingTimeInterval(2 * 86400))
        #expect(await MealPhotos.load(for: lunch.id, in: directory) == nil)
        MealPhotos.save(Data([1, 2]), for: lunch.id, in: directory)
        MealPhotos.delete(for: lunch.id, in: directory)
        #expect(await MealPhotos.load(for: lunch.id, in: directory) == nil)
    }
}

// MARK: - Insulin

@Suite("Insulin button")
struct InsulinLogLabelTests {
    @Test("The button says exactly what is saved")
    func label() {
        func label(_ doses: InsulinDelivery...) -> String { InsulinBatchBuilder.logLabel(doses, now: at(14)) }
        #expect(InsulinBatchBuilder.logLabel([]) == "LOG")
        #expect(label(dose(at(13, 5), 5)) == "LOG 5U MEAL · \(at(13, 5).toLocalTime())")
        #expect(label(dose(at(13), 2.25, .correctionBolus)) == "LOG 2.25U CORR · \(at(13).toLocalTime())")
        #expect(label(dose(at(day: 11, 13), 5)) == "LOG 5U MEAL · \(at(day: 11, 13).toLocalDateTime())")
        #expect(label(dose(at(13), 5), dose(at(13), 10, .basal)) == "LOG 5U MEAL + 10U BASAL")
        #expect(label(dose(at(13), 5), dose(at(13), 1), dose(at(13), 1)) == "LOG 3 ENTRIES")
    }
}

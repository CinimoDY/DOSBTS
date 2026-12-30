//
//  MealCurve.swift
//  DOSBTS
//

import Foundation

/// The glucose around one meal, for the meal sheet.
struct MealCurve: Equatable {
    static let lead: TimeInterval = 30 * 60
    static let tail: TimeInterval = 3 * 60 * 60

    struct Point: Equatable, Identifiable {
        let time: Date
        let mgdL: Int
        var id: Date { time }
    }

    let mealTime: Date
    let points: [Point]
    /// nil where a reading is missing, or a gap could hide the highest one.
    let before: Int?
    let highest: Int?
    let change: Int?
    /// 2 hours after the meal, from a reading at most 10 minutes away.
    let after: Int?
    let isInProgress: Bool

    /// nil when there are too few readings to draw.
    static func build(meal: MealEntry, readings: [SensorGlucose], now: Date = Date()) -> MealCurve? {
        let start = meal.timestamp.addingTimeInterval(-lead)
        let end = meal.timestamp.addingTimeInterval(tail)
        let shown = readings.filter { $0.timestamp >= start && $0.timestamp <= end }
        guard shown.count >= ResponseKernel.lowConfidenceReadings else { return nil }

        let summary = ResponseKernel.summarize(.meal(at: meal.timestamp), readings: readings, now: now)
        let twoHoursLater = meal.timestamp.addingTimeInterval(ResponseKernel.mealLagSeconds)
        let after = shown
            .filter { abs($0.timestamp.timeIntervalSince(twoHoursLater)) <= 10 * 60 }
            .min { abs($0.timestamp.timeIntervalSince(twoHoursLater)) < abs($1.timestamp.timeIntervalSince(twoHoursLater)) }
        let isCovered = FoodDay.isCovered(meal.timestamp, until: summary.end, by: readings)
        return MealCurve(
            mealTime: meal.timestamp,
            points: shown.map { Point(time: $0.timestamp, mgdL: $0.glucoseValue) },
            before: summary.baseline,
            highest: isCovered ? summary.extremum : nil,
            change: isCovered ? summary.delta : nil,
            after: summary.isInProgress ? nil : after?.glucoseValue,
            isInProgress: summary.isInProgress
        )
    }
}

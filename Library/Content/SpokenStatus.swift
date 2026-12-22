//
//  SpokenStatus.swift
//  DOSBTS
//

import Foundation

// MARK: - SpokenStatus

/// What Siri answers. An old reading is never given as the current one.
enum SpokenStatus {
    static func glucose(_ reading: SensorGlucose?, unit: GlucoseUnit, now: Date = Date()) -> String {
        guard let reading else {
            return "There is no glucose reading yet."
        }

        let value = value(of: reading, unit: unit)
        switch GlucoseStaleness.of(readingTimestamp: reading.timestamp, now: now) {
        case .fresh:
            guard let trend = trend(reading.trend) else { return "Your glucose is \(value)." }
            return "Your glucose is \(value), \(trend)."
        case .stale(minutes: let minutes):
            return "Your glucose was \(value), \(age(minutes)) ago."
        case .veryStale(minutes: let minutes):
            return "There is no current reading. The last one was \(value), \(age(minutes)) ago."
        }
    }

    /// `result` is nil for someone who never logged insulin.
    static func insulinOnBoard(_ result: IOBResult?, isSplit: Bool) -> String {
        guard let result else {
            return "No insulin is logged."
        }
        guard result.total > 0 else {
            return "You have no insulin on board."
        }
        guard isSplit, result.correctionBasalIOB > 0 else {
            return "You have \(units(result.total)) on board."
        }
        return "You have \(units(result.mealSnackIOB)) of bolus and \(units(result.correctionBasalIOB)) of basal on board."
    }

    static func units(_ units: Double) -> String {
        let rounded = number(units)
        return rounded == 1.0.formatted() ? "\(rounded) unit" : "\(rounded) units"
    }

    static func grams(_ grams: Double) -> String {
        let rounded = number(grams)
        return rounded == 1.0.formatted() ? "\(rounded) gram" : "\(rounded) grams"
    }

    /// "today at 08:15", "yesterday at 22:00" or "on Sunday at 09:30".
    static func time(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let clock = date.toLocalTime()
        if calendar.isDate(date, inSameDayAs: now) { return "today at \(clock)" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "yesterday at \(clock)"
        }
        return "on \(date.formatted(.dateTime.weekday(.wide))) at \(clock)"
    }

    // MARK: Private

    private static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0 ... 2)).grouping(.never))
    }

    private static func value(of reading: SensorGlucose, unit: GlucoseUnit) -> String {
        let value = reading.glucoseValue.asGlucose(glucoseUnit: unit, withUnit: true)
        switch reading.type {
        case .low: return "\(value) or lower"
        case .high: return "\(value) or higher"
        default: return value
        }
    }

    private static func trend(_ trend: SensorTrend) -> String? {
        switch trend {
        case .rapidlyRising: return "rising very fast"
        case .fastRising: return "rising fast"
        case .rising: return "rising"
        case .constant: return "steady"
        case .falling: return "falling"
        case .fastFalling: return "falling fast"
        case .rapidlyFalling: return "falling very fast"
        case .unknown: return nil
        }
    }

    private static func age(_ minutes: Int) -> String {
        switch minutes {
        case ..<120: return "\(minutes) minutes"
        case ..<(48 * 60): return "\(minutes / 60) hours"
        default: return "\(minutes / (24 * 60)) days"
        }
    }
}

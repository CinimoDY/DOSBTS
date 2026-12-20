//
//  DayGlucose.swift
//  DOSBTS
//

import Foundation

struct GlucoseLimits: Equatable {
    let low: Int
    let high: Int
}

/// One day's glucose as the Digest tells it: stretches below and above the limits, not
/// single readings, and a sentence the app writes itself, without AI.
struct DayGlucose: Equatable {
    struct Episode: Equatable {
        let start: Date
        /// The lowest reading of a low, the highest of a high.
        let extreme: Int
        let extremeAt: Date
    }

    /// Out-of-range readings this far apart belong to two episodes, as in the clinic report.
    static let separation = TimeInterval(ClinicReportBuilder.hypoSeparationMinutes * 60)
    /// Shorter gaps are normal between readings.
    static let maxGap: TimeInterval = 20 * 60
    /// From here on the sentence says that readings are missing.
    static let notableGap: TimeInterval = 60 * 60
    static let mealLookback: TimeInterval = 3 * 60 * 60

    let limits: GlucoseLimits
    let lows: [Episode]
    let highs: [Episode]
    /// Whole percent that add up to 100. Anything above zero shows as at least 1, so the
    /// bar never hides a low.
    let belowPercent: Int
    let abovePercent: Int
    let missing: TimeInterval
    let average: Int

    var inRangePercent: Int { 100 - belowPercent - abovePercent }

    /// nil without a reading on that day.
    static func build(
        date: Date,
        readings: [SensorGlucose],
        limits: GlucoseLimits,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> DayGlucose? {
        guard let day = calendar.dateInterval(of: .day, for: date) else { return nil }
        let readings = readings
            .filter { $0.timestamp >= day.start && $0.timestamp < day.end }
            .sorted { $0.timestamp < $1.timestamp }
        guard !readings.isEmpty else { return nil }

        let lows = readings.filter { $0.glucoseValue < limits.low }
        let highs = readings.filter { $0.glucoseValue > limits.high }
        func percent(_ count: Int) -> Int {
            Self.percent(Double(count) / Double(readings.count) * 100)
        }
        let below = percent(lows.count)

        let times = [day.start] + readings.map(\.timestamp) + [min(day.end, now)]
        let missing = zip(times, times.dropFirst())
            .map { $1.timeIntervalSince($0) }
            .filter { $0 > maxGap }
            .reduce(0, +)

        return DayGlucose(
            limits: limits,
            lows: episodes(lows) { $0 < $1 },
            highs: episodes(highs) { $0 > $1 },
            belowPercent: below,
            abovePercent: min(100 - below, percent(highs.count)),
            missing: missing,
            average: Int((Double(readings.map(\.glucoseValue).reduce(0, +)) / Double(readings.count)).rounded())
        )
    }

    /// Whole percent, but never 0 for something that happened.
    static func percent(_ value: Double) -> Int {
        value > 0 ? max(1, Int(value.rounded())) : 0
    }

    private static func episodes(_ readings: [SensorGlucose], isWorse: (Int, Int) -> Bool) -> [Episode] {
        var runs: [[SensorGlucose]] = []
        for reading in readings {
            if let last = runs.last?.last, reading.timestamp.timeIntervalSince(last.timestamp) < separation {
                runs[runs.count - 1].append(reading)
            } else {
                runs.append([reading])
            }
        }
        return runs.compactMap { run in
            guard let first = run.first else { return nil }
            let extreme = run.dropFirst().reduce(first) { isWorse($1.glucoseValue, $0.glucoseValue) ? $1 : $0 }
            return Episode(start: first.timestamp, extreme: extreme.glucoseValue, extremeAt: extreme.timestamp)
        }
    }

    // MARK: - Sentence

    /// "96% in range. No lows. One rise above 180, after breakfast, up to 203."
    /// Says what came before a rise, never that it caused it.
    func sentence(meals: [MealEntry], glucoseUnit: GlucoseUnit, calendar: Calendar = .current) -> String {
        var parts = ["\(inRangePercent)% in range."]
        func value(_ mgdL: Int) -> String { mgdL.asGlucose(glucoseUnit: glucoseUnit) }

        if let lowest = lows.min(by: { $0.extreme < $1.extreme }) {
            let at = "\(value(lowest.extreme)) at \(lowest.extremeAt.toLocalTime())"
            parts.append(lows.count == 1 ? "One low, down to \(at)." : "\(lows.count) lows, the lowest \(at).")
        } else {
            parts.append("No lows.")
        }

        if let highest = highs.max(by: { $0.extreme < $1.extreme }) {
            let limit = value(limits.high)
            if highs.count > 1 {
                parts.append("\(highs.count) rises above \(limit), the highest \(value(highest.extreme)) at \(highest.extremeAt.toLocalTime()).")
            } else if let meal = Self.meal(before: highest.start, in: meals) {
                parts.append("One rise above \(limit), \(after(meal, calendar: calendar)), up to \(value(highest.extreme)).")
            } else {
                parts.append("One rise above \(limit), up to \(value(highest.extreme)) at \(highest.extremeAt.toLocalTime()).")
            }
        } else {
            parts.append("Nothing above \(value(limits.high)).")
        }

        if missing >= Self.notableGap {
            let hours = Int((missing / 3600).rounded())
            parts.append("No readings for about \(hours) \(hours == 1 ? "hour" : "hours").")
        }
        return parts.joined(separator: " ")
    }

    private static func meal(before start: Date, in meals: [MealEntry]) -> MealEntry? {
        meals
            .filter { $0.timestamp <= start && start.timeIntervalSince($0.timestamp) <= mealLookback }
            .max { $0.timestamp < $1.timestamp }
    }

    /// A small bite at ten is not breakfast, and neither is the juice for a low, so they
    /// get their time instead of a name.
    private func after(_ meal: MealEntry, calendar: Calendar) -> String {
        let clock = "after eating at \(meal.timestamp.toLocalTime())"
        let followsLow = lows.contains { (0 ... Self.separation * 2).contains(meal.timestamp.timeIntervalSince($0.start)) }
        guard !followsLow, meal.carbsGrams.map({ $0 >= 20 }) ?? false else { return clock }
        switch calendar.component(.hour, from: meal.timestamp) {
        case 5 ..< 11: return "after breakfast"
        case 11 ..< 15: return "after lunch"
        case 17 ..< 22: return "after dinner"
        default: return clock
        }
    }
}

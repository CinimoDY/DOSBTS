//
//  HypoRecap.swift
//  DOSBTS
//
//  What past lows were treated with, and how long recovery took. Describes
//  logged history only; it never suggests a food or an amount.
//
//  Recovery = minutes from eating until glucose is back at or above the low
//  limit AND stays there for `holdMinutes` (the usual end-of-hypo rule, so a
//  single bouncing reading does not count). A sensor gap longer than
//  `maxGapMinutes` before that point makes the recovery unknown, not guessed.
//

import Foundation

// MARK: - HypoTreatment

/// One logged hypo treatment, as its meal entry stands today.
struct HypoTreatment: Equatable {
    let eatenAt: Date
    let food: String
    let grams: Double?
}

// MARK: - HypoLow

/// One low with every treatment logged for it.
struct HypoLow: Equatable {
    enum Outcome: Equatable {
        /// Capped at `HypoRecap.maxRecoveryMinutes`, which then means "that long or longer".
        case recovered(minutes: Double)
        /// A sensor gap hides the recovery.
        case noData
        /// Treated early; glucose never went below the limit.
        case neverLow
        /// Too recent to tell.
        case ongoing
    }

    let start: Date
    let outcome: Outcome
    let treatments: [HypoTreatment]

    var recoveryMinutes: Double? {
        if case .recovered(let minutes) = outcome { return minutes }
        return nil
    }

    /// Foods eaten together at the start count as one treatment.
    var firstTreatment: [HypoTreatment] {
        treatments.filter { minutesIn($0) < HypoRecap.sameTreatmentMinutes }
    }

    /// Something more was eaten while still low.
    var wasTreatedAgain: Bool {
        guard let recoveryMinutes else { return false }
        return treatments.contains { minutesIn($0) >= HypoRecap.sameTreatmentMinutes && minutesIn($0) < recoveryMinutes }
    }

    private func minutesIn(_ treatment: HypoTreatment) -> Double {
        treatment.eatenAt.timeIntervalSince(start) / 60
    }
}

// MARK: - HypoRecap

struct HypoRecap: Equatable {
    // MARK: Lifecycle

    init(lows: [HypoLow], since: Date) {
        let period = lows.filter { $0.start >= since }
        let counted = period.filter { $0.outcome != .neverLow && $0.outcome != .ongoing }
        let recoveries = counted.compactMap(\.recoveryMinutes)

        lowCount = counted.count
        recoveryCount = recoveries.count
        medianRecoveryMinutes = Self.gatedMedian(recoveries)
        treatedAgainCount = counted.filter(\.wasTreatedAgain).count
        neverLowCount = period.filter { $0.outcome == .neverLow }.count
        ongoingCount = period.filter { $0.outcome == .ongoing }.count
        foods = Self.foods(in: counted)
    }

    // MARK: Internal

    struct Food: Equatable, Identifiable {
        let name: String
        let timesUsed: Int
        let typicalGrams: Double?
        let medianRecoveryMinutes: Double?
        /// Lows with a known recovery where this food was eaten first.
        let recoveryCount: Int

        var id: String { name }
    }

    static let maxGapMinutes: Double = 15
    static let holdMinutes: Double = 15
    static let maxRecoveryMinutes: Double = 120
    /// The shortest recheck wait in Settings.
    static let sameTreatmentMinutes: Double = 10
    static let minSampleSize = 3

    let lowCount: Int
    let recoveryCount: Int
    let medianRecoveryMinutes: Double?
    let treatedAgainCount: Int
    let neverLowCount: Int
    let ongoingCount: Int
    let foods: [Food]

    var noDataCount: Int { lowCount - recoveryCount }

    /// Groups treatments into lows. `readings` returns the readings of an
    /// interval in time order; it is asked once per low.
    static func lows(
        from treatments: [HypoTreatment],
        now: Date,
        lowLimit: (Date) -> Int,
        readings: (DateInterval) throws -> [SensorGlucose]
    ) rethrows -> [HypoLow] {
        var lows: [HypoLow] = []
        var remaining = treatments.sorted { $0.eatenAt < $1.eatenAt }[...]

        while let start = remaining.first?.eatenAt {
            let window = DateInterval(
                start: start.addingTimeInterval(-maxGapMinutes * 60),
                end: start.addingTimeInterval((maxRecoveryMinutes + holdMinutes + maxGapMinutes) * 60)
            )
            let limit = lowLimit(start)
            let values = try readings(window)
            let outcome = outcome(start: start, lowLimit: limit, readings: values, now: now)

            let lowMinutes: Double
            switch outcome {
            case .recovered(let minutes): lowMinutes = minutes + holdMinutes
            case .neverLow: lowMinutes = holdMinutes
            case .noData, .ongoing:
                // Recovery is unknown, but the low is over once the sensor shows it.
                lowMinutes = firstHoldEnd(start: start, lowLimit: limit, readings: values) ?? maxRecoveryMinutes
            }
            let end = start.addingTimeInterval(lowMinutes * 60)
            let members = remaining.prefix { $0.eatenAt < end }

            lows.append(HypoLow(start: start, outcome: outcome, treatments: Array(members)))
            remaining = remaining.dropFirst(members.count)
        }

        return lows
    }

    // MARK: Private

    /// Minutes until the first `holdMinutes` at or above the limit are complete, gaps skipped.
    private static func firstHoldEnd(start: Date, lowLimit: Int, readings: [SensorGlucose]) -> Double? {
        var previous = start
        var backSince: Date?

        for reading in readings where reading.timestamp >= start {
            let time = reading.timestamp
            if reading.glucoseValue < lowLimit || time.timeIntervalSince(previous) > maxGapMinutes * 60 {
                backSince = nil
            }
            previous = time
            guard reading.glucoseValue >= lowLimit else { continue }

            let since = backSince ?? time
            backSince = since
            if time.timeIntervalSince(since) >= holdMinutes * 60 {
                return (since.timeIntervalSince(start) / 60) + holdMinutes
            }
        }

        return nil
    }

    private static func outcome(start: Date, lowLimit: Int, readings: [SensorGlucose], now: Date) -> HypoLow.Outcome {
        var wasLow = readings.contains { $0.timestamp < start && $0.glucoseValue < lowLimit }
        var previous = start
        var backSince: Date?

        for reading in readings where reading.timestamp >= start {
            let time = reading.timestamp
            guard time.timeIntervalSince(previous) <= maxGapMinutes * 60 else { return .noData }
            previous = time

            if reading.glucoseValue < lowLimit {
                wasLow = true
                backSince = nil
                if time.timeIntervalSince(start) >= maxRecoveryMinutes * 60 {
                    return .recovered(minutes: maxRecoveryMinutes)
                }
            } else {
                let since = backSince ?? time
                backSince = since
                if time.timeIntervalSince(since) >= holdMinutes * 60 {
                    guard wasLow else { return .neverLow }
                    return .recovered(minutes: min(since.timeIntervalSince(start) / 60, maxRecoveryMinutes))
                }
            }
        }

        return now.timeIntervalSince(previous) <= maxGapMinutes * 60 ? .ongoing : .noData
    }

    /// A low's recovery counts for the food eaten first, also when a second
    /// treatment followed; leaving those lows out would make a food look faster.
    private static func foods(in lows: [HypoLow]) -> [Food] {
        let uses = Dictionary(grouping: lows.flatMap(\.treatments)) { key($0.food) }
        var recoveries: [String: [Double]] = [:]
        for low in lows {
            guard let minutes = low.recoveryMinutes else { continue }
            for food in Set(low.firstTreatment.map { key($0.food) }) {
                recoveries[food, default: []].append(minutes)
            }
        }

        return uses.map { key, treatments in
            Food(
                name: key,
                timesUsed: treatments.count,
                typicalGrams: gatedMedian(treatments.compactMap(\.grams)),
                medianRecoveryMinutes: gatedMedian(recoveries[key] ?? []),
                recoveryCount: recoveries[key]?.count ?? 0
            )
        }
        .sorted { ($1.timesUsed, $0.name) < ($0.timesUsed, $1.name) }
    }

    private static func key(_ food: String) -> String {
        let name = food.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return name.isEmpty ? "MEAL" : name
    }

    private static func gatedMedian(_ values: [Double]) -> Double? {
        values.count >= minSampleSize ? RatioEstimator.median(values) : nil
    }
}

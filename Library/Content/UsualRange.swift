//
//  UsualRange.swift
//  DOSBTS
//
//  The optional band behind the main chart: where this person's glucose usually
//  sits at that time of day (the middle half, p25–p75, of the last 30 days).
//
//  It describes days that have already happened. It never reaches past the newest
//  reading, so it cannot be read as a forecast, and it is not dosing advice.
//

import Foundation

// MARK: - UsualRangeEvidence

struct UsualRangeEvidence: Equatable {
    static let lookbackDays = 30
    /// Below this many distinct days, an hour is a coincidence, not a habit.
    static let minDays = 5
    /// One new hour barely moves a 30-day percentile, so coming back to the app
    /// within this time does not read the period again.
    static let maxAge: TimeInterval = 60 * 60

    /// 24 entries, hour 0...23 (`ClinicReportBuilder.hourlyPatterns`).
    let hourly: [HourlyPattern]
    let loadedAt: Date
    /// The hours are clock hours of this zone.
    var timeZoneID = TimeZone.autoupdatingCurrent.identifier

    /// The hours with enough days behind them to be drawn.
    var usableHours: [Int: (low: Int, high: Int)] {
        var usable: [Int: (low: Int, high: Int)] = [:]
        for row in hourly where row.days >= Self.minDays {
            if let low = row.p25, let high = row.p75 { usable[row.hour] = (low, high) }
        }
        return usable
    }

    func isStale(now: Date = Date()) -> Bool {
        now.timeIntervalSince(loadedAt) >= Self.maxAge || timeZoneID != TimeZone.autoupdatingCurrent.identifier
    }
}

// MARK: - UsualRangePoint

/// One sample of the band, in the display unit.
struct UsualRangePoint: Equatable, Identifiable {
    let time: Date
    let low: Double
    let high: Double
    /// Hours without enough days break the band into separate runs; the chart must
    /// not join them across the gap.
    let run: Int

    var id: Date { time }
}

// MARK: - UsualRangeBuilder

enum UsualRangeBuilder {
    /// The band between `start` and `end` (the first and newest reading).
    ///
    /// Each hour's range sits at the middle of that hour and the edge runs straight
    /// between them. Hours are walked one real hour at a time and named by the
    /// calendar, which carries the band across midnight and a clock change.
    /// `ceiling` is the value the chart's y axis reaches on its own: the band is cut
    /// there so it can never rescale the glucose line.
    static func build(
        evidence: UsualRangeEvidence,
        from start: Date,
        to end: Date,
        glucoseUnit: GlucoseUnit,
        ceiling: Double,
        calendar: Calendar = .current
    ) -> [UsualRangePoint] {
        let usable = evidence.usableHours
        guard start < end, !usable.isEmpty,
              let firstHour = calendar.dateInterval(of: .hour, for: start)?.start
        else { return [] }

        let hour: TimeInterval = 60 * 60
        var runs: [[Sample]] = []
        var current: [Sample] = []

        // One hour beyond each end, so both edges have something to run towards.
        var hourStart = firstHour.addingTimeInterval(-hour)
        while hourStart < end.addingTimeInterval(hour) {
            if let range = usable[calendar.component(.hour, from: hourStart)] {
                let low = min(display(range.low, glucoseUnit), ceiling)
                let high = min(display(range.high, glucoseUnit), ceiling)
                // A run starts and ends flat at the hour's own edge.
                if current.isEmpty { current.append(Sample(time: hourStart, low: low, high: high)) }
                current.append(Sample(time: hourStart.addingTimeInterval(hour / 2), low: low, high: high))
            } else if let last = current.last {
                current.append(Sample(time: hourStart, low: last.low, high: last.high))
                runs.append(current)
                current = []
            }
            hourStart = hourStart.addingTimeInterval(hour)
        }
        if !current.isEmpty { runs.append(current) }

        return runs.enumerated().flatMap { index, samples in
            clip(samples, from: start, to: end).map {
                UsualRangePoint(time: $0.time, low: $0.low, high: $0.high, run: index)
            }
        }
    }

    /// What VoiceOver says for the band, read off its newest point.
    static func accessibilityLabel(for points: [UsualRangePoint], glucoseUnit: GlucoseUnit) -> String? {
        guard let last = points.last else { return nil }
        let formatter = glucoseUnit == .mmolL ? GlucoseFormatters.mmolLFormatter : GlucoseFormatters.mgdLFormatter
        guard let low = formatter.string(from: last.low as NSNumber),
              let high = formatter.string(from: last.high as NSNumber)
        else { return nil }
        return "Shaded band: your usual range over the last \(UsualRangeEvidence.lookbackDays) days. "
            + "Around \(last.time.toLocalTime()), \(low) to \(high) \(glucoseUnit.localizedDescription)."
    }

    // MARK: Private

    private struct Sample {
        let time: Date
        let low: Double
        let high: Double
    }

    /// The part of a run inside `start...end`, with exact values at the cuts.
    private static func clip(_ samples: [Sample], from start: Date, to end: Date) -> [Sample] {
        guard let first = samples.first, let last = samples.last else { return [] }
        let from = max(start, first.time)
        let to = min(end, last.time)
        guard from < to else { return [] }
        return [interpolate(samples, at: from)]
            + samples.filter { $0.time > from && $0.time < to }
            + [interpolate(samples, at: to)]
    }

    /// Only called inside the run's own span.
    private static func interpolate(_ samples: [Sample], at time: Date) -> Sample {
        guard let next = samples.firstIndex(where: { $0.time >= time }), next > 0 else { return samples[0] }
        let a = samples[next - 1], b = samples[next]
        let t = time.timeIntervalSince(a.time) / b.time.timeIntervalSince(a.time)
        return Sample(time: time, low: a.low + (b.low - a.low) * t, high: a.high + (b.high - a.high) * t)
    }

    private static func display(_ mgdl: Int, _ unit: GlucoseUnit) -> Double {
        unit == .mmolL ? mgdl.toMmolL() : mgdl.toDouble()
    }
}

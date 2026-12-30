//
//  LowSoonView.swift
//  DOSBTS
//

import Charts
import SwiftUI

/// The upper part of the low prompt while glucose is still above the low limit:
/// how long it may take, and the line that says so.
struct LowSoonView: View {
    static let shownPast: TimeInterval = 30 * 60

    let glucose: SensorGlucose
    let readings: [SensorGlucose]
    let alarmLow: Int
    let alarmHigh: Int
    let glucoseUnit: GlucoseUnit
    var showsChart = true

    var body: some View {
        VStack(alignment: .leading, spacing: DOSSpacing.md) {
            TimelineView(.periodic(from: glucose.timestamp, by: 10)) { timeline in
                Text(verbatim: Self.headline(
                    limit: alarmLow.asGlucose(glucoseUnit: glucoseUnit), minutes: minutes,
                    age: max(0, max(timeline.date, Date()).timeIntervalSince(glucose.timestamp))
                ))
                .font(DOSTypography.mono(size: 22, weight: .bold))
                .foregroundStyle(AmberTheme.amber)
                .fixedSize(horizontal: false, vertical: true)
            }

            HStack(alignment: .firstTextBaseline, spacing: DOSSpacing.sm) {
                Group {
                    Text(verbatim: glucose.glucoseValue.asGlucose(glucoseUnit: glucoseUnit))
                        .font(DOSTypography.glucoseHero)
                    Text(verbatim: glucose.trend.description)
                        .font(DOSTypography.mono(size: 26, weight: .bold))
                }
                .foregroundStyle(AmberTheme.glucoseColor(forValue: glucose.glucoseValue, low: alarmLow, high: alarmHigh))
                VStack(alignment: .leading, spacing: 0) {
                    if let change = glucose.minuteChange {
                        Text(verbatim: change.asMinuteChange(glucoseUnit: glucoseUnit))
                    }
                    Text(verbatim: glucoseUnit.localizedDescription)
                }
                .font(DOSTypography.caption)
                .foregroundStyle(AmberTheme.amberSoft)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)

            if showsChart {
                chart
                    .frame(minHeight: 100, maxHeight: 230)
                    // The headline says it in words.
                    .accessibilityHidden(true)
                if minutes != nil {
                    Text("The dashed line goes on as fast as your last readings. It is a guess.")
                        .font(DOSTypography.caption)
                        .foregroundStyle(AmberTheme.amberSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Private

    private var minutes: Double? {
        smoothedMinuteChange(of: readings).flatMap { minutesUntilLow(from: glucose.glucoseValue, minuteChange: $0, alarmLow: alarmLow) }
    }

    /// Counts from now, not from the reading, and stops guessing when that is too old.
    static func headline(limit: String, minutes: Double?, age: TimeInterval) -> String {
        let old = Int(age / 60)
        let isOver = minutes.map { $0 * 60 <= age } ?? false
        if old >= GlucoseStaleness.staleThresholdMinutes {
            return "The last reading is \(old) minutes old." + (isOver ? " You may be below \(limit) by now." : "")
        }
        // The fall can slow down while the prompt is open.
        guard let minutes else { return "You are close to your low limit of \(limit)." }
        let left = Int((minutes - age / 60).rounded())
        guard left > 0 else { return "You may be below \(limit) any minute now." }
        return "You may be below \(limit) in about \(left) \(left == 1 ? "minute" : "minutes")."
    }

    private func converted(_ mgdL: Int) -> Double {
        glucoseUnit == .mmolL ? mgdL.toMmolL() : mgdL.toDouble()
    }

    private var chart: some View {
        let start = glucose.timestamp.addingTimeInterval(-Self.shownPast)
        let points = readings
            .filter { $0.timestamp >= start && $0.timestamp <= glucose.timestamp }
            .map { $0.toDatapoint(glucoseUnit: glucoseUnit, alarmLow: alarmLow, alarmHigh: alarmHigh) }
        let low = converted(alarmLow)
        let current = converted(glucose.glucoseValue)
        let top = max(points.map(\.value).max() ?? current, current)
        let margin = converted(10)
        let bottom = min(points.map(\.value).min() ?? low, low - margin * 0.5)
        let crossing = minutes.map { glucose.timestamp.addingTimeInterval($0 * 60) }

        return Chart {
            if let crossing {
                RectangleMark(xStart: .value("Now", glucose.timestamp), xEnd: .value("Low", crossing))
                    .foregroundStyle(AmberTheme.cardBackground)
            }
            RuleMark(y: .value("Low limit", low))
                .foregroundStyle(AmberTheme.cgaRed)
                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                .annotation(position: .bottom, alignment: .trailing, spacing: 2) {
                    Text(verbatim: alarmLow.asGlucose(glucoseUnit: glucoseUnit))
                        .font(DOSTypography.caption)
                        .foregroundStyle(AmberTheme.cgaRed)
                }
            ForEach(segmentGlucoseSeries(points)) { segment in
                ForEach(segment.points) { point in
                    LineMark(x: .value("Time", point.time), y: .value("Glucose", point.value), series: .value("Run", segment.id))
                        .foregroundStyle(segment.level.color)
                        .lineStyle(StrokeStyle(lineWidth: 3))
                }
            }
            if let crossing {
                ForEach([true, false], id: \.self) { isNow in
                    LineMark(x: .value("Time", isNow ? glucose.timestamp : crossing), y: .value("Glucose", isNow ? current : low), series: .value("Run", "ahead"))
                        .foregroundStyle(AmberTheme.amber)
                        .lineStyle(StrokeStyle(lineWidth: 3, dash: [5, 4]))
                }
                PointMark(x: .value("Time", crossing), y: .value("Glucose", low))
                    .symbol(.cross)
                    .symbolSize(100)
                    .foregroundStyle(AmberTheme.cgaRed)
            }
            PointMark(x: .value("Time", glucose.timestamp), y: .value("Glucose", current))
                .symbol(.square)
                .symbolSize(80)
                .foregroundStyle(AmberTheme.amberLight)
        }
        .chartXScale(domain: start ... glucose.timestamp.addingTimeInterval(22 * 60))
        .chartYScale(domain: (bottom - margin) ... (top + margin))
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: [start, glucose.timestamp]) { value in
                AxisValueLabel(anchor: value.index == 0 ? .topLeading : .top) {
                    Text(verbatim: (value.as(Date.self) ?? start).toLocalTime())
                        .font(DOSTypography.caption)
                        .foregroundStyle(AmberTheme.amberSoft)
                }
            }
        }
    }
}

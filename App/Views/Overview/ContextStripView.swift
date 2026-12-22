//
//  ContextStripView.swift
//  DOSBTS
//
//  Sleep, exercise and heart rate under the glucose curve, on the same time axis (DMNC-1888).
//

import SwiftUI

struct ContextStripView: View {
    let sleep: [DateInterval]
    let exercise: [ExerciseEntry]
    /// Hourly averages. Empty when the overlay is off.
    let heartRate: [(Date, Double)]
    let axis: ChartTimeAxis

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(sleep, id: \.start) { span in
                if let x = xRange(span.start, span.end) { sleepLine(span, x) }
            }
            ForEach(exercise) { entry in
                if let x = xRange(entry.startTime, entry.endTime) { exerciseBlock(entry, x) }
            }
            if !heartRate.isEmpty { heartRateLine }
        }
        .frame(width: axis.totalWidth, height: ChartLaneBudget.contextStrip, alignment: .topLeading)
    }

    // MARK: Private

    private static let lineY: CGFloat = 13
    private static let zWidth: CGFloat = 24
    private static let heartTop: CGFloat = 16
    private static let heartHeight: CGFloat = 9
    /// Fixed, so two days compare. Beyond it the line stays at the edge.
    private static let heartScale: ClosedRange<Double> = 40...160
    /// The averages are hourly: a longer step is missing data, not a line.
    private static let maxHeartGap: TimeInterval = 90 * 60

    /// nil outside the visible time. Short entries stay visible.
    private func xRange(_ start: Date, _ end: Date) -> ClosedRange<CGFloat>? {
        guard start < axis.timeRange.upperBound, end > axis.timeRange.lowerBound else { return nil }
        let left = min(max(0, axis.x(for: start)), axis.plotWidth - 3)
        return left...max(left + 3, min(axis.plotWidth, axis.x(for: end)))
    }

    private func sleepLine(_ span: DateInterval, _ x: ClosedRange<CGFloat>) -> some View {
        let width = x.upperBound - x.lowerBound
        return ZStack(alignment: .topLeading) {
            Rectangle()
                .frame(width: width, height: 2)
                .offset(y: Self.lineY)
            if width >= Self.zWidth {
                HStack(alignment: .lastTextBaseline, spacing: 1) {
                    Text(verbatim: "z").font(DOSTypography.mono(size: 7, weight: .bold))
                    Text(verbatim: "z").font(DOSTypography.mono(size: 9, weight: .bold))
                    Text(verbatim: "Z").font(DOSTypography.mono(size: 11, weight: .bold))
                }
                .fixedSize()
                .frame(width: width, height: Self.lineY - 1, alignment: .bottom)
            }
        }
        .foregroundStyle(AmberTheme.amberSoft)
        .offset(x: x.lowerBound)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Asleep, \(span.start.toLocalTime()) to \(span.end.toLocalTime())")
    }

    private func exerciseBlock(_ entry: ExerciseEntry, _ x: ClosedRange<CGFloat>) -> some View {
        Rectangle()
            .fill(EventMarkerType.exercise.color)
            .frame(width: x.upperBound - x.lowerBound, height: 10)
            .overlay(alignment: .leading) {
                EventIcon(.exercise, size: 10)
                    .foregroundStyle(EventMarkerType.exercise.color)
                    .fixedSize()
                    // Beside the block, or before it at the right edge.
                    .offset(x: x.upperBound + 14 < axis.plotWidth ? x.upperBound - x.lowerBound + 3 : -14)
            }
            .offset(x: x.lowerBound, y: Self.lineY + 2 - 10)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(entry.activityType), \(Int(entry.durationMinutes)) minutes, \(entry.startTime.toLocalTime())")
    }

    private var heartRateLine: some View {
        ZStack(alignment: .topLeading) {
            Path { path in
                var previous: Date?
                for (time, bpm) in heartRate where axis.timeRange.contains(time) {
                    let clamped = min(max(bpm, Self.heartScale.lowerBound), Self.heartScale.upperBound)
                    let share = (clamped - Self.heartScale.lowerBound) / (Self.heartScale.upperBound - Self.heartScale.lowerBound)
                    let point = CGPoint(x: axis.x(for: time), y: Self.heartTop + Self.heartHeight * (1 - share))
                    if let previous, time.timeIntervalSince(previous) <= Self.maxHeartGap {
                        path.addLine(to: point)
                    } else {
                        // A dot, so an hour without neighbours is there too.
                        path.move(to: CGPoint(x: point.x - 1.5, y: point.y))
                        path.addLine(to: point)
                    }
                    previous = time
                }
            }
            .stroke(AmberTheme.cgaMagenta, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))

            Text(verbatim: "HR")
                .font(DOSTypography.mono(size: 9, weight: .medium))
                .foregroundStyle(AmberTheme.cgaMagenta)
                .offset(x: axis.plotWidth + 6, y: Self.heartTop - 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Heart rate, hourly averages")
    }
}

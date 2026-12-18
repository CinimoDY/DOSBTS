//
//  LabOverlayMarks.swift
//  DOSBTS
//
//  The one switch every Chart Lab overlay goes through. Keep it exhaustive:
//  the compiler is what tells a later worker that a new case needs marks.
//  Nothing drawn here is dosing advice.
//

import Charts
import SwiftUI

enum LabOverlayMarks {
    private enum Config {
        /// The stage lane's tallest cell, as a fraction of the y domain.
        static let stageLaneHeight: Double = 0.06
    }

    @ChartContentBuilder
    static func marks(for overlay: ChartLabOverlay, series: LabChartSeries, yMax: Double) -> some ChartContent {
        switch overlay {
        case .nightContext:
            nightContext(series: series, yMax: yMax)
        }
    }

    // MARK: - P1 — night context (DMNC-1506)

    /// What the night adds UNDER the trace: the sleep band with its awake gaps
    /// carved out, the carried-in meal-response ribbons, the midnight rule, and
    /// the night's first low.
    ///
    /// Heart rate is deliberately NOT here — `LabChartView` already draws it,
    /// gated by `series.showsHeartRate`, which the window path forces on. Two
    /// draws would mean two lines.
    ///
    /// No glow anywhere: shadows inside a `Chart{}` are a documented
    /// performance trap.
    @ChartContentBuilder
    private static func nightContext(series: LabChartSeries, yMax: Double) -> some ChartContent {
        let context = series.nightContext

        // Time asleep, as a wash the trace reads through.
        if let band = context.sleepBand {
            RectangleMark(
                xStart: .value("Asleep", band.start),
                xEnd: .value("Wake", band.end),
                yStart: .value("Bottom", 0),
                yEnd: .value("Top", yMax)
            )
            .foregroundStyle(AmberTheme.cgaCyan.opacity(0.05))
        }

        // The sleep-stage lane, drawn IN the chart so it shares the x scale
        // exactly — deepest sleep tallest, anchored to the plot floor.
        ForEach(Array(context.stageCells.enumerated()), id: \.offset) { _, cell in
            RectangleMark(
                xStart: .value("Stage start", cell.start),
                xEnd: .value("Stage end", cell.end),
                yStart: .value("Bottom", 0),
                yEnd: .value("Stage depth", yMax * Config.stageLaneHeight * cell.stage.laneWeight)
            )
            .foregroundStyle(AmberTheme.cgaCyan.opacity(cell.stage.laneWeight))
        }

        // Awakenings, carved back out of it.
        ForEach(Array(context.awakeGaps.enumerated()), id: \.offset) { _, gap in
            RectangleMark(
                xStart: .value("Awake", gap.start),
                xEnd: .value("Asleep again", gap.end),
                yStart: .value("Bottom", 0),
                yEnd: .value("Top", yMax)
            )
            .foregroundStyle(AmberTheme.cgaCyan.opacity(0.25))
        }

        // The evening meal's two-hour response, carried across the left edge.
        ForEach(series.mealRibbons) { ribbon in
            RectangleMark(
                xStart: .value("Meal", ribbon.start),
                xEnd: .value("Response end", ribbon.end),
                yStart: .value("Bottom", 0),
                yEnd: .value("Top", yMax)
            )
            .foregroundStyle(AmberTheme.amber.opacity(0.1))
            .annotation(
                position: .top,
                alignment: .leading,
                overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))
            ) {
                Text(ribbon.label)
                    .font(DOSTypography.micro)
                    .foregroundStyle(AmberTheme.amber)
                    .monospacedDigit()
                    .labelHalo()
            }
        }

        // The date boundary no shipping window can show.
        if let midnight = context.midnight {
            RuleMark(x: .value("Midnight", midnight))
                .foregroundStyle(AmberTheme.amberDark)
                .lineStyle(StrokeStyle(lineWidth: 1))
                .annotation(
                    position: .bottom,
                    alignment: .leading,
                    overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))
                ) {
                    Text(verbatim: "00:00")
                        .font(DOSTypography.micro)
                        .foregroundStyle(AmberTheme.amberSoft)
                        .monospacedDigit()
                        .labelHalo()
                }
        }

        // The night's first low, labelled with the value itself.
        if let hypo = context.hypo {
            PointMark(
                x: .value("Time", hypo.time),
                y: .value("Glucose", hypo.value)
            )
            .symbolSize(0)
            .annotation(
                position: .bottom,
                spacing: 10,
                overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))
            ) {
                Text(hypo.label)
                    .font(DOSTypography.micro)
                    .foregroundStyle(AmberTheme.cgaRed)
                    .monospacedDigit()
                    .labelHalo()
            }
        }
    }
}

// MARK: - In-plot label legibility

private extension View {
    /// A scrim behind an in-plot annotation, so a label sitting on top of the
    /// glucose trace stays readable. The prototype does this with
    /// `paint-order: stroke fill` and a black stroke; the basal-bar annotation
    /// in `LabChartView` already does it with a fill. Never a glow — shadows
    /// inside a `Chart{}` are a documented performance trap.
    func labelHalo() -> some View {
        padding(.horizontal, 2.5)
            .background(AmberTheme.scrimHeavy)
    }
}

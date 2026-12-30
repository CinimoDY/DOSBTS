//
//  MealCurveView.swift
//  DOSBTS
//

import Charts
import SwiftUI

/// What the glucose did around one meal: its shape, and the three numbers under it.
struct MealCurveView: View {
    let curve: MealCurve
    let average: PersonalFoodGlycemic?
    let glucoseUnit: GlucoseUnit

    var body: some View {
        VStack(alignment: .leading, spacing: DOSSpacing.sm) {
            chart
                .frame(height: 120)
                // The numbers below say it in words.
                .accessibilityHidden(true)

            VStack(spacing: DOSSpacing.xs) {
                line("Before", value(curve.before))
                line(curve.isInProgress ? "Highest so far" : "Highest in 2 h", value(curve.highest))
                line(curve.isInProgress ? "Change so far" : "Change", curve.change.map(signed) ?? "—")
                if let average {
                    line("Average of \(average.observationCount) times", signed(average.avgDelta))
                }
            }
        }
        .padding(.vertical, DOSSpacing.xs)
    }

    private var chart: some View {
        let values = curve.points
            .numberedRuns(maxGap: RecentGlucose.maxDrawnGap) { $0.time.timeIntervalSinceReferenceDate }
            .map { (run: $0.run, time: $0.element.time, value: glucoseUnit == .mmolL ? $0.element.mgdL.toMmolL() : Double($0.element.mgdL)) }
        return Chart {
            RuleMark(x: .value("Meal", curve.mealTime))
                .foregroundStyle(AmberTheme.amberDark)
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .annotation(position: .topTrailing, spacing: 0) {
                    Text("ate")
                        .font(DOSTypography.microLabel)
                        .foregroundStyle(AmberTheme.amberSoft)
                }
            ForEach(values, id: \.time) { point in
                LineMark(x: .value("Time", point.time), y: .value("Glucose", point.value), series: .value("Run", point.run))
                    .foregroundStyle(AmberTheme.amber)
                    .interpolationMethod(.monotone)
            }
        }
        .chartYScale(domain: 0 ... ChartScale.top(for: values.map(\.value), glucoseUnit: glucoseUnit))
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                AxisGridLine().foregroundStyle(AmberTheme.borderFaint)
                AxisValueLabel().foregroundStyle(AmberTheme.amberSoft).font(DOSTypography.microLabel)
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour)) { _ in
                AxisValueLabel(format: .dateTime.hour().minute()).foregroundStyle(AmberTheme.amberSoft).font(DOSTypography.microLabel)
            }
        }
    }

    private func line(_ label: String, _ value: String) -> some View {
        HStack {
            Text(verbatim: label)
                .foregroundStyle(AmberTheme.amberSoft)
            Spacer()
            Text(verbatim: value)
                .monospacedDigit()
                .foregroundStyle(AmberTheme.amber)
        }
        .font(DOSTypography.bodySmall)
        .accessibilityElement(children: .combine)
    }

    private func value(_ mgdL: Int?) -> String {
        mgdL?.asGlucose(glucoseUnit: glucoseUnit) ?? "—"
    }

    private func signed(_ delta: Int) -> String {
        SweepLapsFormatter.signedDelta(delta, glucoseUnit: glucoseUnit)
    }
}

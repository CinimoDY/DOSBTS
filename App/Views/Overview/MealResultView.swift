//
//  MealResultView.swift
//  DOSBTS
//

import Charts
import SwiftUI

// MARK: - MealPhotoView

/// The user's own photo of a meal, in a plain frame.
struct MealPhotoView: View {
    let image: UIImage
    /// Drawn as big pixels while the photo is still being looked at.
    var isCoarse = false

    var body: some View {
        Color.clear
            .frame(height: 180)
            .overlay {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(isCoarse ? .none : .medium)
                    .scaledToFill()
            }
            .clipped()
            .overlay(Rectangle().stroke(AmberTheme.amberDark, lineWidth: 1))
            .accessibilityElement()
            .accessibilityLabel("Photo of the meal")
            .accessibilityAddTraits(.isImage)
    }

    /// The photo in a few steps from coarse to sharp.
    nonisolated static func steps(of photo: UIImage) -> [UIImage] {
        [12.0, 24, 48].compactMap { width in
            photo.preparingThumbnail(of: CGSize(width: width, height: width * photo.size.height / max(photo.size.width, 1)))
        } + [photo]
    }
}

// MARK: - MealResultView

/// What the glucose did around one meal: its shape, three values, and the result in words.
struct MealResultView: View {
    let meal: MealEntry
    /// nil while it loads.
    let card: MealCard?
    let glucoseUnit: GlucoseUnit

    var body: some View {
        VStack(alignment: .leading, spacing: DOSSpacing.sm) {
            Text(isRunning ? "So far" : "Two hours later").dosHeader()

            if let card {
                if let around = card.around {
                    if let curve = around.curve {
                        shape(curve)
                    }
                    words(MealResult(meal: meal, around: around))
                } else {
                    Text("Could not read the glucose around this meal.")
                }

                if let average = card.pastRises.average {
                    Text(verbatim: "\(card.pastRises.rises.count) earlier times with nothing else close by: \(words(average, isAverage: true)).")
                        .foregroundStyle(AmberTheme.amberSoft)
                }
            } else {
                FiguresLoadingView.inline
            }
        }
        .font(DOSTypography.bodySmall)
        .foregroundStyle(AmberTheme.amber)
        .padding(.vertical, DOSSpacing.xs)
    }

    private var isRunning: Bool {
        Date() < meal.timestamp.addingTimeInterval(ResponseKernel.mealLagSeconds)
    }

    @ViewBuilder
    private func shape(_ curve: MealCurve) -> some View {
        chart(curve)
            .frame(height: 120)
            // The values below say it in words.
            .accessibilityHidden(true)

        HStack(alignment: .top) {
            value("Before", curve.before)
            value(curve.isInProgress ? "Highest so far" : "Highest", curve.highest)
            if !curve.isInProgress {
                value("After 2 h", curve.after)
            }
        }
    }

    @ViewBuilder
    private func words(_ result: MealResult) -> some View {
        switch result {
        case .pending(let end):
            Text(verbatim: "The result comes at \(end.toLocalTime()).")
        case .rise(let rise):
            Text(verbatim: "\(words(rise, isAverage: false)) this time.")
        case .none(let reason):
            Text("No result for this meal.")
            Text(verbatim: reason).foregroundStyle(AmberTheme.amberSoft)
        }
    }

    /// From the value before the meal up to the highest one.
    private func words(_ rise: Int, isAverage: Bool) -> String {
        guard rise > 0 else { return isAverage ? "no rise on average" : "No rise" }
        let amount = rise.asGlucose(glucoseUnit: glucoseUnit, withUnit: true)
        return isAverage ? "up \(amount) on average" : "Up \(amount)"
    }

    private func value(_ label: String, _ mgdL: Int?) -> some View {
        VStack(alignment: .leading, spacing: DOSSpacing.xxs) {
            Text(verbatim: label)
                .font(DOSTypography.caption)
                .foregroundStyle(AmberTheme.amberSoft)
            Text(verbatim: mgdL?.asGlucose(glucoseUnit: glucoseUnit) ?? "—")
                .font(DOSTypography.bodyLarge)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func chart(_ curve: MealCurve) -> some View {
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
}

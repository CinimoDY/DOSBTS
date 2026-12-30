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

    @State private var showsExplanation = false

    var body: some View {
        VStack(alignment: .leading, spacing: DOSSpacing.sm) {
            Text(isRunning ? "So far" : "Two hours later").dosHeader()

            if let card {
                if let around = card.around {
                    if let curve = around.curve {
                        shape(curve)
                    }
                    words(MealResult(meal: meal, around: around), usual: card.usualRise)
                } else {
                    Text("Could not read the glucose around this meal.")
                }

                if let average = card.pastRises.average {
                    Text(verbatim: "\(card.pastRises.rises.count) earlier times with nothing else close by: \(words(average, isAverage: true)).")
                        .foregroundStyle(AmberTheme.amberSoft)
                }

                explanation(card.usualRise)

                if let around = card.around {
                    factors(around.factors)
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
    private func words(_ result: MealResult, usual: UsualRise?) -> some View {
        switch result {
        case .pending(let end):
            Text(verbatim: "The result comes at \(end.toLocalTime()).")
        case .rise(let rise):
            if rise > 0, let usual {
                Text(verbatim: "\(word(usual.size(of: rise, glucoseUnit: glucoseUnit))): up \(amount(rise)).")
            } else {
                Text(verbatim: "\(words(rise, isAverage: false)) this time.")
            }
        case .none(let reason):
            Text("No result for this meal.")
            Text(verbatim: reason).foregroundStyle(AmberTheme.amberSoft)
        }
    }

    /// From the value before the meal up to the highest one.
    private func words(_ rise: Int, isAverage: Bool) -> String {
        guard rise > 0 else { return isAverage ? "no rise on average" : "No rise" }
        return isAverage ? "up \(amount(rise)) on average" : "Up \(amount(rise))"
    }

    private func amount(_ mgdL: Int) -> String {
        mgdL.asGlucose(glucoseUnit: glucoseUnit, withUnit: true)
    }

    private func word(_ size: UsualRise.Size) -> String {
        switch size {
        case .small: return "Small rise for you"
        case .usual: return "Usual rise for you"
        case .big: return "Big rise for you"
        }
    }

    /// Opens in place: a sheet over this sheet would be unreliable.
    @ViewBuilder
    private func explanation(_ usual: UsualRise?) -> some View {
        Button { showsExplanation.toggle() } label: {
            HStack(spacing: DOSSpacing.xs) {
                Text("How this is measured")
                Image(systemName: showsExplanation ? "chevron.up" : "chevron.down")
                    .accessibilityHidden(true)
            }
            .font(DOSTypography.caption)
            .foregroundStyle(AmberTheme.amberSoft)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(showsExplanation ? "Open" : "Closed")

        if showsExplanation {
            VStack(alignment: .leading, spacing: DOSSpacing.sm) {
                Text("The rise goes from the last reading before the meal to the highest one in the 2 hours after it.")
                if let usual {
                    Text(verbatim: "Small, usual and big compare it with \(usual.mealCount) meals of any size from the 30 days before, with nothing else close by. After half of them glucose rose by \(usual.low.asGlucose(glucoseUnit: glucoseUnit)) to \(amount(usual.high)). Usual is what you are used to, not a target.")
                } else {
                    Text(verbatim: "With \(UsualRise.needed) meals in the 30 days before that had nothing else close by, the card also says if a rise is small or big for you.")
                }
                Text(verbatim: "There is no result if you ate something else or took correction insulin within 2 hours of the meal, took meal insulin more than \(Int(MealConfounders.lateBolus / 60)) minutes after it, were active in the 2 hours after it, or if readings are missing.")
                Text("Stress, illness and sleep play a part too. Don't use this to decide on a dose.")
            }
            .font(DOSTypography.caption)
            .foregroundStyle(AmberTheme.amberSoft)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func factors(_ factors: [DayLogEntry]) -> some View {
        Text("2 hours before and after").dosHeader()
            .padding(.top, DOSSpacing.sm)
        if factors.isEmpty {
            Text("Nothing else logged.").foregroundStyle(AmberTheme.amberSoft)
        }
        ForEach(factors) { factor in
            factorRow(factor)
        }
    }

    private func distance(_ time: Date) -> String {
        MealConfounders.distance(from: meal.timestamp, to: time)
    }

    @ViewBuilder
    private func factorRow(_ factor: DayLogEntry) -> some View {
        switch factor {
        case .insulin(let dose):
            let type = dose.type.markerType
            DayLogRow(time: dose.starts, title: dose.type.localizedDescription, detail: distance(dose.starts), value: "\(dose.units.asInsulin())U") {
                EventIcon(type, size: 13).foregroundStyle(type.color)
            }
        case .meal(let other):
            DayLogRow(
                time: other.timestamp,
                title: other.mealDescription.isEmpty ? "Meal" : other.mealDescription,
                detail: distance(other.timestamp),
                value: other.carbsGrams.map { "\(Int($0.rounded()))g" } ?? "?g"
            ) {
                EventIcon(.meal, size: 13).foregroundStyle(EventMarkerType.meal.color)
            }
        case .exercise(let exercise):
            DayLogRow(
                time: exercise.startTime,
                title: exercise.activityType,
                // From its end when it was over before the meal.
                detail: exercise.endTime < meal.timestamp ? "ended \(distance(exercise.endTime))" : distance(exercise.startTime),
                value: "\(Int(exercise.durationMinutes)) min",
                symbol: EventMarkerType.exercise.icon,
                symbolColor: EventMarkerType.exercise.color
            )
        case .note, .bloodGlucose:
            EmptyView()
        }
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

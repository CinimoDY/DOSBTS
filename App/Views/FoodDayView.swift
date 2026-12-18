//
//  FoodDayView.swift
//  DOSBTSApp
//

import SwiftUI

/// The Digest's food day: a row of 5 g blocks per meal, with the 2-hour rise.
struct FoodDayView: View {
    let day: FoodDay
    let glucoseUnit: GlucoseUnit

    /// Static formatters otherwise keep the time zone they were made in.
    static func formatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = format
        return formatter
    }

    static let time = formatter("HH:mm")

    var body: some View {
        VStack(alignment: .leading, spacing: DOSSpacing.md) {
            if day.meals.isEmpty {
                Text("NO MEALS LOGGED")
                    .font(DOSTypography.caption)
                    .foregroundStyle(AmberTheme.amber)
            } else {
                Text("One block = 5 g of carbs.")
                    .font(DOSTypography.caption)
                    .foregroundStyle(AmberTheme.amberSoft)
                ForEach(day.meals) { mealRow($0) }
                Rectangle()
                    .fill(AmberTheme.amberDark)
                    .frame(height: 1)
                total
                VStack(alignment: .leading, spacing: DOSSpacing.xxs) {
                    Text("+N = glucose rise within 2 hours, in \(glucoseUnit.localizedDescription).")
                    if hasSharedRise {
                        Text("* = shared with a meal within 2 hours.")
                    }
                }
                .font(DOSTypography.caption)
                .foregroundStyle(AmberTheme.amberSoft)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Meal

    private func mealRow(_ meal: FoodDay.Meal) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: DOSSpacing.sm) {
            Text(Self.time.string(from: meal.entry.timestamp))
                .font(DOSTypography.caption)
                .foregroundStyle(AmberTheme.amberSoft)
                .fixedSize()

            VStack(alignment: .leading, spacing: DOSSpacing.xs) {
                HStack(alignment: .firstTextBaseline, spacing: DOSSpacing.xs) {
                    Text(verbatim: name(of: meal).uppercased())
                        .font(DOSTypography.mono(size: 13))
                        .foregroundStyle(AmberTheme.amber)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if let carbs = meal.entry.carbsGrams {
                        Text(verbatim: "\(Int(carbs.rounded()))g")
                            .font(DOSTypography.caption)
                            .foregroundStyle(AmberTheme.amber)
                            .fixedSize()
                    }
                    riseLabel(meal)
                        .font(DOSTypography.caption)
                        .fixedSize()
                }
                if meal.entry.carbsGrams == nil {
                    Text("CARBS NOT LOGGED")
                        .font(DOSTypography.caption)
                        .foregroundStyle(AmberTheme.amberSoft)
                } else if meal.blocks > 0 {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 16, maximum: 16), spacing: 4)], alignment: .leading, spacing: 4) {
                        ForEach(0 ..< meal.blocks, id: \.self) { _ in
                            Rectangle()
                                .fill(AmberTheme.amber)
                                .frame(width: 16, height: 16)
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: accessibilityLabel(for: meal)))
    }

    private func riseLabel(_ meal: FoodDay.Meal) -> Text {
        switch meal.rise {
        case .measured(let delta):
            return Text(verbatim: SweepLapsFormatter.signedDelta(delta, glucoseUnit: glucoseUnit) + (meal.sharesRise ? "*" : ""))
                .foregroundStyle(mealImpactDeltaColor(delta: delta))
        case .inProgress:
            return Text("IN PROGRESS").foregroundStyle(AmberTheme.amberSoft)
        case .noReadings:
            return Text("NO READINGS").foregroundStyle(AmberTheme.amberSoft)
        }
    }

    private var hasSharedRise: Bool {
        day.meals.contains {
            if case .measured = $0.rise { return $0.sharesRise }
            return false
        }
    }

    private func name(of meal: FoodDay.Meal) -> String {
        meal.entry.mealDescription.isEmpty ? "Meal" : meal.entry.mealDescription
    }

    private func accessibilityLabel(for meal: FoodDay.Meal) -> String {
        let carbs = meal.entry.carbsGrams.map { "\(Int($0.rounded())) grams of carbs" } ?? "carbs not logged"
        let rise: String
        switch meal.rise {
        case .measured(let delta) where delta > 0:
            rise = "glucose rose \(delta.asGlucose(glucoseUnit: glucoseUnit, withUnit: true)) within 2 hours\(meal.sharesRise ? ", shared with another meal" : "")"
        case .measured:
            rise = "glucose did not rise within 2 hours"
        case .inProgress:
            rise = "2 hours not over yet"
        case .noReadings:
            rise = "not enough glucose readings"
        }
        return "\(Self.time.string(from: meal.entry.timestamp)), \(name(of: meal)), \(carbs), \(rise)"
    }

    // MARK: Total

    private var total: some View {
        VStack(alignment: .leading, spacing: DOSSpacing.sm) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: totalLabel)
                    .font(DOSTypography.mono(size: 15, weight: .bold))
                    .foregroundStyle(AmberTheme.amber)
                Spacer()
                Text(verbatim: day.usualCarbs.map { "YOUR USUAL \(Int($0.rounded()))g" }
                    ?? "YOUR USUAL: \(day.usualDays)/\(FoodDay.usualMinDays) DAYS")
                    .font(DOSTypography.caption)
                    .foregroundStyle(AmberTheme.amberSoft)
            }
            if let logged = day.loggedCarbs, let usual = day.usualCarbs, max(logged, usual) > 0 {
                usualBar(logged: logged, usual: usual)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var totalLabel: String {
        guard let carbs = FoodDay.carbsLabel(day.meals.map(\.entry)) else { return "CARBS NOT LOGGED" }
        let isToday = day.meals.last.map { Calendar.current.isDateInToday($0.entry.timestamp) } ?? false
        return "CARBS \(carbs)\(isToday ? " SO FAR" : "")"
    }

    private func usualBar(logged: Double, usual: Double) -> some View {
        GeometryReader { geo in
            let scale = geo.size.width / (max(logged, usual) * 1.2)
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(AmberTheme.cardBackground)
                    .overlay(alignment: .leading) {
                        Rectangle().fill(AmberTheme.amber).frame(width: logged * scale)
                    }
                    .overlay(Rectangle().stroke(AmberTheme.amberDark, lineWidth: 1))
                    .frame(height: 14)
                Rectangle()
                    .fill(AmberTheme.cgaCyan)
                    .frame(width: 2, height: 26)
                    .offset(x: usual * scale - 1)
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 26)
        .accessibilityHidden(true)
    }
}

//
//  FoodImpactView.swift
//  DOSBTS
//

import SwiftUI

// MARK: - FoodImpactView

struct FoodImpactView: View {
    @EnvironmentObject var store: DirectStore
    @EnvironmentObject var sheets: SheetCoordinator

    var body: some View {
        List {
            Section {
                NavigationLink {
                    LabSweepView()
                } label: {
                    VStack(alignment: .leading, spacing: DOSSpacing.xxs) {
                        Text("MEAL SWEEP")
                            .font(DOSTypography.body)
                            .foregroundStyle(AmberTheme.amber)
                        Text("Your meals laid over each other, all starting at the time you ate.")
                            .font(DOSTypography.caption)
                            .foregroundStyle(AmberTheme.amberSoft)
                    }
                    .padding(.vertical, DOSSpacing.xs)
                }
            }

            if scoredFoods.isEmpty {
                DOSEmptyState(
                    title: "NO SCORED FOODS YET",
                    symbol: "chart.bar",
                    detail: "Scores accumulate automatically from clean meals — no other food or correction bolus within 2 h before or after, no meal bolus more than 30 min after, and no exercise in the 2 h after.",
                    action: (label: "LOG A MEAL", handler: { sheets.present(.meal) })
                )
                .listRowSeparator(.hidden)
            } else {
                Section(footer: footerView) {
                    ForEach(scoredFoods) { food in
                        FoodImpactRow(food: food, glucoseUnit: store.state.glucoseUnit)
                    }
                }
            }
        }
        .listStyle(.plain)
        .dosNavigationTitle("FOOD IMPACT")
        .onAppear {
            scoredFoods = store.state.scoredPersonalFoodValues
        }
        .onChange(of: store.state.scoredPersonalFoodValues) { _, values in
            scoredFoods = values
        }
    }

    // MARK: Private

    @State private var scoredFoods: [PersonalFood] = []

    private var footerView: some View {
        Text("Personal averages from clean-meal observations — reference only.")
            .font(DOSTypography.caption)
            .foregroundStyle(AmberTheme.amberSoft)
            .padding(.top, DOSSpacing.xs)
    }
}

// MARK: - FoodImpactRow

private struct FoodImpactRow: View {
    let food: PersonalFood
    let glucoseUnit: GlucoseUnit

    var body: some View {
        HStack {
            Text(food.name.uppercased())
                .font(DOSTypography.body)
                .foregroundStyle(rowColor)

            Spacer()

            HStack(alignment: .firstTextBaseline, spacing: DOSSpacing.xs) {
                if let avg = food.avgDeltaMgDL {
                    Text(SweepLapsFormatter.signedDelta(Int(avg.rounded()), glucoseUnit: glucoseUnit))
                        .font(DOSTypography.body)
                        .foregroundStyle(deltaColor)
                    Text("avg · n=\(food.observationCount)")
                        .font(DOSTypography.caption)
                        .foregroundStyle(rowColor)
                }
            }
        }
        .padding(.vertical, DOSSpacing.xs)
    }

    private var isLowConfidence: Bool { food.observationCount < 3 }
    private var rowColor: Color { isLowConfidence ? AmberTheme.amberSoft : AmberTheme.amber }
    private var deltaColor: Color {
        guard let avg = food.avgDeltaMgDL else { return AmberTheme.amberSoft }
        return isLowConfidence ? AmberTheme.amberSoft : mealImpactDeltaColor(delta: Int(avg.rounded()))
    }
}

//
//  ReportsView.swift
//  DOSBTS
//

import SwiftUI

// MARK: - ReportsView

/// Every report in one list, each named with what it answers.
struct ReportsView: View {
    var body: some View {
        List {
            Section {
                row("Time in range", "Low, in range, high") { TimeInRangeReportView() }
                if DirectConfig.glucoseStatistics {
                    row("Statistics", "GMI, average, SD, CV") {
                        List {
                            StatisticsView()
                                .listRowBackground(AmberTheme.dosBlack)
                        }
                        .dosLogList()
                        .dosNavigationTitle("Statistics")
                    }
                }
                row("Nights", "One night with sleep, heart rate and insulin") {
                    LabNightView()
                        .background(AmberTheme.dosBlack)
                        .dosNavigationTitle("Nights")
                }
                row("Lows", "Hypo Recap: when, and how long") { HypoRecapView() }
            } header: {
                Text("Glucose").dosHeader()
            }

            Section {
                row("Food Impact", "Which foods raise you, meal sweep") { FoodImpactView() }
                row("Food week", "Carbs by day and time") { FoodWeekReportView() }
                row("Ratios", "Ratio Lab, for reference only") { RatioLabView() }
            } header: {
                Text("Food and insulin").dosHeader()
            }

            Section {
                row("Sensor readings", "Every value") { SensorReadingsView() }
                row("Clinic Report", "PDF or CSV for your doctor") { ClinicReportView() }
            } header: {
                Text("Data").dosHeader()
            }
        }
        .dosLogList()
    }

    private func row(_ title: String, _ detail: String, @ViewBuilder destination: () -> some View) -> some View {
        NavigationLink(destination: destination) {
            DOSSettingLabel(title: title, detail: detail)
        }
        .listRowBackground(AmberTheme.dosBlack)
        .listRowSeparatorTint(AmberTheme.borderFaint)
    }
}

// MARK: - FoodWeekReportView

private struct FoodWeekReportView: View {
    @EnvironmentObject var store: DirectStore

    private var lastDay: Date { store.state.selectedDate ?? Date() }

    private var food: DigestFood? {
        store.state.digestFood.flatMap { $0.date == lastDay.startOfDay ? $0 : nil }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DOSSpacing.md) {
                Text("The 7 days up to")
                    .font(DOSTypography.caption)
                    .foregroundStyle(AmberTheme.amberSoft)
                LogDayPager()
                if let food {
                    if let content = food.content {
                        FoodWeekView(week: content.week)
                            .id(food.date)
                    } else {
                        Text("COULD NOT LOAD MEALS")
                            .font(DOSTypography.caption)
                            .foregroundStyle(AmberTheme.amber)
                    }
                } else {
                    DOSLoadingLine()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(DOSSpacing.md)
        }
        .background(AmberTheme.dosBlack)
        .dosNavigationTitle("Food week")
        .onAppear(perform: load)
        .onChange(of: store.state.appState) { _, appState in
            if appState == .active { load() }
        }
        .onChange(of: store.state.selectedDate) { load() }
        .onChange(of: store.state.mealEntryValues) { load() }
    }

    private func load() {
        store.dispatch(.loadDigestFood(date: lastDay))
    }
}

//
//  ChartReportViews.swift
//  DOSBTS
//
//  Non-chart report bodies for the overview report selector (TIME IN RANGE,
//  STATISTICS) plus the drag-selection tooltip overlay. Extracted from
//  ChartView.swift; data comes from store.state.glucoseStatistics.
//

import SwiftUI

// MARK: - NoStatisticsView

struct NoStatisticsView: View {
    var body: some View {
        Text("No readings to count in this period. Today's are added tomorrow.")
            .font(DOSTypography.bodySmall)
            .foregroundStyle(AmberTheme.amber)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }
}

// MARK: - TimeInRangeReportView

struct TimeInRangeReportView: View {
    @EnvironmentObject var store: DirectStore

    var body: some View {
        VStack(spacing: DOSSpacing.lg) {
            if let stats = store.state.glucoseStatistics, stats.hasReadings {
                HeroStatView(
                    value: "\(Int(stats.tir))%",
                    label: "TIME IN RANGE",
                    valueColor: tirColor(stats.tir)
                )

                StackedTIRBar(tbr: stats.tbr, tir: stats.tir, tar: stats.tar)
                    .padding(.horizontal, DOSSpacing.md)

                TIRBreakdownRow(tbr: stats.tbr, tir: stats.tir, tar: stats.tar)
                    .padding(.horizontal, DOSSpacing.md)

                VStack(spacing: 4) {
                    Text("TARGET \(store.state.alarmLow.asGlucose(glucoseUnit: store.state.glucoseUnit))–\(store.state.alarmHigh.asGlucose(glucoseUnit: store.state.glucoseUnit)) \(store.state.glucoseUnit.localizedDescription.uppercased())")
                        .font(DOSTypography.mono(size: 10))
                        .foregroundStyle(AmberTheme.amberSoft)
                    Text("\(stats.days) of \(stats.maxDays) days")
                        .font(DOSTypography.caption)
                        .foregroundStyle(AmberTheme.amber)
                }
            } else {
                NoStatisticsView()
            }
        }
        .padding(.vertical, DOSSpacing.md)
    }
}

// MARK: - StatisticsReportView

struct StatisticsReportView: View {
    @EnvironmentObject var store: DirectStore

    var body: some View {
        VStack(spacing: DOSSpacing.md) {
            if let stats = store.state.glucoseStatistics, stats.hasReadings {
                HeroStatView(
                    value: Int(stats.avg.rounded()).asGlucose(glucoseUnit: store.state.glucoseUnit),
                    unit: store.state.glucoseUnit.localizedDescription,
                    label: "AVERAGE"
                )
                .padding(.bottom, DOSSpacing.xs)

                VStack(spacing: DOSSpacing.sm) {
                    HStack(spacing: DOSSpacing.sm) {
                        StatCard(label: "GMI", value: String(format: "%.1f%%", stats.gmi), help: "≈ A1C")
                        StatCard(
                            label: "TIR",
                            value: String(format: "%.0f%%", stats.tir),
                            valueColor: tirColor(stats.tir),
                            help: tirHelp(stats.tir)
                        )
                    }
                    HStack(spacing: DOSSpacing.sm) {
                        StatCard(
                            label: "SD",
                            value: Int(stats.stdev.rounded()).asGlucose(glucoseUnit: store.state.glucoseUnit),
                            help: store.state.glucoseUnit.localizedDescription
                        )
                        StatCard(
                            label: "CV",
                            value: String(format: "%.1f%%", stats.cv),
                            valueColor: stats.cv <= 33 ? AmberTheme.cgaGreen : AmberTheme.amber,
                            help: stats.cv <= 33 ? "Stable" : "Variable"
                        )
                    }
                }
                .padding(.horizontal, DOSSpacing.md)

                HStack {
                    Text("\(stats.readings) readings")
                    Spacer()
                    Text("\(stats.days) of \(stats.maxDays) days")
                }
                .font(DOSTypography.caption)
                .foregroundStyle(AmberTheme.amber)
                .padding(.horizontal, DOSSpacing.md)
            } else {
                NoStatisticsView()
            }
        }
        .padding(.vertical, DOSSpacing.md)
    }
}

// MARK: - ChartSelectionTooltip

/// Floating value readout shown while dragging across the glucose chart.
/// Pure presentation — selection state stays in ChartView.
struct ChartSelectionTooltip: View {
    let selectedSmoothSensorPoint: GlucoseDatapoint?
    let selectedRawSensorPoint: GlucoseDatapoint?
    let selectedBloodPoint: GlucoseDatapoint?
    let selectedHeartRate: Int?
    let showRawPoint: Bool
    let showHeartRate: Bool
    var moment: ChartMoment?
    var showsSplitIOB = false

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading) {
                if let selectedSensorPoint = selectedSmoothSensorPoint {
                    VStack(alignment: .leading) {
                        Text(selectedSensorPoint.time.toLocalDateTime())
                        Text(selectedSensorPoint.info).bold()
                        momentLines
                    }
                    .font(DOSTypography.caption)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(AmberTheme.amberLight)
                    .foregroundStyle(AmberTheme.dosBlack)
                }

                if let selectedRawPoint = selectedRawSensorPoint, showRawPoint {
                    VStack(alignment: .leading) {
                        Text(selectedRawPoint.time.toLocalDateTime())
                        Text(selectedRawPoint.info).bold()
                    }
                    .font(DOSTypography.caption)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    // amberSoft fill: black 12pt text on it is ~5.9:1 (AA); on amberDark it was ~3.7:1.
                    .background(AmberTheme.amberSoft)
                    .foregroundStyle(AmberTheme.dosBlack)
                }
            }

            if let selectedBloodPoint = selectedBloodPoint {
                HStack {
                    Image(systemName: "drop.fill")

                    VStack(alignment: .leading) {
                        Text(selectedBloodPoint.time.toLocalDateTime())
                        Text(selectedBloodPoint.info).bold()
                        if selectedSmoothSensorPoint == nil { momentLines }
                    }
                }
                .font(DOSTypography.caption)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(AmberTheme.cgaRed)
                .foregroundStyle(AmberTheme.dosBlack)
            }

            if let hr = selectedHeartRate, showHeartRate {
                HStack(spacing: 4) {
                    Image(systemName: "heart.fill")
                        .font(DOSTypography.mono(size: 10))
                    Text("\(hr) bpm").bold()
                }
                .font(DOSTypography.caption)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(AmberTheme.cgaMagenta)
                .foregroundStyle(AmberTheme.dosBlack)
            }
        }
        // No container `.opacity`: it dimmed every chip fill to 75% and let the chart
        // show through, which put black 12pt text below AA (amberSoft chip ~3.7:1,
        // cgaRed blood chip ~4.0:1). Fully opaque fills keep each chip ≥ 4.5:1.
    }

    /// A long name is cut, the amount never is.
    private func entryLine(_ entry: String, amount: String) -> some View {
        HStack(spacing: DOSSpacing.xs) {
            Text(verbatim: entry)
                .lineLimit(1)
                .truncationMode(.tail)
            Text(verbatim: amount)
                .fixedSize()
        }
        .frame(maxWidth: 260, alignment: .leading)
        .fixedSize(horizontal: true, vertical: false)
    }

    /// What was logged before this moment, as plain facts.
    @ViewBuilder
    private var momentLines: some View {
        if let meal = moment?.mealLine, let carbs = moment?.carbsLabel {
            entryLine(meal, amount: carbs)
        }
        if let bolus = moment?.bolusLine, let units = moment?.unitsLabel {
            entryLine(bolus, amount: units)
        }
        if let iobLine = moment?.iobLine(isSplit: showsSplitIOB) {
            Text(verbatim: iobLine)
        }
    }
}

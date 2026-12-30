//
//  Statistics.swift
//  DOSBTSApp
//
//  Created by Reimar Metzen on 07.01.23.
//

import SwiftUI

struct StatisticsView: View {
    // MARK: Internal

    @EnvironmentObject var store: DirectStore

    var body: some View {
        Group {
            if store.state.showCelebrations {
                tightControlSection
            }

            statisticsBody
        }
    }

    /// Lifetime tight-control streak count (DMNC-772). Always visible when Celebrations
    /// is on, independent of the statistics date window.
    @ViewBuilder
    private var tightControlSection: some View {
        Section {
            StatCard(
                label: "TIGHT CONTROL",
                value: "\(store.state.tightControlStreakCount)",
                valueColor: store.state.tightControlStreakCount > 0 ? AmberTheme.cgaGreen : AmberTheme.amberSoft,
                help: "2h streaks at \(TightControlConfig.default.bandDescription(glucoseUnit: store.state.glucoseUnit))"
            )
        } header: {
            Label("Tight control", systemImage: "checkmark.seal").dosHeader()
        }
    }

    @ViewBuilder
    private var statisticsBody: some View {
        if let glucoseStatistics = store.state.glucoseStatistics {
            Section {
                VStack(alignment: .leading, spacing: DOSSpacing.md) {
                    periodPicker(stats: glucoseStatistics)

                    if glucoseStatistics.hasReadings {
                        if let avg = glucoseStatistics.avg.toInteger() {
                            HeroStatView(
                                value: avg.asGlucose(glucoseUnit: store.state.glucoseUnit),
                                unit: store.state.glucoseUnit.localizedDescription,
                                label: "AVERAGE"
                            )
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, DOSSpacing.xs)
                        }

                        GlucoseStatGrid(stats: glucoseStatistics, explained: $explained)

                        // Distribution row: stacked TBR/TIR/TAR bar + numeric breakdown.
                        VStack(spacing: DOSSpacing.sm) {
                            StackedTIRBar(
                                tbr: glucoseStatistics.tbr,
                                tir: glucoseStatistics.tir,
                                tar: glucoseStatistics.tar
                            )
                            TIRBreakdownRow(
                                tbr: glucoseStatistics.tbr,
                                tir: glucoseStatistics.tir,
                                tar: glucoseStatistics.tar
                            )
                        }

                        // Target range + period footer.
                        VStack(spacing: 4) {
                            Text("TARGET \(store.state.alarmLow.asGlucose(glucoseUnit: store.state.glucoseUnit))–\(store.state.alarmHigh.asGlucose(glucoseUnit: store.state.glucoseUnit)) \(store.state.glucoseUnit.localizedDescription.uppercased())")
                                .font(DOSTypography.mono(size: 10))
                                .foregroundStyle(AmberTheme.amberSoft)
                            Text("\(glucoseStatistics.readings) readings · \(glucoseStatistics.days) of \(glucoseStatistics.maxDays) days")
                                .font(DOSTypography.caption)
                                .foregroundStyle(AmberTheme.amber)
                        }
                        .frame(maxWidth: .infinity)
                    } else {
                        NoStatisticsView()
                    }
                }
                .padding(.vertical, DOSSpacing.xs)
            } header: {
                Label("Statistics (\(glucoseStatistics.days.description) days)", systemImage: "lightbulb").dosHeader()
            }

            if glucoseStatistics.hasReadings {
                UsageSection(stats: glucoseStatistics)
            }
        }
    }

    // MARK: Private

    @State private var explained: StatTerm?

    /// Period chips (3d / 7d / 30d / 90d / ALL) — kept above the hero so users can change scope.
    @ViewBuilder
    private func periodPicker(stats: GlucoseStatistics) -> some View {
        HStack(spacing: DOSSpacing.sm) {
            Text("PERIOD")
                .font(DOSTypography.microLabel)
                .tracking(0.6)
                .foregroundStyle(AmberTheme.amberSoft)

            Spacer()

            ForEach(Config.chartLevels, id: \.days) { level in
                Button(action: {
                    DirectNotifications.shared.hapticFeedback()
                    store.dispatch(.setStatisticsDays(days: level.days))
                }) {
                    Text(level.name)
                        .font(DOSTypography.mono(size: 11, weight: isSelectedChartLevel(days: level.days) ? .bold : .regular))
                        .foregroundStyle(isSelectedChartLevel(days: level.days) ? AmberTheme.inkOnAmber : AmberTheme.amber)
                        .padding(.horizontal, DOSSpacing.sm)
                        .padding(.vertical, DOSSpacing.xxs)
                        .background(
                            Rectangle()
                                .fill(isSelectedChartLevel(days: level.days) ? AmberTheme.amber : Color.clear)
                        )
                        .overlay(
                            Rectangle()
                                .stroke(AmberTheme.amberDark, lineWidth: 1)
                        )
                }
                .disabled(!isAvailable(level, stats))
                .opacity(isAvailable(level, stats) ? 1 : 0.4)
                .buttonStyle(.plain)
            }
        }
    }

    private func isAvailable(_ level: ChartLevel, _ stats: GlucoseStatistics) -> Bool {
        level.days <= stats.maxDays || level.days == DaysZoom.allDays
    }

    private enum Config {
        static let chartLevels: [ChartLevel] = [
            ChartLevel(days: 3, name: "3d"),
            ChartLevel(days: 7, name: "7d"),
            ChartLevel(days: 30, name: "30d"),
            ChartLevel(days: 90, name: "90d"),
            ChartLevel(days: DaysZoom.allDays, name: "ALL")
        ]
    }

    private var chartLevel: ChartLevel? {
        return Config.chartLevels.first(where: { $0.days == store.state.statisticsDays })
    }

    private func isSelectedChartLevel(days: Int) -> Bool {
        if let chartLevel = chartLevel, chartLevel.days == days {
            return true
        }
        return false
    }
}

// MARK: - ChartLevel

private struct ChartLevel {
    let days: Int
    let name: String
}

// MARK: - UsageSection

struct UsageSection: View {
    @EnvironmentObject var store: DirectStore

    let stats: GlucoseStatistics

    var body: some View {
        Section {
            HStack(spacing: DOSSpacing.sm) {
                if let viewsPerDay {
                    StatCard(label: "VIEWS / DAY", value: "\(viewsPerDay)")
                }
                StatCard(label: "TOTAL VIEWS", value: "\(store.state.appOpenCount)")
                StatCard(
                    label: "SENSOR UPTIME",
                    value: sensorUptimeLabel,
                    valueColor: sensorUptimeColor
                )
            }
            .padding(.vertical, DOSSpacing.xs)
        } header: {
            Label("Usage", systemImage: "waveform.path.ecg.rectangle").dosHeader()
        }
    }

    private func row(label: String, value: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(value).monospacedDigit()
        }
    }

    /// Views-per-day averaged from `appOpenCount` over the days since first
    /// tracking began. Returns nil if tracking hasn't started yet.
    private var viewsPerDay: Int? {
        guard let firstRecordedAt = store.state.appOpenCountFirstRecordedAt else { return nil }
        let elapsed = Date().timeIntervalSince(firstRecordedAt)
        let days = max(elapsed / 86_400, 1)
        return Int((Double(store.state.appOpenCount) / days).rounded())
    }

    /// Sensor uptime over the current `statisticsDays` window — actual readings
    /// vs. expected at one-per-minute. Clamped to 0–100%.
    private var sensorUptimeLabel: String {
        let actual = Double(stats.readings)
        // "All" asks for more days than there are readings.
        let windowDays = Double(max(min(store.state.statisticsDays, stats.maxDays), 1))
        let interval = max(Double(store.state.sensorInterval), 1)
        let expected = windowDays * 24.0 * 60.0 / interval
        guard expected > 0 else { return "—" }
        let pct = min(max(actual / expected * 100.0, 0), 100)
        return "\(Int(pct.rounded()))%"
    }

    private var sensorUptimeColor: Color {
        let raw = sensorUptimeLabel.replacingOccurrences(of: "%", with: "")
        guard let pct = Int(raw) else { return AmberTheme.amberLight }
        if pct >= 90 { return AmberTheme.cgaGreen }
        if pct >= 70 { return AmberTheme.amber }
        return AmberTheme.cgaRed
    }
}

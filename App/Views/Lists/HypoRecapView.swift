//
//  HypoRecapView.swift
//  DOSBTS
//
//  Read-only look back at treated lows (Log tab, next to Food Impact).
//  Every number shows its sample size; medians stay "—" below 3 lows.
//

import SwiftUI

// MARK: - HypoRecapPeriod

enum HypoRecapPeriod: Int, CaseIterable, Identifiable {
    case month = 30
    case quarter = 90

    static let longest = HypoRecapPeriod.quarter

    var id: Int { rawValue }
}

// MARK: - HypoRecapView

struct HypoRecapView: View {
    // MARK: Internal

    @EnvironmentObject var store: DirectStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DOSSpacing.md) {
                periodPicker

                if let recap {
                    if recap.lowCount == 0 {
                        DOSEmptyState(
                            title: "NO TREATED LOWS",
                            symbol: "arrow.down.to.line",
                            detail: "Lows you treat from the low glucose prompt show up here. None in the last \(period.rawValue) days."
                        )
                        notes(recap)
                    } else {
                        summary(recap)
                        notes(recap)
                        foodTable(recap)
                        footer
                    }
                } else {
                    FiguresLoadingView.inline
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, DOSSpacing.xl)
                }
            }
            .padding(DOSSpacing.md)
        }
        .background(AmberTheme.dosBlack)
        .dosNavigationTitle("HYPO RECAP")
        .onAppear {
            store.dispatch(.loadHypoLows)
            recompute()
        }
        .onChange(of: store.state.hypoLows) { recompute() }
        .onChange(of: period) { recompute() }
    }

    // MARK: Private

    @State private var period = HypoRecapPeriod.month
    @State private var recap: HypoRecap?

    private func recompute() {
        let since = Date().addingTimeInterval(-Double(period.rawValue) * 24 * 60 * 60)
        recap = store.state.hypoLows.map { HypoRecap(lows: $0, since: since) }
    }

    private var periodPicker: some View {
        HStack(spacing: DOSSpacing.xs) {
            ForEach(HypoRecapPeriod.allCases) { candidate in
                AmberChip(
                    label: "\(candidate.rawValue) DAYS",
                    isSelected: period == candidate,
                    action: { period = candidate }
                )
            }
        }
    }

    private func summary(_ recap: HypoRecap) -> some View {
        HStack(spacing: DOSSpacing.sm) {
            StatCard(
                label: "LOWS TREATED",
                value: "\(recap.lowCount)",
                help: "LAST \(period.rawValue) DAYS"
            )
            StatCard(
                label: "RECOVERY",
                value: HypoRecapFormat.minutes(recap.medianRecoveryMinutes),
                help: recap.medianRecoveryMinutes == nil
                    ? HypoRecapFormat.progress(recap.recoveryCount)
                    : "MEDIAN · n=\(recap.recoveryCount)"
            )
            StatCard(
                label: "TREATED AGAIN",
                value: recap.recoveryCount == 0 ? "—" : "\(recap.treatedAgainCount)",
                help: "OF \(recap.recoveryCount) \(recap.recoveryCount == 1 ? "LOW" : "LOWS")"
            )
        }
    }

    @ViewBuilder
    private func notes(_ recap: HypoRecap) -> some View {
        let lines = [
            recap.noDataCount > 0 ? "Recovery unknown because of sensor gaps: \(recap.noDataCount) of \(recap.lowCount)." : nil,
            recap.neverLowCount > 0 ? "Treated before glucose went low, not counted: \(recap.neverLowCount)." : nil,
            recap.ongoingCount > 0 ? "Still in progress, not counted yet: \(recap.ongoingCount)." : nil
        ].compactMap { $0 }

        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: DOSSpacing.xxs) {
                ForEach(lines, id: \.self) { Text($0) }
            }
            .font(DOSTypography.caption)
            .foregroundStyle(AmberTheme.amberSoft)
        }
    }

    private func foodTable(_ recap: HypoRecap) -> some View {
        VStack(alignment: .leading, spacing: DOSSpacing.sm) {
            Text("WHAT YOU USED").dosHeader()

            ForEach(recap.foods) { HypoRecapFoodRow(food: $0) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .dosCard(.panel)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: DOSSpacing.xs) {
            Text("Recovery is the time from eating until glucose is back at your low limit or above and stays there for \(Int(HypoRecap.holdMinutes)) minutes. It counts for the food eaten first, even if you treated again.")
            Text("Uses your current low limits. A look back at what happened, not advice on what or how much to eat.")
        }
        .font(DOSTypography.caption)
        .foregroundStyle(AmberTheme.amberSoft)
    }
}

// MARK: - HypoRecapFoodRow

private struct HypoRecapFoodRow: View {
    let food: HypoRecap.Food

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DOSSpacing.xs) {
            VStack(alignment: .leading, spacing: 2) {
                Text(food.name)
                    .font(DOSTypography.bodySmall)
                    .foregroundStyle(AmberTheme.amber)
                    .lineLimit(2)
                Text("USED \(food.timesUsed)× · TYPICALLY \(food.typicalGrams.map { "\(Int($0.rounded())) g" } ?? "—")")
                    .font(DOSTypography.caption)
                    .foregroundStyle(AmberTheme.amberSoft)
            }

            Spacer(minLength: DOSSpacing.xs)

            VStack(alignment: .trailing, spacing: 2) {
                Text(HypoRecapFormat.minutes(food.medianRecoveryMinutes))
                    .font(DOSTypography.numeral)
                    .foregroundStyle(food.medianRecoveryMinutes == nil ? AmberTheme.amberSoft : AmberTheme.amber)
                Text(food.medianRecoveryMinutes == nil
                    ? HypoRecapFormat.progress(food.recoveryCount)
                    : "MEDIAN · n=\(food.recoveryCount)")
                    .font(DOSTypography.microLabel)
                    .foregroundStyle(AmberTheme.amberSoft)
            }
            .lineLimit(1)
            .fixedSize()
        }
        .padding(.vertical, DOSSpacing.xxs)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - HypoRecapFormat

private enum HypoRecapFormat {
    static func minutes(_ value: Double?) -> String {
        guard let value else { return "—" }
        return value >= HypoRecap.maxRecoveryMinutes ? "\(Int(HypoRecap.maxRecoveryMinutes))+ MIN" : "\(Int(value.rounded())) MIN"
    }

    /// Progress to the first median, e.g. `2/3 LOWS`.
    static func progress(_ count: Int) -> String {
        "\(count)/\(HypoRecap.minSampleSize) LOWS"
    }
}

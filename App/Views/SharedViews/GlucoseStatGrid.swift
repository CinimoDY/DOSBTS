//
//  GlucoseStatGrid.swift
//  DOSBTS
//
//  GMI, TIR, SD and CV, on the Overview and on the Statistics screen.
//

import SwiftUI

/// Tapping a card explains its abbreviation below the cards. Tapping it again closes that.
struct GlucoseStatGrid: View {
    @EnvironmentObject var store: DirectStore

    let stats: GlucoseStatistics
    @Binding var explained: StatTerm?

    var body: some View {
        VStack(spacing: DOSSpacing.sm) {
            HStack(spacing: DOSSpacing.sm) {
                card(.gmi)
                card(.tir)
            }
            HStack(spacing: DOSSpacing.sm) {
                card(.sd)
                card(.cv)
            }
            if let explained {
                explanation(of: explained)
            }
        }
    }

    // MARK: Private

    private func card(_ term: StatTerm) -> some View {
        let isExplained = explained == term

        return Button {
            explained = isExplained ? nil : term
        } label: {
            statCard(term)
                .overlay(alignment: .topTrailing) {
                    Image(systemName: isExplained ? "info.circle.fill" : "info.circle")
                        .font(DOSTypography.caption)
                        .foregroundStyle(isExplained ? AmberTheme.amber : AmberTheme.amberSoft)
                        .padding(DOSSpacing.xs)
                        .accessibilityHidden(true)
                }
                .overlay {
                    if isExplained { Rectangle().stroke(AmberTheme.amber, lineWidth: 1) }
                }
                .contentShape(Rectangle())
        }
        // Plain, so each card in a list row gets its own taps.
        .buttonStyle(.plain)
        .accessibilityHint(isExplained ? "Closes the explanation" : "Explains \(term.name)")
    }

    private func statCard(_ term: StatTerm) -> StatCard {
        switch term {
        case .gmi:
            return StatCard(label: term.rawValue, value: stats.gmi.asPercent(0.1), help: "≈ A1C")
        case .tir:
            return StatCard(
                label: term.rawValue,
                value: stats.tir.asPercent(),
                valueColor: tirColor(stats.tir),
                help: tirHelp(stats.tir)
            )
        case .sd:
            return StatCard(
                label: term.rawValue,
                value: Int(stats.stdev.rounded()).asGlucose(glucoseUnit: store.state.glucoseUnit),
                help: store.state.glucoseUnit.localizedDescription
            )
        case .cv:
            let isStable = stats.cv <= StatTerm.stableCV
            return StatCard(
                label: term.rawValue,
                value: stats.cv.asPercent(0.1),
                valueColor: isStable ? AmberTheme.cgaGreen : AmberTheme.amber,
                help: isStable ? "Stable" : "Variable"
            )
        }
    }

    private func explanation(of term: StatTerm) -> some View {
        VStack(alignment: .leading, spacing: DOSSpacing.xxs) {
            Text(verbatim: "\(term.rawValue) = \(term.name)")
                .font(DOSTypography.mono(size: 12, weight: .semibold))
                .foregroundStyle(AmberTheme.amber)
            Text(verbatim: term.explanation(
                low: store.state.alarmLow, high: store.state.alarmHigh, glucoseUnit: store.state.glucoseUnit
            ))
            .font(DOSTypography.caption)
            .foregroundStyle(AmberTheme.amberSoft)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DOSSpacing.sm)
        .dosCard(.panel, padding: nil)
        .accessibilityElement(children: .combine)
    }
}

//
//  ChartToolbar.swift
//  DOSBTS
//

import SwiftUI

// MARK: - Shared visual primitives

/// A tab-like text button with a line under the selected one.
private struct ChartTabButton: View {
    let label: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(isSelected ? DOSTypography.bodySmall.weight(.bold) : DOSTypography.bodySmall)
                .foregroundStyle(isSelected ? AmberTheme.amber : AmberTheme.amberSoft)
                // One line at every text size: a tab label that wraps splits words.
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.vertical, DOSSpacing.sm)
                .padding(.horizontal, DOSSpacing.xs)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(AmberTheme.amber)
                        .frame(height: 2)
                        .opacity(isSelected ? 1 : 0)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
    }
}

// MARK: - ChartZoomRow

/// The row under the chart: day buttons and hours zoom (< 3h · 6h · 12h · 24h >).
struct ChartZoomRow: View {
    @EnvironmentObject var store: DirectStore

    var body: some View {
        hoursRow
            .padding(.vertical, DOSSpacing.xs)
            .background(AmberTheme.dosBlack)
    }

    private var hoursRow: some View {
        HStack(spacing: 0) {
            DayStepButton(direction: .back)
            Spacer()
            HStack(spacing: DOSSpacing.md) {
                ForEach(HoursZoom.allCases, id: \.self) { zoom in
                    ChartTabButton(
                        label: zoom.label,
                        isSelected: store.state.chartZoomLevel == zoom.level,
                        action: { store.dispatch(.setChartZoomLevel(level: zoom.level)) }
                    )
                }
            }
            Spacer()
            DayStepButton(direction: .forward)
        }
    }

}

// MARK: - DaysZoomRow

/// The days a report counts (7d · 30d · 90d · ALL).
struct DaysZoomRow: View {
    @EnvironmentObject var store: DirectStore

    var body: some View {
        HStack(spacing: DOSSpacing.md) {
            ForEach(DaysZoom.allCases, id: \.self) { zoom in
                ChartTabButton(
                    label: zoom.label,
                    isSelected: store.state.statisticsDays == zoom.days,
                    action: { store.dispatch(.setStatisticsDays(days: zoom.days)) }
                )
            }
        }
        .onAppear {
            // Statistics also offers 3 days, which has no button here.
            if !DaysZoom.allCases.map(\.days).contains(store.state.statisticsDays) {
                store.dispatch(.setStatisticsDays(days: 30))
            }
        }
    }
}

// MARK: - HoursZoom

private enum HoursZoom: CaseIterable {
    case three, six, twelve, twentyFour

    var level: Int {
        switch self {
        case .three: return 3
        case .six: return 6
        case .twelve: return 12
        case .twentyFour: return 24
        }
    }

    var label: String { "\(level)h" }
}

// MARK: - DaysZoom

enum DaysZoom: CaseIterable {
    case seven, thirty, ninety, all

    /// Sentinel for "All" — large enough that the stats SQL window covers every available reading.
    static let allDays = 9999

    var days: Int {
        switch self {
        case .seven: return 7
        case .thirty: return 30
        case .ninety: return 90
        case .all: return DaysZoom.allDays
        }
    }

    var label: String {
        switch self {
        case .seven: return "7d"
        case .thirty: return "30d"
        case .ninety: return "90d"
        case .all: return "ALL"
        }
    }
}

// MARK: - Preview

struct ChartToolbar_Previews: PreviewProvider {
    static var previews: some View {
        VStack {
            Spacer()
            ChartZoomRow()
        }
        .background(AmberTheme.dosBlack)
        .preferredColorScheme(.dark)
        .environmentObject(DirectStore(initialState: AppState(), reducer: directReducer, middlewares: []))
    }
}

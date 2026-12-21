//
//  ChartToolbar.swift
//  DOSBTS
//

import SwiftUI

// MARK: - Shared visual primitives

/// A tab-like text row with bottom underline, used by both the report-type
/// selector (above the chart) and the time-range / day-window zoom row
/// (below the chart). Both rows share the same font, padding, and accent
/// treatment so the chart sits in a visually balanced sandwich.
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

// MARK: - ChartReportTypeRow

/// Top selector: GLUCOSE · TIME IN RANGE · STATISTICS, plus LAB: NIGHT
/// when the Chart Lab is switched on (DMNC-1500). Sits above the chart.
struct ChartReportTypeRow: View {
    @EnvironmentObject var store: DirectStore

    var body: some View {
        Group {
            if store.state.showChartLab {
                // The extra tab overflows phone width, so the row scrolls and
                // follows the selection. The shipping three-tab layout is
                // untouched when the lab is off.
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        tabs.padding(.horizontal, DOSSpacing.sm)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .onAppear { proxy.scrollTo(store.state.selectedReportType, anchor: .center) }
                    .onChange(of: store.state.selectedReportType) {
                        withAnimation(AnimationTokens.snappy) {
                            proxy.scrollTo(store.state.selectedReportType, anchor: .center)
                        }
                    }
                }
            } else {
                tabs
            }
        }
        .padding(.vertical, DOSSpacing.xs)
        .background(AmberTheme.dosBlack)
        .onAppear(perform: normaliseDaysIfNeeded)
        .onChange(of: store.state.selectedReportType) { normaliseDaysIfNeeded() }
    }

    private var tabs: some View {
        HStack(spacing: DOSSpacing.md) {
            ForEach(ReportType.visible(labEnabled: store.state.showChartLab), id: \.self) { type in
                ChartTabButton(
                    label: type.label,
                    isSelected: store.state.selectedReportType == type,
                    action: { store.dispatch(.setSelectedReportType(reportType: type)) }
                )
                .id(type)
            }
        }
    }

    /// When the user switches to a day-window report (TIR, STATISTICS, or the
    /// multi-day lab tabs) and the persisted `statisticsDays` is not one of the
    /// day chips exposed by `ChartZoomRow`, bump it to `30d` so a chip always
    /// reflects the active aggregation window.
    private func normaliseDaysIfNeeded() {
        guard store.state.selectedReportType.usesDayWindow else { return }
        let validDays: Set<Int> = Set(DaysZoom.allCases.map(\.days))
        guard !validDays.contains(store.state.statisticsDays) else { return }
        store.dispatch(.setStatisticsDays(days: 30))
    }
}

// MARK: - ChartZoomRow

/// Bottom selector: day buttons and hours zoom (< 3h · 6h · 12h · 24h >) for the GLUCOSE tab,
/// or day window (7d · 30d · 90d · ALL) for TIME IN RANGE / STATISTICS.
/// Sits below the chart for natural reading order: pick a view, see the
/// chart, then pick a window.
struct ChartZoomRow: View {
    @EnvironmentObject var store: DirectStore

    var body: some View {
        Group {
            switch store.state.selectedReportType {
            case .glucose:
                hoursRow
            case .timeInRange, .statistics:
                daysRow
            case .labNight:
                // The night window is fixed (20:00 → 10:00): there is nothing
                // for an hour chip to choose. The tab draws its own
                // NIGHT · DAY · WK row in this space instead.
                EmptyView()
            }
        }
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

    private var daysRow: some View {
        HStack(spacing: DOSSpacing.md) {
            ForEach(DaysZoom.allCases, id: \.self) { zoom in
                ChartTabButton(
                    label: zoom.label,
                    isSelected: store.state.statisticsDays == zoom.days,
                    action: { store.dispatch(.setStatisticsDays(days: zoom.days)) }
                )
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

private enum DaysZoom: CaseIterable {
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
            ChartReportTypeRow()
            Spacer()
            ChartZoomRow()
        }
        .background(AmberTheme.dosBlack)
        .preferredColorScheme(.dark)
        .environmentObject(DirectStore(initialState: AppState(), reducer: directReducer, middlewares: []))
    }
}

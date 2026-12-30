//
//  InsightsView.swift
//  DOSBTS
//

import SwiftUI

// MARK: - InsightsView

/// What happened (DAY) and what it adds up to (REPORTS).
struct InsightsView: View {
    private enum Page: CaseIterable {
        case day, reports

        var label: String {
            switch self {
            case .day: return "DAY"
            case .reports: return "REPORTS"
            }
        }
    }

    @State private var page: Page = .day
    @State private var filter: DayLogFilter = .all

    var body: some View {
        // GlucoseFramedTab owns the NavigationStack, so the reports can be pushed.
        GlucoseFramedTab {
            VStack(spacing: 0) {
                pagePicker
                switch page {
                case .day: InsightsDayView(filter: $filter)
                case .reports: ReportsView()
                }
            }
            .background(AmberTheme.dosBlack)
            // The picker names the page; the pushed reports show their own title.
            .toolbar(.hidden, for: .navigationBar)
            .navigationTitle("Insights")
        }
    }

    private var pagePicker: some View {
        HStack(spacing: 0) {
            ForEach(Page.allCases, id: \.self) { option in
                let isSelected = page == option
                Button { page = option } label: {
                    Text(verbatim: option.label)
                        .font(DOSTypography.mono(size: 13, weight: .semibold))
                        .foregroundStyle(isSelected ? AmberTheme.inkOnAmber : AmberTheme.amber)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(isSelected ? AmberTheme.amber : AmberTheme.dosBlack)
                        .overlay(Rectangle().stroke(AmberTheme.amber, lineWidth: 1))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.horizontal, DOSSpacing.md)
        .padding(.vertical, DOSSpacing.sm)
    }
}

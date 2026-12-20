//
//  EntryLaneView.swift
//  DOSBTS
//
//  Meals and insulin under the glucose curve, on the same time axis (DMNC-1783, DMNC-1855).
//

import SwiftUI

/// Amounts only. What was eaten or injected is in the sheet that a tap opens.
struct EntryLaneView: View {
    static let laneHeight = ChartLaneBudget.entryLane

    let entries: [ConsolidatedMarkerGroup]
    let axis: ChartTimeAxis
    let onTapGroup: (ConsolidatedMarkerGroup) -> Void

    var body: some View {
        let layout = EntryBarLayout.make(
            entries: entries,
            laneWidth: axis.plotWidth,
            maxBarHeight: Self.maxBarHeight,
            xFor: axis.x(for:)
        )

        ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(AmberTheme.amberDark)
                .frame(width: axis.plotWidth, height: 1)
                .accessibilityHidden(true)

            ForEach(layout.groups) { group in
                ForEach(group.bars) { bar in
                    barShape(bar)
                        .frame(width: EntryBarLayout.barWidth, height: bar.height)
                        .position(x: bar.x, y: bar.height / 2)
                }
                label(for: group)
            }
        }
        .frame(width: axis.totalWidth, height: Self.laneHeight, alignment: .topLeading)
        .contentShape(Rectangle())
        // One gesture for the lane: the nearest entry wins, so a thin bar is as
        // easy to hit as its label.
        .onTapGesture { location in
            if let group = layout.group(at: location.x) { onTapGroup(group) }
        }
    }

    // MARK: Private

    private static let maxBarHeight: CGFloat = 24
    private static let rowHeight: CGFloat = 13

    @ViewBuilder
    private func barShape(_ bar: EntryBarLayout.Bar) -> some View {
        Group {
            if bar.isUnquantified {
                Rectangle().stroke(AmberTheme.amberSoft, lineWidth: 1)
            } else {
                Rectangle().fill(color(bar.kind))
            }
        }
        .accessibilityHidden(true)
    }

    private func color(_ kind: EntryBarLayout.Kind) -> Color {
        switch kind {
        case .carbs: return EventMarkerType.meal.color
        case .bolus: return EventMarkerType.bolus.color
        case .basal: return EventMarkerType.basal.color
        }
    }

    /// Every kind has its own row, empty or not, so the row says as much as the colour.
    private func label(for group: EntryBarLayout.Group) -> some View {
        let height = Self.rowHeight * CGFloat(EntryBarLayout.Kind.allCases.count)

        return VStack(spacing: 0) {
            ForEach(EntryBarLayout.Kind.allCases, id: \.self) { kind in
                Text(verbatim: group.label(kind) ?? "")
                    .font(DOSTypography.mono(size: 11, weight: .semibold))
                    .foregroundStyle(color(kind))
                    .fixedSize()
                    .frame(height: Self.rowHeight)
            }
        }
        .frame(width: EntryBarLayout.maxLabelWidth, height: height)
        .position(x: group.labelX, y: Self.maxBarHeight + 2 + height / 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(for: group))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onTapGroup(group.markers) }
    }

    private func accessibilityLabel(for group: EntryBarLayout.Group) -> String {
        let amounts = EntryBarLayout.Kind.allCases.compactMap { spoken($0, in: group.markers) }
        let edge = group.edge.map { ", \($0.rawValue) than the glucose curve" } ?? ""
        return "\(amounts.joined(separator: ", ")), \(group.markers.time.toLocalTime())\(edge)"
    }

    private func spoken(_ kind: EntryBarLayout.Kind, in group: ConsolidatedMarkerGroup) -> String? {
        let entries = group.entries(kind)
        guard !entries.isEmpty else { return nil }
        let total = entries.reduce(0) { $0 + $1.rawValue }

        switch kind {
        case .bolus: return "\(total.asInsulin()) units bolus"
        case .basal: return "\(total.asInsulin()) units basal"
        case .carbs:
            let names = entries.compactMap(\.name).joined(separator: ", ")
            let unknown = entries.filter(\.isUnquantified).count
            if unknown == entries.count { return "\(names), carbs not entered" }
            let carbs = "\(names), \(Int(total.rounded())) grams carbs"
            return unknown > 0 ? "\(carbs), plus \(unknown) without carbs entered" : carbs
        }
    }
}

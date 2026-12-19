//
//  CarbBarLaneView.swift
//  DOSBTS
//
//  Carbs under the glucose curve, on the same time axis (DMNC-1783).
//

import SwiftUI

struct CarbBarLaneView: View {
    static let laneHeight = ChartLaneBudget.carbLane

    let meals: [ConsolidatedMarkerGroup]
    let axis: ChartTimeAxis
    let scoredMealEntryIds: Set<UUID>
    let onTapGroup: (ConsolidatedMarkerGroup) -> Void

    var body: some View {
        let layout = CarbBarLayout.make(
            meals: meals,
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
                        .frame(width: CarbBarLayout.barWidth, height: bar.height)
                        .position(x: bar.x, y: bar.height / 2)
                }
                label(for: group)
            }
        }
        .frame(width: axis.totalWidth, height: Self.laneHeight, alignment: .topLeading)
        .contentShape(Rectangle())
        // One gesture for the lane: the nearest bar wins, so a thin bar is as
        // easy to hit as its label.
        .onTapGesture { location in
            if let group = layout.group(at: location.x) { onTapGroup(group) }
        }
    }

    // MARK: Private

    private static let maxBarHeight: CGFloat = 36
    private static let labelHeight: CGFloat = 26

    @ViewBuilder
    private func barShape(_ bar: CarbBarLayout.Bar) -> some View {
        Group {
            if bar.isUnquantified {
                Rectangle().stroke(AmberTheme.amberSoft, lineWidth: 1)
            } else {
                Rectangle().fill(AmberTheme.amber)
            }
        }
        .accessibilityHidden(true)
    }

    private func label(for group: CarbBarLayout.Group) -> some View {
        let isScored = group.markers.markers.contains { scoredMealEntryIds.contains($0.sourceID) }
        // An edge label has no bar of its own, so it keeps clear of a neighbour's.
        let top = (group.edge == nil ? group.bars.map(\.height).max() ?? 0 : Self.maxBarHeight) + 2

        return VStack(spacing: 0) {
            // ★ marks meals with a glycemic impact score
            Text(verbatim: "\(isScored ? "★" : "")\(group.carbsLabel)")
                .font(DOSTypography.mono(size: 11, weight: .semibold))
                .foregroundStyle(AmberTheme.amber)
            Text(verbatim: group.nameLabel)
                .font(DOSTypography.micro)
                .foregroundStyle(AmberTheme.amberSoft)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(width: group.labelWidth, height: Self.labelHeight, alignment: .top)
        .position(x: group.labelX, y: top + Self.labelHeight / 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(for: group))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onTapGroup(group.markers) }
    }

    private func accessibilityLabel(for group: CarbBarLayout.Group) -> String {
        let isUnquantified = group.markers.markers.allSatisfy(\.isUnquantified)
        var carbs = isUnquantified
            ? "carbs not entered"
            : "\(Int(group.markers.markers.reduce(0) { $0 + $1.rawValue }.rounded())) grams carbs"
        if !isUnquantified, group.unknownCount > 0 {
            carbs += ", plus \(group.unknownCount) without carbs entered"
        }
        return "\(group.nameLabel), \(carbs), \(group.markers.time.toLocalTime())"
    }
}

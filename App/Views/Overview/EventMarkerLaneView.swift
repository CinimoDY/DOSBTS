//
//  EventMarkerLaneView.swift
//  DOSBTS
//

import SwiftUI

/// Insulin and exercise as bars on the chart's time axis, drawn like the carb bars
/// (`CarbBarLaneView`).
struct EventMarkerLaneView: View {
    static let laneHeight = ChartLaneBudget.doseLane

    let markerGroups: [ConsolidatedMarkerGroup]
    let axis: ChartTimeAxis
    /// Above the chart the bars stand on the lane's lower edge, so they stay next to the curve.
    let isAboveChart: Bool
    let onTapGroup: (ConsolidatedMarkerGroup) -> Void

    var body: some View {
        let layout = DoseBarLayout.make(
            entries: markerGroups,
            laneWidth: axis.plotWidth,
            laneHeight: Self.laneHeight,
            xFor: axis.x(for:)
        )

        ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(AmberTheme.amberDark)
                .frame(width: axis.plotWidth, height: 1)
                .position(x: axis.plotWidth / 2, y: y(0.5))
                .accessibilityHidden(true)

            ForEach(layout.groups) { group in
                ForEach(group.bars) { bar in
                    Rectangle()
                        .fill(color(bar.kind))
                        .frame(width: LaneSlot.barWidth, height: bar.height)
                        .position(x: bar.x, y: y(bar.height / 2))
                        .accessibilityHidden(true)
                }
                label(for: group, top: layout.labelTop)
            }
        }
        .frame(width: axis.totalWidth, height: Self.laneHeight, alignment: .topLeading)
        .contentShape(Rectangle())
        // One gesture for the lane, as for the carb bars: the nearest entry wins.
        .onTapGesture { location in
            if let group = layout.groups.group(at: location.x) { onTapGroup(group) }
        }
    }

    // MARK: Private

    private func y(_ distanceFromCurve: CGFloat) -> CGFloat {
        isAboveChart ? Self.laneHeight - distanceFromCurve : distanceFromCurve
    }

    /// The colours of the insulin on board under the curve.
    private func color(_ kind: DoseBarLayout.Kind) -> Color {
        switch kind {
        case .rapid: return AmberTheme.iobBolus
        case .basal: return AmberTheme.iobBasal
        case .exercise: return AmberTheme.cgaCyan
        }
    }

    private func label(for group: DoseBarLayout.Group, top: CGFloat) -> some View {
        let height = Self.laneHeight - top

        return VStack(spacing: 0) {
            if let edge = group.edge {
                name(edge.rawValue)
            }
            if group.rows.count == 1, group.edge == nil, let row = group.rows.first {
                // Two lines, like a meal.
                amount(row.amount)
                name(row.name)
            } else {
                ForEach(group.rows, id: \.name) { row in
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        amount(row.amount)
                        name(row.name)
                    }
                    .frame(height: DoseBarLayout.rowHeight)
                }
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(width: group.labelWidth, height: height, alignment: isAboveChart ? .bottom : .top)
        .position(x: group.labelX, y: y(top + height / 2))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(for: group))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onTapGroup(group.markers) }
    }

    private func amount(_ text: String) -> some View {
        Text(verbatim: text)
            .font(DOSTypography.mono(size: 11, weight: .semibold))
            .foregroundStyle(AmberTheme.amber)
    }

    private func name(_ text: String) -> some View {
        Text(verbatim: text)
            .font(DOSTypography.micro)
            .foregroundStyle(AmberTheme.amberSoft)
    }

    private func accessibilityLabel(for group: DoseBarLayout.Group) -> String {
        let entries = group.rows.map(\.spoken).joined(separator: ", ")
        let edge = group.edge.map { ", \($0.rawValue) than the glucose curve" } ?? ""
        return "\(entries), \(group.markers.time.toLocalTime())\(edge)"
    }
}

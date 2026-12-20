//
//  InsulinLaneView.swift
//  DOSBTS
//
//  Insulin doses beside the glucose curve, on the same time axis (DMNC-1855).
//

import SwiftUI

/// Boxes of one height on one line, with a tick at the time of each dose. How the
/// insulin wears off is in the chart itself (the insulin on board curve).
struct InsulinLaneView: View {
    static let laneHeight = ChartLaneBudget.insulinLane

    let doses: [ConsolidatedMarkerGroup]
    let axis: ChartTimeAxis
    /// Above the chart the boxes stand on the lane's lower edge, below it they hang from the upper one.
    let isAboveChart: Bool
    let onTapGroup: (ConsolidatedMarkerGroup) -> Void

    var body: some View {
        let slots = LaneSlot.make(
            ConsolidatedMarkerGroup.splitByRange(doses, width: axis.plotWidth, xFor: axis.x(for:)),
            laneWidth: axis.plotWidth,
            width: InsulinBox.width,
            xFor: axis.x(for:)
        )

        ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(AmberTheme.amberDark)
                .frame(width: axis.plotWidth, height: 1)
                .position(x: axis.plotWidth / 2, y: y(0.5))
                .accessibilityHidden(true)

            ForEach(slots) { slot in
                ForEach(Array(zip(slot.markers.markers, slot.anchors)), id: \.0.id) { dose, x in
                    Rectangle()
                        .fill(dose.type.color)
                        .frame(width: 2, height: Self.tickHeight)
                        .position(x: x, y: y(Self.tickHeight / 2))
                        .accessibilityHidden(true)
                }
                box(for: slot)
            }
        }
        .frame(width: axis.totalWidth, height: Self.laneHeight, alignment: .topLeading)
        .contentShape(Rectangle())
        // One gesture for the lane, as for the meals: the nearest dose wins.
        .onTapGesture { location in
            if let group = slots.group(at: location.x) { onTapGroup(group) }
        }
    }

    // MARK: Private

    private static let tickHeight: CGFloat = 6
    private static let boxHeight: CGFloat = 22

    private func y(_ distanceFromCurve: CGFloat) -> CGFloat {
        isAboveChart ? Self.laneHeight - distanceFromCurve : distanceFromCurve
    }

    private func box(for slot: LaneSlot) -> some View {
        let amounts = slot.markers.doseAmounts

        return HStack(spacing: InsulinBox.amountGap) {
            ForEach(amounts, id: \.type) { amount in
                HStack(spacing: InsulinBox.iconGap) {
                    Image(systemName: amount.type.icon)
                        .font(DOSTypography.mono(size: 10))
                        .frame(width: InsulinBox.iconWidth)
                    Text(verbatim: text(amount, in: slot, isFirst: amount == amounts.first, isLast: amount == amounts.last))
                        .font(DOSTypography.mono(size: 11, weight: .semibold))
                        .fixedSize()
                }
                .foregroundStyle(amount.type.color)
            }
        }
        .frame(width: slot.width, height: Self.boxHeight)
        .background(AmberTheme.dosBlack)
        .overlay(Rectangle().stroke(AmberTheme.amberDark, lineWidth: 1))
        .position(x: slot.x, y: y(Self.tickHeight + Self.boxHeight / 2))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(for: slot))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onTapGroup(slot.markers) }
    }

    /// One arrow per box, on its outer side.
    private func text(_ amount: DoseAmount, in slot: LaneSlot, isFirst: Bool, isLast: Bool) -> String {
        switch slot.edge {
        case .earlier where isFirst, .later where isLast: return slot.text(amount.label)
        default: return amount.label
        }
    }

    private func accessibilityLabel(for slot: LaneSlot) -> String {
        let amounts = slot.markers.doseAmounts
            .map { "\($0.units.asInsulin()) units \($0.type == .basal ? "basal" : "bolus")" }
            .joined(separator: ", ")
        let edge = slot.edge.map { ", \($0.rawValue) than the glucose curve" } ?? ""
        return "\(amounts), \(slot.markers.time.toLocalTime())\(edge)"
    }
}

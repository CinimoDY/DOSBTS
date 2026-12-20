//
//  MealLaneView.swift
//  DOSBTS
//
//  Carbs under the glucose curve, on the same time axis (DMNC-1783).
//

import SwiftUI

/// Amounts only. What was eaten is in the sheet that a tap opens.
struct MealLaneView: View {
    static let laneHeight = ChartLaneBudget.mealLane

    let meals: [ConsolidatedMarkerGroup]
    let axis: ChartTimeAxis
    let onTapGroup: (ConsolidatedMarkerGroup) -> Void

    var body: some View {
        let layout = MealBarLayout.make(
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

            ForEach(layout.bars) { bar in
                barShape(bar)
                    .frame(width: MealBarLayout.barWidth, height: bar.height)
                    .position(x: bar.x, y: bar.height / 2)
                    .accessibilityHidden(true)
            }
            ForEach(layout.slots) { slot in
                label(for: slot)
            }
        }
        .frame(width: axis.totalWidth, height: Self.laneHeight, alignment: .topLeading)
        .contentShape(Rectangle())
        // One gesture for the lane: the nearest meal wins, so a thin bar is as
        // easy to hit as its label.
        .onTapGesture { location in
            if let group = layout.slots.group(at: location.x) { onTapGroup(group) }
        }
    }

    // MARK: Private

    private static let maxBarHeight: CGFloat = 24
    private static let labelHeight: CGFloat = 13

    @ViewBuilder
    private func barShape(_ bar: MealBarLayout.Bar) -> some View {
        if bar.isUnquantified {
            Rectangle().stroke(AmberTheme.amberSoft, lineWidth: 1)
        } else {
            Rectangle().fill(EventMarkerType.meal.color)
        }
    }

    private func label(for slot: LaneSlot) -> some View {
        Text(verbatim: slot.text(slot.markers.carbsLabel))
            .font(DOSTypography.mono(size: 11, weight: .semibold))
            .foregroundStyle(EventMarkerType.meal.color)
            .fixedSize()
            .position(x: slot.x, y: Self.maxBarHeight + 2 + Self.labelHeight / 2)
            .accessibilityLabel(accessibilityLabel(for: slot))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onTapGroup(slot.markers) }
    }

    private func accessibilityLabel(for slot: LaneSlot) -> String {
        let meals = slot.markers.markers
        let unknown = meals.filter(\.isUnquantified).count
        var carbs = unknown == meals.count
            ? "carbs not entered"
            : "\(Int(slot.markers.carbs.rounded())) grams carbs"
        if unknown > 0, unknown < meals.count {
            carbs += ", plus \(unknown) without carbs entered"
        }
        let edge = slot.edge.map { ", \($0.rawValue) than the glucose curve" } ?? ""
        return "\(meals.compactMap(\.name).joined(separator: ", ")), \(carbs), \(slot.markers.time.toLocalTime())\(edge)"
    }
}

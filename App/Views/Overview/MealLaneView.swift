//
//  MealLaneView.swift
//  DOSBTS
//
//  Carb labels above the food that hangs from the top of the chart (DMNC-1888).
//

import SwiftUI

/// Amounts only. What was eaten is in the sheet that a tap opens.
struct MealLaneView: View {
    /// The lane reaches down over the chart's top padding, so the labels sit right on the
    /// plot and a finger has more to hit.
    static let overlap = DOSSpacing.sm

    let meals: [ConsolidatedMarkerGroup]
    let axis: ChartTimeAxis
    let onTapGroup: (ConsolidatedMarkerGroup) -> Void

    var body: some View {
        let slots = LaneSlot.make(
            ConsolidatedMarkerGroup.splitByRange(meals, width: axis.plotWidth, xFor: axis.x(for:)),
            laneWidth: axis.plotWidth,
            width: { LaneSlot.textWidth($0.carbsLabel) },
            xFor: axis.x(for:)
        )

        ZStack(alignment: .topLeading) {
            ForEach(slots) { slot in
                label(for: slot)
            }
        }
        .frame(width: axis.totalWidth, height: Self.height, alignment: .topLeading)
        .contentShape(Rectangle())
        // One gesture for the lane: the nearest meal wins.
        .onTapGesture { location in
            if let group = slots.group(at: location.x) { onTapGroup(group) }
        }
        .padding(.bottom, -Self.overlap)
        .zIndex(1)
    }

    // MARK: Private

    private static let height = ChartLaneBudget.mealLane + overlap
    private static let labelHeight: CGFloat = 13

    private func label(for slot: LaneSlot) -> some View {
        Text(verbatim: slot.text(slot.markers.carbsLabel))
            .font(DOSTypography.mono(size: 11, weight: .semibold))
            .foregroundStyle(EventMarkerType.meal.color)
            .fixedSize()
            .position(x: slot.x, y: Self.height - 2 - Self.labelHeight / 2)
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

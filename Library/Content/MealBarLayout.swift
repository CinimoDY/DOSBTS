//
//  MealBarLayout.swift
//  DOSBTS
//
//  Pure layout for the meals under the glucose curve (DMNC-1783, DMNC-1855).
//

import CoreGraphics
import Foundation

/// Bars merge only when they would touch, so two meals an hour apart stay two bars even
/// when zoomed out. Labels need more room, so neighbouring bars can share one (`LaneSlot`).
/// Meals outside the visible range have no bar: there is no curve to hang it on.
struct MealBarLayout: Equatable {
    struct Bar: Identifiable, Equatable {
        let id: String
        let x: CGFloat
        let height: CGFloat
        /// No meal in this bar has a carb amount: drawn as an empty stub.
        let isUnquantified: Bool
    }

    static let barWidth: CGFloat = 12
    static let minBarHeight: CGFloat = 3
    /// A day of small snacks must not look like a day of big meals.
    static let minFullScaleCarbs: Double = 60

    let bars: [Bar]
    let slots: [LaneSlot]

    static func make(
        meals: [ConsolidatedMarkerGroup],
        laneWidth: CGFloat,
        maxBarHeight: CGFloat,
        xFor: (Date) -> CGFloat
    ) -> MealBarLayout {
        var split = ConsolidatedMarkerGroup.splitByRange(meals, width: laneWidth, xFor: xFor)
        split.visible = ConsolidatedMarkerGroup.consolidateByOverlap(
            split.visible, xFor: xFor, estimatedWidth: { _ in barWidth }, minGap: 1
        )
        let fullScale = max(minFullScaleCarbs, split.visible.map(\.carbs).max() ?? 0)

        return MealBarLayout(
            bars: split.visible.map { group in
                Bar(
                    id: group.id,
                    x: min(max(xFor(group.time), barWidth / 2), laneWidth - barWidth / 2),
                    height: max(minBarHeight, maxBarHeight * group.carbs / fullScale),
                    isUnquantified: group.markers.allSatisfy(\.isUnquantified)
                )
            },
            slots: LaneSlot.make(
                split, laneWidth: laneWidth, width: { LaneSlot.textWidth($0.carbsLabel) }, xFor: xFor
            )
        )
    }
}

extension ConsolidatedMarkerGroup {
    var carbs: Double { markers.reduce(0) { $0 + $1.rawValue } }

    /// `60g`, `?g` or `40g+?`: unknown carbs never read as 0.
    var carbsLabel: String {
        let known = markers.filter { !$0.isUnquantified }
        if known.isEmpty { return "?g" }
        return "\(Int(carbs.rounded()))g" + (known.count < markers.count ? "+?" : "")
    }
}

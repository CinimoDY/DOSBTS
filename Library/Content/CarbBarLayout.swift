//
//  CarbBarLayout.swift
//  DOSBTS
//
//  Pure layout for the carb bars hanging under the glucose curve (DMNC-1783).
//

import CoreGraphics
import Foundation

/// Where every carb bar and its label goes. Two passes over the same walk the
/// marker lane uses (`ConsolidatedMarkerGroup.consolidateByOverlap`):
///
/// 1. **Bars** merge only when they would touch, so two meals an hour apart stay
///    two bars even when zoomed out. A merged bar shows the summed carbs.
/// 2. **Labels** need more room than bars, so neighbouring bars can share one
///    label and one tap target. Nothing is ever dropped — the label sums up and
///    the tap opens every meal in the group.
///
/// Meals before or after the visible glucose range (a sensor gap) get a label of
/// their own at that edge, without a bar: there is no curve to hang it on.
struct CarbBarLayout: Equatable {
    struct Bar: Identifiable, Equatable {
        let id: String
        let x: CGFloat
        let height: CGFloat
        /// No meal in this bar has a carb amount: drawn as an empty stub.
        let isUnquantified: Bool
    }

    enum Edge: String {
        case earlier, later
    }

    struct Group: Identifiable, Equatable {
        let markers: ConsolidatedMarkerGroup
        /// Set when these meals lie outside the visible range.
        let edge: Edge?
        let bars: [Bar]
        /// Label centre, kept far enough inside the lane not to be cut off.
        let labelX: CGFloat
        let labelWidth: CGFloat

        var id: String { markers.id }

        var carbsLabel: String {
            let known = markers.markers.filter { !$0.isUnquantified }
            guard !known.isEmpty else { return "?g" }
            let total = "\(Int(known.reduce(0) { $0 + $1.rawValue }))g"
            return unknownCount > 0 ? "\(total)+?" : total
        }

        var unknownCount: Int { markers.markers.filter(\.isUnquantified).count }

        var nameLabel: String {
            if let edge { return markers.isSingle ? edge.rawValue : "\(markers.markers.count) \(edge.rawValue)" }
            if markers.isSingle { return markers.markers.first?.name ?? "" }
            return "\(markers.markers.count) meals"
        }
    }

    static let barWidth: CGFloat = 12
    static let minLabelWidth: CGFloat = 44
    static let maxLabelWidth: CGFloat = 96
    /// A day of small snacks must not look like a day of big meals.
    static let minFullScaleCarbs: Double = 60
    static let minBarHeight: CGFloat = 3

    let groups: [Group]

    static func make(
        meals: [ConsolidatedMarkerGroup],
        laneWidth: CGFloat,
        maxBarHeight: CGFloat,
        xFor: @escaping (Date) -> CGFloat
    ) -> CarbBarLayout {
        let earlier = meals.filter { xFor($0.time) < 0 }
        let later = meals.filter { xFor($0.time) > laneWidth }
        let visible = meals.filter { (0...max(0, laneWidth)).contains(xFor($0.time)) }

        // An edge label takes the outermost slot, so labels on the curve start inside it.
        let inset = minLabelWidth / 2
        let minX = inset + (earlier.isEmpty ? 0 : minLabelWidth)
        let maxX = max(minX, laneWidth - inset - (later.isEmpty ? 0 : minLabelWidth))
        let labelX: (Date) -> CGFloat = { min(max(xFor($0), minX), maxX) }

        let barGroups = ConsolidatedMarkerGroup.consolidateByOverlap(
            visible, xFor: xFor, estimatedWidth: { _ in barWidth }, minGap: 1, minDistance: 0
        )
        let fullScale = max(minFullScaleCarbs, barGroups.map(carbs).max() ?? 0)
        let labelGroups = ConsolidatedMarkerGroup.consolidateByOverlap(
            barGroups, xFor: labelX, estimatedWidth: { _ in minLabelWidth }, minGap: 0, minDistance: 0
        )
        let centres = labelGroups.map { labelX($0.time) }

        let groups = labelGroups.enumerated().map { index, group in
            let x = centres[index]
            // No wider than the distance to the nearest neighbour or twice the
            // distance to the free space's edge, so centred labels can never overlap.
            var width = min(maxLabelWidth, 2 * (x - minX + inset), 2 * (maxX + inset - x))
            if index > 0 { width = min(width, x - centres[index - 1]) }
            if index + 1 < centres.count { width = min(width, centres[index + 1] - x) }

            let ids = Set(group.markers.map(\.id))
            let bars = barGroups.filter { $0.markers.contains { ids.contains($0.id) } }.map { bar in
                let isUnquantified = bar.markers.allSatisfy(\.isUnquantified)
                return Bar(
                    id: bar.id,
                    x: xFor(bar.time),
                    height: max(minBarHeight, maxBarHeight * carbs(bar) / fullScale),
                    isUnquantified: isUnquantified
                )
            }
            return Group(markers: group, edge: nil, bars: bars, labelX: x, labelWidth: max(minLabelWidth, width))
        }
        return CarbBarLayout(
            groups: edgeGroup(earlier, .earlier, x: inset) + groups + edgeGroup(later, .later, x: laneWidth - inset)
        )
    }

    private static func edgeGroup(_ meals: [ConsolidatedMarkerGroup], _ edge: Edge, x: CGFloat) -> [Group] {
        guard let first = meals.first else { return [] }
        let markers = ConsolidatedMarkerGroup(id: first.id, time: first.time, markers: meals.flatMap(\.markers))
        return [Group(markers: markers, edge: edge, bars: [], labelX: x, labelWidth: minLabelWidth)]
    }

    /// The group a tap at `x` means: the one whose bar or label centre is
    /// nearest, or nil when the tap is nowhere near a meal.
    func group(at x: CGFloat) -> ConsolidatedMarkerGroup? {
        let nearest = groups
            .map { group in
                (group, ([group.labelX] + group.bars.map(\.x)).map { abs($0 - x) }.min() ?? .infinity)
            }
            .min { $0.1 < $1.1 }
        guard let nearest, nearest.1 <= nearest.0.labelWidth / 2 else { return nil }
        return nearest.0.markers
    }

    private static func carbs(_ group: ConsolidatedMarkerGroup) -> Double {
        group.markers.reduce(0) { $0 + $1.rawValue }
    }
}

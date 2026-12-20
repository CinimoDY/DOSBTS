//
//  LaneSlot.swift
//  DOSBTS
//
//  Shared placement for the bars along the glucose chart: carbs, insulin, exercise.
//

import CoreGraphics
import Foundation

/// One label along the chart, with the bars it stands for. Two passes over the same walk
/// (`ConsolidatedMarkerGroup.consolidateByOverlap`):
///
/// 1. **Bars** merge only when they would touch, so two entries an hour apart stay two
///    bars even when zoomed out.
/// 2. **Labels** need more room than bars, so neighbouring bars can share one label and
///    one tap target. Nothing is ever dropped: the tap opens every entry of the slot.
///
/// Entries before or after the visible glucose range (a sensor gap) get a label of their
/// own at that edge, without a bar: there is no curve to hang it on.
struct LaneSlot: Equatable {
    static let barWidth: CGFloat = 12
    /// Low, because all labels of a lane share one line below the tallest possible bar.
    static let maxBarHeight: CGFloat = 24

    let markers: ConsolidatedMarkerGroup
    /// Set when these entries lie outside the visible range.
    let edge: ChartEdge?
    let bars: [ConsolidatedMarkerGroup]
    /// Label centre, kept far enough inside the lane not to be cut off.
    let labelX: CGFloat
    let labelWidth: CGFloat

    static func make(
        _ groups: [ConsolidatedMarkerGroup],
        laneWidth: CGFloat,
        minLabelWidth: CGFloat,
        maxLabelWidth: CGFloat,
        barWidth: (ConsolidatedMarkerGroup) -> CGFloat = { _ in barWidth },
        xFor: @escaping (Date) -> CGFloat
    ) -> [LaneSlot] {
        let (earlier, visible, later) = ConsolidatedMarkerGroup.splitByRange(groups, width: laneWidth, xFor: xFor)

        // An edge label takes the outermost slot, so labels on the curve start inside it.
        let inset = minLabelWidth / 2
        let minX = inset + (earlier == nil ? 0 : minLabelWidth)
        let maxX = max(minX, laneWidth - inset - (later == nil ? 0 : minLabelWidth))
        let labelX: (Date) -> CGFloat = { min(max(xFor($0), minX), maxX) }

        let barGroups = ConsolidatedMarkerGroup.consolidateByOverlap(
            visible, xFor: xFor, estimatedWidth: barWidth, minGap: 1
        )
        let labelGroups = ConsolidatedMarkerGroup.consolidateByOverlap(
            barGroups, xFor: labelX, estimatedWidth: { _ in minLabelWidth }, minGap: 0
        )
        let centres = labelGroups.map { labelX($0.time) }

        let slots = labelGroups.enumerated().map { index, group in
            let x = centres[index]
            // No wider than the distance to the nearest neighbour or twice the
            // distance to the free space's edge, so centred labels can never overlap.
            var width = min(maxLabelWidth, 2 * (x - minX + inset), 2 * (maxX + inset - x))
            if index > 0 { width = min(width, x - centres[index - 1]) }
            if index + 1 < centres.count { width = min(width, centres[index + 1] - x) }

            let ids = Set(group.markers.map(\.id))
            return LaneSlot(
                markers: group,
                edge: nil,
                bars: barGroups.filter { $0.markers.contains { ids.contains($0.id) } },
                labelX: x,
                labelWidth: max(minLabelWidth, width)
            )
        }

        func edgeSlot(_ group: ConsolidatedMarkerGroup?, _ edge: ChartEdge, x: CGFloat) -> [LaneSlot] {
            group.map { [LaneSlot(markers: $0, edge: edge, bars: [], labelX: x, labelWidth: minLabelWidth)] } ?? []
        }
        return edgeSlot(earlier, .earlier, x: inset) + slots + edgeSlot(later, .later, x: laneWidth - inset)
    }
}

/// A placed label that a tap can mean.
protocol LaneTapTarget {
    var markers: ConsolidatedMarkerGroup { get }
    var labelX: CGFloat { get }
    var labelWidth: CGFloat { get }
    var barCentres: [CGFloat] { get }
}

extension Array where Element: LaneTapTarget {
    /// The group a tap at `x` means: the one whose bar or label centre is
    /// nearest, or nil when the tap is nowhere near an entry.
    func group(at x: CGFloat) -> ConsolidatedMarkerGroup? {
        let nearest = map { target in
            (target, ([target.labelX] + target.barCentres).map { abs($0 - x) }.min() ?? .infinity)
        }
        .min { $0.1 < $1.1 }
        guard let nearest, nearest.1 <= nearest.0.labelWidth / 2 else { return nil }
        return nearest.0.markers
    }
}

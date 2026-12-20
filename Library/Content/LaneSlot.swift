//
//  LaneSlot.swift
//  DOSBTS
//
//  Label placement shared by the lanes around the glucose curve (DMNC-1855).
//

import CoreGraphics
import Foundation

/// One label and tap target in a chart lane. Slots never overlap and never leave the
/// lane: entries whose labels would collide share one slot, so nothing is dropped.
///
/// Entries before or after the visible glucose range (a sensor gap) get a slot of their
/// own at that edge.
struct LaneSlot: Identifiable, Equatable {
    let markers: ConsolidatedMarkerGroup
    /// Set when these entries lie outside the visible range.
    let edge: ChartEdge?
    /// Centre of the label.
    let x: CGFloat
    let width: CGFloat
    /// Where each entry sits on the time axis. Empty at an edge.
    let anchors: [CGFloat]

    var id: String { markers.id }

    /// An arrow points to entries outside the visible range.
    func text(_ amount: String) -> String {
        switch edge {
        case .earlier: return "‹\(amount)"
        case .later: return "\(amount)›"
        case nil: return amount
        }
    }

    /// One monospaced character of the 11pt label.
    static let characterWidth: CGFloat = 6.7
    static let gap: CGFloat = 5
    /// How far beside a label or an entry a tap still counts.
    static let tapReach: CGFloat = 32

    static func textWidth(_ text: String) -> CGFloat { CGFloat(text.count) * characterWidth }

    static func make(
        _ entries: ConsolidatedMarkerGroup.RangeSplit,
        laneWidth: CGFloat,
        width: (ConsolidatedMarkerGroup) -> CGFloat,
        xFor: (Date) -> CGFloat
    ) -> [LaneSlot] {
        // Room for the arrow too.
        func edgeWidth(_ group: ConsolidatedMarkerGroup) -> CGFloat { width(group) + characterWidth }
        let minX = entries.earlier.map { edgeWidth($0) + gap } ?? 0
        let maxX = laneWidth - (entries.later.map { edgeWidth($0) + gap } ?? 0)

        /// Midway between the first and last entry, but inside the lane.
        func centre(_ group: ConsolidatedMarkerGroup) -> CGFloat {
            let times = group.markers.map(\.time)
            let middle = (xFor(times.min() ?? group.time) + xFor(times.max() ?? group.time)) / 2
            let half = width(group) / 2
            return max(min(middle, maxX - half), minX + half)
        }

        // A merged label is wider and can reach its other neighbour, so repeat until all fit.
        var groups = entries.visible
        while true {
            let merged = ConsolidatedMarkerGroup.consolidateByOverlap(
                groups, centre: centre, estimatedWidth: width, minGap: gap
            )
            let isDone = merged.count == groups.count
            groups = merged
            if isDone { break }
        }

        let earlier = entries.earlier.map {
            LaneSlot(markers: $0, edge: .earlier, x: edgeWidth($0) / 2, width: edgeWidth($0), anchors: [])
        }
        let later = entries.later.map {
            LaneSlot(markers: $0, edge: .later, x: laneWidth - edgeWidth($0) / 2, width: edgeWidth($0), anchors: [])
        }
        let visible = groups.map { group in
            LaneSlot(
                markers: group, edge: nil, x: centre(group), width: width(group),
                anchors: group.markers.map { min(max(xFor($0.time), 0), laneWidth) }
            )
        }
        return [earlier].compactMap { $0 } + visible + [later].compactMap { $0 }
    }
}

extension [LaneSlot] {
    /// The entries a tap at `x` means: those whose label or place on the time axis is
    /// nearest, or nil when the tap is nowhere near one.
    func group(at x: CGFloat) -> ConsolidatedMarkerGroup? {
        // Inside a label the distance is 0, so the nearest centre or entry decides a tie.
        func distance(_ slot: LaneSlot) -> (CGFloat, CGFloat) {
            let anchor = slot.anchors.map { abs($0 - x) }.min() ?? .infinity
            let centre = abs(slot.x - x)
            return (Swift.min(Swift.max(0, centre - slot.width / 2), anchor), Swift.min(centre, anchor))
        }
        let nearest = map { (slot: $0, distance: distance($0)) }.min { $0.distance < $1.distance }
        guard let nearest, nearest.distance.0 <= LaneSlot.tapReach else { return nil }
        return nearest.slot.markers
    }
}

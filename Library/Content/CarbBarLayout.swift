//
//  CarbBarLayout.swift
//  DOSBTS
//
//  Pure layout for the carb bars hanging under the glucose curve (DMNC-1783).
//

import CoreGraphics
import Foundation

/// Where every carb bar and its label goes (`LaneSlot`). A merged bar or label shows the
/// summed carbs.
struct CarbBarLayout: Equatable {
    struct Bar: Identifiable, Equatable {
        let id: String
        let x: CGFloat
        let height: CGFloat
        /// No meal in this bar has a carb amount: drawn as an empty stub.
        let isUnquantified: Bool
    }

    struct Group: Identifiable, Equatable, LaneTapTarget {
        let markers: ConsolidatedMarkerGroup
        /// Set when these meals lie outside the visible range.
        let edge: ChartEdge?
        let bars: [Bar]
        /// Label centre, kept far enough inside the lane not to be cut off.
        let labelX: CGFloat
        let labelWidth: CGFloat

        var id: String { markers.id }
        var barCentres: [CGFloat] { bars.map(\.x) }

        var carbsLabel: String {
            let known = markers.markers.filter { !$0.isUnquantified }
            guard !known.isEmpty else { return "?g" }
            let total = "\(Int(known.reduce(0) { $0 + $1.rawValue }.rounded()))g"
            return unknownCount > 0 ? "\(total)+?" : total
        }

        var unknownCount: Int { markers.markers.filter(\.isUnquantified).count }

        var nameLabel: String {
            if let edge { return markers.isSingle ? edge.rawValue : "\(markers.markers.count) \(edge.rawValue)" }
            if markers.isSingle { return markers.markers.first?.name ?? "" }
            return "\(markers.markers.count) meals"
        }
    }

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
        let slots = LaneSlot.make(
            meals, laneWidth: laneWidth, minLabelWidth: minLabelWidth, maxLabelWidth: maxLabelWidth, xFor: xFor
        )
        let fullScale = max(minFullScaleCarbs, slots.flatMap(\.bars).map(carbs).max() ?? 0)

        return CarbBarLayout(groups: slots.map { slot in
            let bars = slot.bars.map { bar in
                Bar(
                    id: bar.id,
                    x: min(max(xFor(bar.time), 0), laneWidth),
                    height: max(minBarHeight, maxBarHeight * carbs(bar) / fullScale),
                    isUnquantified: bar.markers.allSatisfy(\.isUnquantified)
                )
            }
            return Group(markers: slot.markers, edge: slot.edge, bars: bars, labelX: slot.labelX, labelWidth: slot.labelWidth)
        })
    }

    private static func carbs(_ group: ConsolidatedMarkerGroup) -> Double {
        group.markers.reduce(0) { $0 + $1.rawValue }
    }
}

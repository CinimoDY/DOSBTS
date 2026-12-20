//
//  DoseBarLayout.swift
//  DOSBTS
//
//  Pure layout for the insulin and exercise bars along the glucose curve. They follow the
//  carb bars: same width, same label place, same merging (`LaneSlot`).
//

import CoreGraphics
import Foundation

struct DoseBarLayout: Equatable {
    /// What shares a bar. Each has its own scale: 20U of basal would flatten every bolus.
    enum Kind: CaseIterable {
        case rapid, basal, exercise

        /// The smallest amount that fills the height, so a small dose never looks big.
        var minFullScale: Double {
            switch self {
            case .rapid: return 10
            case .basal: return 20
            case .exercise: return 60
            }
        }

        func includes(_ type: EventMarkerType) -> Bool {
            switch self {
            case .rapid: return type == .bolus || type == .correction
            case .basal: return type == .basal
            case .exercise: return type == .exercise
            }
        }
    }

    struct Bar: Identifiable, Equatable {
        let id: String
        let kind: Kind
        let x: CGFloat
        let height: CGFloat
    }

    /// One type of entry in a label: "4U" "bolus". Types are never added up.
    struct Row: Equatable {
        let amount: String
        let name: String
        /// For VoiceOver.
        let spoken: String
    }

    struct Group: Identifiable, Equatable, LaneTapTarget {
        let markers: ConsolidatedMarkerGroup
        let edge: ChartEdge?
        let bars: [Bar]
        let rows: [Row]
        let labelX: CGFloat
        let labelWidth: CGFloat

        var id: String { markers.id }
        var barCentres: [CGFloat] { bars.map(\.x) }
    }

    static let labelWidth: CGFloat = 56
    static let maxLabelWidth: CGFloat = 96
    static let rowHeight: CGFloat = 13
    static let labelGap: CGFloat = 2
    static let minBarHeight: CGFloat = 3

    let groups: [Group]
    /// Where every label starts, measured from the curve's side: one line for all of them.
    let labelTop: CGFloat

    static func make(
        entries: [ConsolidatedMarkerGroup],
        laneWidth: CGFloat,
        laneHeight: CGFloat,
        xFor: @escaping (Date) -> CGFloat
    ) -> DoseBarLayout {
        func kinds(_ group: ConsolidatedMarkerGroup) -> [Kind] {
            Kind.allCases.filter { kind in group.markers.contains { kind.includes($0.type) } }
        }
        func total(_ kind: Kind, _ group: ConsolidatedMarkerGroup) -> Double {
            group.markers.filter { kind.includes($0.type) }.reduce(0) { $0 + $1.rawValue }
        }
        // A bolus and a basal of the same minute stand side by side.
        let step = LaneSlot.barWidth + 1

        let slots = LaneSlot.make(
            entries, laneWidth: laneWidth, minLabelWidth: labelWidth, maxLabelWidth: maxLabelWidth,
            barWidth: { CGFloat(max(1, kinds($0).count)) * step - 1 }, xFor: xFor
        )
        let rows = slots.map { self.rows($0.markers) }
        // A label is at least two lines high; the bars get what the tallest label leaves.
        let lines = zip(slots, rows).map { $1.count + ($0.edge == nil ? 0 : 1) }.reduce(2, max)
        let fullHeight = max(minBarHeight, min(LaneSlot.maxBarHeight, laneHeight - labelGap - CGFloat(lines) * rowHeight))
        let barGroups = slots.flatMap(\.bars)

        let groups = zip(slots, rows).map { slot, rows in
            let bars = slot.bars.flatMap { group in
                let shown = kinds(group)
                let half = (CGFloat(shown.count) * step - 1) / 2
                let centre = min(max(xFor(group.time), half), max(half, laneWidth - half))
                return shown.enumerated().map { index, kind in
                    let fullScale = max(kind.minFullScale, barGroups.map { total(kind, $0) }.max() ?? 0)
                    return Bar(
                        id: "\(group.id)-\(kind)",
                        kind: kind,
                        x: centre - half + LaneSlot.barWidth / 2 + CGFloat(index) * step,
                        height: max(minBarHeight, fullHeight * total(kind, group) / fullScale)
                    )
                }
            }
            return Group(markers: slot.markers, edge: slot.edge, bars: bars, rows: rows, labelX: slot.labelX, labelWidth: slot.labelWidth)
        }
        return DoseBarLayout(groups: groups, labelTop: fullHeight + labelGap)
    }

    /// Always in this order, at most one row a type.
    static func rows(_ group: ConsolidatedMarkerGroup) -> [Row] {
        let types: [(EventMarkerType, unit: String, name: String, spoken: String)] = [
            (.bolus, "U", "bolus", "units bolus"),
            (.correction, "U", "corr", "units correction"),
            (.basal, "U", "basal", "units basal"),
            (.exercise, "m", "sport", "minutes exercise")
        ]
        return types.compactMap { type, unit, name, spoken in
            let entries = group.markers.filter { $0.type == type }
            guard !entries.isEmpty else { return nil }
            // %g: 2.25 stays 2.25 and 4 stays 4.
            let amount = String(format: "%g", entries.reduce(0) { $0 + $1.rawValue })
            return Row(amount: amount + unit, name: name, spoken: "\(amount) \(spoken)")
        }
    }
}

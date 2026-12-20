//
//  EntryBarLayout.swift
//  DOSBTS
//
//  Pure layout for the meals and insulin under the glucose curve (DMNC-1783, DMNC-1855).
//

import CoreGraphics
import Foundation

/// Where every bar and label goes. Two passes over the same walk
/// (`ConsolidatedMarkerGroup.consolidateByOverlap`):
///
/// 1. **Bars** merge only when they would touch, so two meals an hour apart stay
///    two bars even when zoomed out. Carbs, bolus and basal never share a bar.
/// 2. **Labels** need more room than bars, so neighbouring bars can share one
///    label and one tap target. Nothing is ever dropped: the label sums up and
///    the tap opens every entry in the group.
///
/// Entries before or after the visible glucose range (a sensor gap) get a label of
/// their own at that edge, without a bar: there is no curve to hang it on.
struct EntryBarLayout: Equatable {
    /// In the order of the label rows.
    enum Kind: Int, CaseIterable {
        case carbs, bolus, basal

        init?(_ type: EventMarkerType) {
            switch type {
            case .meal: self = .carbs
            case .bolus, .correction: self = .bolus
            case .basal: self = .basal
            case .exercise: return nil
            }
        }

        /// The smallest amount that fills the height, so a day of small snacks doesn't
        /// look like a day of big meals. Each kind has its own scale: 20U of basal
        /// would flatten every bolus.
        var minFullScale: Double {
            switch self {
            case .carbs: return 60
            case .bolus: return 10
            case .basal: return 20
            }
        }
    }

    struct Bar: Identifiable, Equatable {
        let id: String
        let kind: Kind
        let x: CGFloat
        let height: CGFloat
        /// No meal in this bar has a carb amount: drawn as an empty stub.
        let isUnquantified: Bool
    }

    struct Group: Identifiable, Equatable {
        let markers: ConsolidatedMarkerGroup
        /// Set when these entries lie outside the visible range.
        let edge: ChartEdge?
        let bars: [Bar]
        /// Label centre, kept far enough inside the lane not to be cut off.
        let labelX: CGFloat

        var id: String { markers.id }

        /// An arrow points to entries outside the visible range.
        func label(_ kind: Kind) -> String? {
            guard let amount = markers.amount(kind) else { return nil }
            switch edge {
            case .earlier: return "‹\(amount)"
            case .later: return "\(amount)›"
            case nil: return amount
            }
        }
    }

    static let barWidth: CGFloat = 12
    /// Room for seven characters, the longest amount: `‹120g+?`.
    static let maxLabelWidth: CGFloat = 48
    /// One monospaced character of the 11pt label.
    static let characterWidth: CGFloat = 6.7
    static let labelGap: CGFloat = 5
    static let minBarHeight: CGFloat = 3
    /// How far beside a bar or label a tap still counts.
    static let tapReach: CGFloat = 44

    let groups: [Group]

    static func make(
        entries: [ConsolidatedMarkerGroup],
        laneWidth: CGFloat,
        maxBarHeight: CGFloat,
        xFor: @escaping (Date) -> CGFloat
    ) -> EntryBarLayout {
        let (earlier, visible, later) = ConsolidatedMarkerGroup.splitByRange(entries, width: laneWidth, xFor: xFor)

        // An edge label takes the outermost slot, so labels on the curve start inside it.
        let inset = maxLabelWidth / 2
        let minX = inset + (earlier == nil ? 0 : maxLabelWidth)
        let maxX = max(minX, laneWidth - inset - (later == nil ? 0 : maxLabelWidth))
        let labelX: (Date) -> CGFloat = { min(max(xFor($0), minX), maxX) }

        // A meal and the insulin of the same minute stand side by side.
        let step = barWidth + 1
        func width(_ group: ConsolidatedMarkerGroup) -> CGFloat { CGFloat(group.kinds.count) * step - 1 }

        let barGroups = ConsolidatedMarkerGroup.consolidateByOverlap(visible, xFor: xFor, estimatedWidth: width, minGap: 1)
        // A merged label is wider and can reach its other neighbour, so repeat until all fit.
        var labelGroups = barGroups
        while true {
            let merged = ConsolidatedMarkerGroup.consolidateByOverlap(
                labelGroups, xFor: labelX, estimatedWidth: \.labelWidth, minGap: labelGap
            )
            let isDone = merged.count == labelGroups.count
            labelGroups = merged
            if isDone { break }
        }
        let fullScale = Dictionary(uniqueKeysWithValues: Kind.allCases.map { kind in
            (kind, max(kind.minFullScale, barGroups.map { $0.total(kind) }.max() ?? 0))
        })

        func bars(_ group: ConsolidatedMarkerGroup) -> [Bar] {
            let half = width(group) / 2
            let centre = min(max(xFor(group.time), half), max(half, laneWidth - half))
            return group.kinds.enumerated().map { index, kind in
                Bar(
                    id: "\(group.id)-\(kind)",
                    kind: kind,
                    x: centre - half + barWidth / 2 + CGFloat(index) * step,
                    height: max(minBarHeight, maxBarHeight * group.total(kind) / (fullScale[kind] ?? kind.minFullScale)),
                    isUnquantified: group.entries(kind).allSatisfy(\.isUnquantified)
                )
            }
        }

        let groups = labelGroups.map { group in
            let ids = Set(group.markers.map(\.id))
            return Group(
                markers: group,
                edge: nil,
                bars: barGroups.filter { $0.markers.contains { ids.contains($0.id) } }.flatMap(bars),
                labelX: labelX(group.time)
            )
        }
        return EntryBarLayout(
            groups: edgeGroup(earlier, .earlier, x: inset) + groups + edgeGroup(later, .later, x: laneWidth - inset)
        )
    }

    private static func edgeGroup(_ entries: ConsolidatedMarkerGroup?, _ edge: ChartEdge, x: CGFloat) -> [Group] {
        entries.map { [Group(markers: $0, edge: edge, bars: [], labelX: x)] } ?? []
    }

    /// The group a tap at `x` means: the one whose bar or label centre is
    /// nearest, or nil when the tap is nowhere near an entry.
    func group(at x: CGFloat) -> ConsolidatedMarkerGroup? {
        let nearest = groups
            .map { group in
                (group, ([group.labelX] + group.bars.map(\.x)).map { abs($0 - x) }.min() ?? .infinity)
            }
            .min { $0.1 < $1.1 }
        guard let nearest, nearest.1 <= Self.tapReach else { return nil }
        return nearest.0.markers
    }
}

private extension ConsolidatedMarkerGroup {
    var kinds: [EntryBarLayout.Kind] {
        EntryBarLayout.Kind.allCases.filter { !entries($0).isEmpty }
    }

    func total(_ kind: EntryBarLayout.Kind) -> Double {
        entries(kind).reduce(0) { $0 + $1.rawValue }
    }
}

extension ConsolidatedMarkerGroup {
    /// `60g`, `?g` or `40g+?` for carbs, `4U` for insulin; nil without such an entry.
    func amount(_ kind: EntryBarLayout.Kind) -> String? {
        let entries = entries(kind)
        guard !entries.isEmpty else { return nil }
        let known = entries.filter { !$0.isUnquantified }
        let total = known.reduce(0) { $0 + $1.rawValue }

        if kind != .carbs { return "\(total.asInsulin())U" }
        if known.isEmpty { return "?g" }
        return "\(Int(total.rounded()))g" + (known.count < entries.count ? "+?" : "")
    }

    /// As wide as its longest amount, so labels only merge when their text would collide.
    var labelWidth: CGFloat {
        let characters = EntryBarLayout.Kind.allCases.compactMap { amount($0)?.count }.max() ?? 0
        return CGFloat(characters) * EntryBarLayout.characterWidth
    }

    func entries(_ kind: EntryBarLayout.Kind) -> [EventMarker] {
        markers.filter { EntryBarLayout.Kind($0.type) == kind }
    }
}

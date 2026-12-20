//
//  EventMarker.swift
//  DOSBTS
//
//  Chart event marker types shared between ChartView, EventMarkerLaneView,
//  and the unified entry/edit modal (DMNC-848).
//

import SwiftUI

// MARK: - EventMarkerType

enum EventMarkerType: Hashable {
    case meal
    case bolus
    case correction
    case basal
    case exercise

    var icon: String {
        switch self {
        case .meal: return "apple.logo"
        case .bolus: return "syringe.fill"
        case .correction: return "syringe.fill"
        case .basal: return "syringe"  // outline variant signals long-acting / steady-state
        case .exercise: return "figure.run"
        }
    }

    /// The one colour for this kind of entry, on the chart, in the Log and in the Digest.
    /// Insulin has the colours of the insulin on board curve.
    var color: Color {
        switch self {
        case .meal: return AmberTheme.amber
        case .bolus, .correction: return AmberTheme.iobBolus
        case .basal: return AmberTheme.iobBasal
        case .exercise: return AmberTheme.cgaCyan
        }
    }
}

// MARK: - EventMarker

struct EventMarker: Identifiable, Equatable {
    let id: String
    let time: Date
    let type: EventMarkerType
    let label: String
    let rawValue: Double
    let sourceID: UUID
    /// Meal name, shown under its carb bar. Nil for insulin and exercise.
    var name: String? = nil
    /// A meal logged without a carb amount. `rawValue` is 0 then, which must not
    /// read as "0g of carbs".
    var isUnquantified: Bool = false
}

// MARK: - ChartTimeAxis

/// Time → x mapping shared by the lanes above and below the glucose chart, so a
/// marker, a carb bar and the curve line up at every zoom level.
struct ChartTimeAxis {
    /// Space the chart's trailing y-axis labels take.
    static let yAxisPadding: CGFloat = 30

    let totalWidth: CGFloat
    let timeRange: ClosedRange<Date>

    var plotWidth: CGFloat { max(0, totalWidth - Self.yAxisPadding) }

    func x(for time: Date) -> CGFloat {
        let duration = timeRange.upperBound.timeIntervalSince(timeRange.lowerBound)
        guard duration > 0 else { return 0 }
        return time.timeIntervalSince(timeRange.lowerBound) / duration * plotWidth
    }

    /// The visible range: first to last reading. Today it runs 20 minutes on, for
    /// the prediction line. Without readings it is the shown day, or the last
    /// `visibleHours`, so entries still land on their real time. Never empty.
    static func range(first: Date?, last: Date?, selectedDate: Date?, visibleHours: Int, now: Date, calendar: Calendar = .current) -> ClosedRange<Date> {
        guard let first, let last else {
            guard let selectedDate else {
                return now.addingTimeInterval(-Double(max(1, visibleHours)) * 3600)...now
            }
            let day = calendar.startOfDay(for: selectedDate)
            return day...(calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86400))
        }
        let end = selectedDate == nil ? last.addingTimeInterval(20 * 60) : last
        return first...max(end, first.addingTimeInterval(60))
    }
}

// MARK: - ChartLaneBudget

/// Shares out the height the Overview has for the chart. On a small phone with
/// the treatment banner open there isn't room for everything. The curve matters
/// most: the carb bars go first, then the insulin and exercise bars.
struct ChartLaneBudget: Equatable {
    static let doseLane: CGFloat = 66
    static let carbLane: CGFloat = 54
    static let maxChart: CGFloat = 340
    /// Below this the lanes give way.
    static let comfortableChart: CGFloat = 140
    static let minChart: CGFloat = 80

    let showsDoses: Bool
    let showsCarbs: Bool
    let chartHeight: CGFloat

    init(available: CGFloat) {
        showsDoses = available >= Self.comfortableChart + Self.doseLane
        showsCarbs = available >= Self.comfortableChart + Self.doseLane + Self.carbLane
        let lanes = (showsDoses ? Self.doseLane : 0) + (showsCarbs ? Self.carbLane : 0)
        chartHeight = max(Self.minChart, min(Self.maxChart, available - lanes))
    }
}

// MARK: - Entries outside the visible range

/// Entries can lie before the first or after the last reading (a sensor gap).
/// Both lanes show them at that edge, marked as such, so none goes missing.
enum ChartEdge: String {
    case earlier, later
}

extension ConsolidatedMarkerGroup {
    /// How far past the edge still counts as on the curve: about a bar's width.
    static let edgeTolerance: CGFloat = 12

    static func splitByRange(
        _ groups: [ConsolidatedMarkerGroup], width: CGFloat, xFor: (Date) -> CGFloat
    ) -> (earlier: ConsolidatedMarkerGroup?, visible: [ConsolidatedMarkerGroup], later: ConsolidatedMarkerGroup?) {
        func merged(_ groups: [ConsolidatedMarkerGroup]) -> ConsolidatedMarkerGroup? {
            groups.first.map { ConsolidatedMarkerGroup(id: $0.id, time: $0.time, markers: groups.flatMap(\.markers)) }
        }
        let earlier = groups.filter { xFor($0.time) < -edgeTolerance }
        let later = groups.filter { xFor($0.time) > width + edgeTolerance }
        let visible = groups.filter { (-edgeTolerance...(width + edgeTolerance)).contains(xFor($0.time)) }
        return (merged(earlier), visible, merged(later))
    }
}

// MARK: - ConsolidatedMarkerGroup

struct ConsolidatedMarkerGroup: Identifiable {
    let id: String
    let time: Date
    let markers: [EventMarker]

    var isSingle: Bool { markers.count == 1 }
}

extension ConsolidatedMarkerGroup: Equatable {
    /// Identity plus markers. Merges preserve the first-in-cluster `id`
    /// (stable sheet identity), so a new entry accreting into an on-screen
    /// cluster, or an edited one, changes `markers` but NOT `id` — an id-only
    /// `==` would let SwiftUI's diff see "equal" and skip re-rendering the
    /// summed label.
    static func == (lhs: ConsolidatedMarkerGroup, rhs: ConsolidatedMarkerGroup) -> Bool {
        lhs.id == rhs.id && lhs.markers == rhs.markers
    }
}

// MARK: - InsulinType → EventMarkerType

extension InsulinType {
    /// Maps an insulin delivery type to its event marker lane representation.
    /// Extracted here so it can be unit-tested without a SwiftUI context.
    var markerType: EventMarkerType {
        switch self {
        case .basal: return .basal
        case .correctionBolus: return .correction
        case .mealBolus, .snackBolus: return .bolus
        }
    }
}

// MARK: - Pixel-overlap consolidation (single authority, DMNC-1415)

extension ConsolidatedMarkerGroup {
    /// Walk groups left-to-right (by time) and merge any that would visually collide with
    /// the previous one. `xFor` maps a time to its pixel position at the current zoom;
    /// `estimatedWidth` returns a group's footprint, centred on that position. This is the
    /// SINGLE consolidation authority (DMNC-1415): because `xFor` scales with zoom, the same
    /// markers merge when zoomed out and split when zoomed in, without a fixed time window.
    ///
    /// A merged group keeps the earlier group's `id` (so sheet identity doesn't churn across
    /// re-renders), concatenates markers, and re-anchors to the median marker time.
    static func consolidateByOverlap(
        _ groups: [ConsolidatedMarkerGroup],
        xFor: (Date) -> CGFloat,
        estimatedWidth: (ConsolidatedMarkerGroup) -> CGFloat,
        minGap: CGFloat
    ) -> [ConsolidatedMarkerGroup] {
        var visual: [ConsolidatedMarkerGroup] = []

        for group in groups.sorted(by: { $0.time < $1.time }) {
            if let last = visual.last {
                let lastX = xFor(last.time)
                let groupX = xFor(group.time)
                let mergeDistance = (estimatedWidth(last) + estimatedWidth(group)) / 2 + minGap
                if groupX - lastX < mergeDistance {
                    let merged = last.markers + group.markers
                    let sortedTimes = merged.map(\.time).sorted()
                    // Empty-markers groups shouldn't occur, but the public API
                    // stays total: fall back to the earlier group's anchor.
                    let medianTime = sortedTimes.isEmpty
                        ? last.time
                        : sortedTimes[sortedTimes.count / 2]
                    visual[visual.count - 1] = ConsolidatedMarkerGroup(
                        id: last.id,
                        time: medianTime,
                        markers: merged
                    )
                    continue
                }
            }
            visual.append(group)
        }
        return visual
    }
}

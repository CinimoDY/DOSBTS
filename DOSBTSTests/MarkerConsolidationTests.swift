//
//  MarkerConsolidationTests.swift
//  DOSBTSTests
//
//  Pins the pure pixel-overlap consolidation (the SINGLE marker consolidation
//  authority, DMNC-1415): chips split into individual markers as you zoom in
//  and merge only when their rendered chips would visually collide. Includes
//  the zoom-split regression that would have caught the old Stage-1 bug where
//  the whole day collapsed into one chip at maximum zoom-in.
//

import CoreGraphics
import Foundation
import Testing
@testable import DOSBTSApp

@Suite("Marker pixel-overlap consolidation (DMNC-1415)")
struct MarkerConsolidationTests {
    private let base = Date(timeIntervalSince1970: 1_700_000_000)

    // MARK: Helpers

    /// A single-marker group at `minute` past `base`. The group id carries the
    /// "group-" prefix that ChartView emits, matching production.
    private func singleGroup(
        _ id: String,
        minute: Double,
        type: EventMarkerType = .meal,
        value: Double = 20
    ) -> ConsolidatedMarkerGroup {
        let time = base.addingTimeInterval(minute * 60)
        let marker = EventMarker(
            id: id, time: time, type: type, label: "", rawValue: value, sourceID: UUID()
        )
        return ConsolidatedMarkerGroup(id: "group-\(id)", time: time, markers: [marker])
    }

    /// Linear time→pixel stub simulating zoom: `scale` points per minute.
    private func xFor(scale: CGFloat) -> (Date) -> CGFloat {
        { date in CGFloat(date.timeIntervalSince(base) / 60) * scale }
    }

    /// Constant-width footprint stub (content-independent) for the overlap tests.
    private func constantWidth(_ w: CGFloat) -> (ConsolidatedMarkerGroup) -> CGFloat {
        { _ in w }
    }

    private func minutes(of group: ConsolidatedMarkerGroup) -> Double {
        group.time.timeIntervalSince(base) / 60
    }

    // MARK: consolidateByOverlap — separation vs merge

    @Test("groups farther apart than width+gap stay separate")
    func fartherApartStaySeparate() {
        // width 60, gap 4 → mergeDistance (60+60)/2 + 4 = 64pt. At 1pt/min, a
        // 70-minute gap = 70pt ≥ 64 → no merge.
        let groups = [singleGroup("a", minute: 0), singleGroup("b", minute: 70)]
        let result = ConsolidatedMarkerGroup.consolidateByOverlap(
            groups, xFor: xFor(scale: 1), estimatedWidth: constantWidth(60), minGap: 4
        )
        #expect(result.count == 2)
    }

    @Test("groups closer than width+gap merge")
    func closerThanThresholdMerge() {
        // 50-minute gap = 50pt < 64 → merge.
        let groups = [singleGroup("a", minute: 0), singleGroup("b", minute: 50)]
        let result = ConsolidatedMarkerGroup.consolidateByOverlap(
            groups, xFor: xFor(scale: 1), estimatedWidth: constantWidth(60), minGap: 4
        )
        #expect(result.count == 1)
        #expect(result[0].markers.count == 2)
    }

    // MARK: merged-group identity, ordering, re-anchor

    @Test("merged group keeps the earlier id, concatenates markers in time order, re-anchors to median")
    func mergePreservesIdOrderAndMedian() {
        let groups = [
            singleGroup("a", minute: 0),
            singleGroup("b", minute: 10),
            singleGroup("c", minute: 20),
        ]
        let result = ConsolidatedMarkerGroup.consolidateByOverlap(
            groups, xFor: xFor(scale: 1), estimatedWidth: constantWidth(60), minGap: 4
        )
        #expect(result.count == 1)
        let merged = result[0]
        #expect(merged.id == "group-a")                       // earlier group's id survives
        #expect(merged.markers.map(\.id) == ["a", "b", "c"])  // concatenated in time order
        // median of [0, 10, 20] min → index count/2 = 1 → 10 min (current behavior)
        #expect(minutes(of: merged) == 10)
    }

    @Test("transitive chain merges into a single group")
    func transitiveChainMergesToOne() {
        let groups = (0..<5).map { singleGroup("m\($0)", minute: Double($0) * 10) }
        let result = ConsolidatedMarkerGroup.consolidateByOverlap(
            groups, xFor: xFor(scale: 1), estimatedWidth: constantWidth(60), minGap: 4
        )
        #expect(result.count == 1)
        #expect(result[0].markers.count == 5)
    }

    // MARK: the zoom-split regression (would have caught the old Stage-1 bug)

    @Test("same marker set merges when zoomed out and splits per-marker when zoomed in")
    func zoomSplitRegression() {
        // Five markers 10 min apart across an hour.
        let groups = (0..<5).map { singleGroup("m\($0)", minute: Double($0) * 10) }

        // Zoomed OUT (0.5pt/min): positions 0,5,10,15,20 — all within 64 → one chip.
        let zoomedOut = ConsolidatedMarkerGroup.consolidateByOverlap(
            groups, xFor: xFor(scale: 0.5), estimatedWidth: constantWidth(60), minGap: 4
        )
        #expect(zoomedOut.count == 1)
        #expect(zoomedOut[0].markers.count == 5)

        // Zoomed IN (20pt/min): positions 0,200,400,600,800 — every gap ≥ 64 →
        // one group per marker. This is the case the old fixed-window Stage 1
        // got exactly backwards (whole day → one chip at max zoom).
        let zoomedIn = ConsolidatedMarkerGroup.consolidateByOverlap(
            groups, xFor: xFor(scale: 20), estimatedWidth: constantWidth(60), minGap: 4
        )
        #expect(zoomedIn.count == 5)
        #expect(zoomedIn.allSatisfy { $0.markers.count == 1 })
    }

    @Test("empty input yields empty output")
    func emptyInputEmptyOutput() {
        let result = ConsolidatedMarkerGroup.consolidateByOverlap(
            [], xFor: xFor(scale: 1), estimatedWidth: constantWidth(60), minGap: 4
        )
        #expect(result.isEmpty)
    }

    // MARK: equality contract (stale-chip guard)

    @Test("groups with the same id but different marker counts are NOT equal (accretion must re-render)")
    func equalityIncludesMarkerCount() {
        // Merges preserve the first-in-cluster id, so a new entry accreting
        // into an on-screen cluster keeps the id but grows markers — id-only
        // equality would let SwiftUI skip re-rendering the summed label.
        let one = singleGroup("a", minute: 0)
        let two = ConsolidatedMarkerGroup(
            id: one.id, time: one.time,
            markers: one.markers + singleGroup("b", minute: 1).markers
        )
        #expect(one != two)
        #expect(one == ConsolidatedMarkerGroup(id: one.id, time: one.time.addingTimeInterval(60), markers: one.markers))
    }

    @Test("groups whose marker was edited in place are NOT equal (the chip label must re-render)")
    func equalityIncludesMarkerContents() {
        func group(units: Double) -> ConsolidatedMarkerGroup {
            let id = UUID(uuidString: "00000000-0000-0000-0000-000000000001") ?? UUID()
            let time = Date(timeIntervalSince1970: 0)
            let marker = EventMarker(id: "a", time: time, type: .bolus, label: "\(units)U", rawValue: units, sourceID: id)
            return ConsolidatedMarkerGroup(id: "a", time: time, markers: [marker])
        }
        #expect(group(units: 10) == group(units: 10))
        #expect(group(units: 10) != group(units: 1))
    }

    // MARK: merge distance uses the average of the two half-widths (design pin)

    @Test("merge threshold is the average of the two chips' widths plus gap")
    func mergeThresholdAveragesWidths() {
        // wide=100, narrow=40, gap=4 → mergeDistance (100+40)/2 + 4 = 74pt.
        let wide = singleGroup("wide", minute: 0)
        func widthByContent(_ g: ConsolidatedMarkerGroup) -> CGFloat {
            g.id == "group-wide" ? 100 : 40
        }

        // 70pt apart (< 74) → merge.
        let merged = ConsolidatedMarkerGroup.consolidateByOverlap(
            [wide, singleGroup("narrow", minute: 70)],
            xFor: xFor(scale: 1), estimatedWidth: widthByContent, minGap: 4
        )
        #expect(merged.count == 1)

        // 80pt apart (≥ 74) → separate.
        let separate = ConsolidatedMarkerGroup.consolidateByOverlap(
            [wide, singleGroup("narrow", minute: 80)],
            xFor: xFor(scale: 1), estimatedWidth: widthByContent, minGap: 4
        )
        #expect(separate.count == 2)
    }
}

// MARK: - Carb bars (DMNC-1783)

@Suite("Carb bar layout (DMNC-1783)")
struct CarbBarLayoutTests {
    private let base = Date(timeIntervalSince1970: 1_700_000_000)

    private func meal(_ id: String, minute: Double, carbs: Double?) -> ConsolidatedMarkerGroup {
        let time = base.addingTimeInterval(minute * 60)
        let marker = EventMarker(
            id: id, time: time, type: .meal, label: "", rawValue: carbs ?? 0, sourceID: UUID(),
            name: "Food \(id)", isUnquantified: carbs == nil
        )
        return ConsolidatedMarkerGroup(id: "group-\(id)", time: time, markers: [marker])
    }

    private func layout(_ meals: [ConsolidatedMarkerGroup], scale: CGFloat = 1, width: CGFloat = 400) -> CarbBarLayout {
        CarbBarLayout.make(meals: meals, laneWidth: width, maxBarHeight: 60) {
            CGFloat($0.timeIntervalSince(base) / 60) * scale
        }
    }

    @Test("bar height is proportional to carbs, with 60g as the smallest full scale")
    func heights() {
        let small = layout([meal("a", minute: 100, carbs: 30), meal("b", minute: 300, carbs: 15)])
        #expect(small.groups.flatMap(\.bars).map(\.height) == [30, 15])

        let big = layout([meal("a", minute: 100, carbs: 120), meal("b", minute: 300, carbs: 30)])
        #expect(big.groups.flatMap(\.bars).map(\.height) == [60, 15])
    }

    @Test("close meals keep their own bars but share one label")
    func sharedLabel() {
        let result = layout([meal("a", minute: 100, carbs: 20), meal("b", minute: 130, carbs: 40)])
        #expect(result.groups.count == 1)
        #expect(result.groups[0].bars.map(\.x) == [100, 130])
        #expect(result.groups[0].carbsLabel == "60g")
        #expect(result.groups[0].nameLabel == "2 meals")
    }

    @Test("bars that would touch merge into one summed bar")
    func touchingBarsMerge() {
        let result = layout([meal("a", minute: 100, carbs: 20), meal("b", minute: 105, carbs: 40)])
        #expect(result.groups.flatMap(\.bars).count == 1)
        #expect(result.groups[0].bars[0].height == 60)
    }

    @Test("zooming in splits a shared label")
    func zoomSplits() {
        let meals = [meal("a", minute: 30, carbs: 20), meal("b", minute: 60, carbs: 40)]
        #expect(layout(meals, scale: 1).groups.count == 1)
        #expect(layout(meals, scale: 4).groups.map(\.nameLabel) == ["Food a", "Food b"])
    }

    @Test("a meal without carbs is marked unknown, not 0g")
    func unknownCarbs() {
        let result = layout([meal("a", minute: 100, carbs: nil), meal("b", minute: 300, carbs: 0)])
        #expect(result.groups.map(\.carbsLabel) == ["?g", "0g"])
        #expect(result.groups.flatMap(\.bars).map(\.isUnquantified) == [true, false])
        #expect(result.groups.flatMap(\.bars).allSatisfy { $0.height == CarbBarLayout.minBarHeight })
    }

    @Test("labels stay inside the lane and never overlap")
    func labelsFit() {
        for scale in stride(from: 0.1, through: 3, by: 0.1) {
            let width = CGFloat(720 * scale)
            let meals = [1.0, 40, 95, 130, 300, 330, 610, 719].map { meal("\($0)", minute: $0, carbs: 20) }
            let groups = layout(meals, scale: scale, width: width).groups
            for group in groups {
                #expect(group.labelX - group.labelWidth / 2 >= -0.01)
                #expect(group.labelX + group.labelWidth / 2 <= width + 0.01)
            }
            for (left, right) in zip(groups, groups.dropFirst()) {
                #expect(left.labelX + left.labelWidth / 2 <= right.labelX - right.labelWidth / 2 + 0.01)
            }
        }
    }

    @Test("a shared label says when some of its meals have no carbs")
    func mixedUnknownCarbs() {
        let result = layout([meal("a", minute: 100, carbs: 40), meal("b", minute: 120, carbs: nil)])
        #expect(result.groups.map(\.carbsLabel) == ["40g+?"])
        #expect(result.groups[0].unknownCount == 1)
    }

    @Test("meals outside the visible range sit at the edge, without a bar or a say in the scale")
    func mealsOutsideRange() {
        let result = layout([
            meal("a", minute: -200, carbs: 240), meal("b", minute: -90, carbs: 10),
            meal("c", minute: 5, carbs: 30), meal("d", minute: 500, carbs: 20),
        ])
        #expect(result.groups.map(\.nameLabel) == ["2 earlier", "Food c", "later"])
        #expect(result.groups.map(\.carbsLabel) == ["250g", "30g", "20g"])
        #expect(result.groups.map(\.bars.count) == [0, 1, 0])
        #expect(result.groups[1].bars[0].height == 30)
        #expect(result.groups.group(at: 30)?.markers.count == 2)
        // A bar at the very edge still gets its own tap.
        #expect(result.groups.group(at: 5)?.id == "group-c")
        for (left, right) in zip(result.groups, result.groups.dropFirst()) {
            #expect(left.labelX + left.labelWidth / 2 <= right.labelX - right.labelWidth / 2 + 0.01)
        }
    }

    @Test("a tap picks the nearest meal and ignores empty space")
    func taps() {
        let result = layout([meal("a", minute: 50, carbs: 20), meal("b", minute: 300, carbs: 40)])
        #expect(result.groups.group(at: 60)?.id == "group-a")
        #expect(result.groups.group(at: 290)?.id == "group-b")
        #expect(result.groups.group(at: 175) == nil)
        #expect(layout([]).groups.group(at: 10) == nil)
    }

    @Test("a meal just past the last reading keeps its bar at the edge")
    func mealJustOutside() {
        let result = layout([meal("a", minute: 405, carbs: 30)])
        #expect(result.groups.map(\.edge) == [nil])
        #expect(result.groups[0].bars.map(\.x) == [400])
    }

    @Test("doses outside the range are split off, merged per edge, and none is lost")
    func splitByRange() {
        let groups = [meal("a", minute: -60, carbs: 1), meal("b", minute: -30, carbs: 1), meal("c", minute: 100, carbs: 1), meal("d", minute: 500, carbs: 1)]
        let split = ConsolidatedMarkerGroup.splitByRange(groups, width: 400) { CGFloat($0.timeIntervalSince(base) / 60) }
        #expect(split.earlier?.markers.map(\.id) == ["a", "b"])
        #expect(split.visible.map(\.id) == ["group-c"])
        #expect(split.later?.markers.map(\.id) == ["d"])
    }

    @Test("the visible range follows the readings, and falls back to the shown time without any")
    func visibleRange() {
        func range(_ first: Date?, _ last: Date?, _ selected: Date?) -> ClosedRange<Date> {
            ChartTimeAxis.range(first: first, last: last, selectedDate: selected, visibleHours: 3, now: base)
        }
        let start = base.addingTimeInterval(-7200)
        // Today leaves room for the 20-minute prediction; a past day ends at its last reading.
        #expect(range(start, base, nil) == start...base.addingTimeInterval(1200))
        #expect(range(start, base, base) == start...base)
        #expect(range(base, base, base) == base...base.addingTimeInterval(60))
        #expect(range(nil, nil, nil) == base.addingTimeInterval(-3 * 3600)...base)
        let day = Calendar.current.startOfDay(for: base)
        #expect(range(nil, nil, base).lowerBound == day)
        #expect(range(nil, nil, base).contains(base))
    }

    @Test("when space is short the carb bars go first, then the insulin bars, never the curve")
    func laneBudget() {
        let full = ChartLaneBudget(available: 400)
        #expect(full.showsDoses && full.showsCarbs && full.chartHeight == 280)
        let tight = ChartLaneBudget(available: 255)
        #expect(tight.showsDoses && !tight.showsCarbs && tight.chartHeight == 189)
        let tiny = ChartLaneBudget(available: 190)
        #expect(!tiny.showsDoses && !tiny.showsCarbs && tiny.chartHeight == 190)
        for available in stride(from: CGFloat(80), through: 600, by: 1) {
            let budget = ChartLaneBudget(available: available)
            let used = budget.chartHeight + (budget.showsDoses ? 66 : 0) + (budget.showsCarbs ? 54 : 0)
            #expect(used <= available)
        }
    }

    @Test("markers and bars share one time axis")
    func timeAxis() {
        let axis = ChartTimeAxis(totalWidth: 430, timeRange: base...base.addingTimeInterval(3600))
        #expect(axis.x(for: base) == 0)
        #expect(axis.x(for: base.addingTimeInterval(1800)) == 200)
        #expect(ChartTimeAxis(totalWidth: 430, timeRange: base...base).x(for: base) == 0)
    }
}

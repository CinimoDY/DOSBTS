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

// MARK: - Lanes around the chart (DMNC-1783, DMNC-1855)

@Suite("Chart lanes")
struct ChartLaneTests {
    private let base = Date(timeIntervalSince1970: 1_700_000_000)

    private func entry(_ id: String, _ type: EventMarkerType, _ value: Double?, minute: Double) -> ConsolidatedMarkerGroup {
        let time = base.addingTimeInterval(minute * 60)
        let marker = EventMarker(
            id: id, time: time, type: type, label: "", rawValue: value ?? 0, sourceID: UUID(), isUnquantified: value == nil
        )
        return ConsolidatedMarkerGroup(id: "group-\(id)", time: time, markers: [marker])
    }

    private func meal(_ id: String, minute: Double, carbs: Double?) -> ConsolidatedMarkerGroup {
        entry(id, .meal, carbs, minute: minute)
    }

    private func boxes(_ doses: [ConsolidatedMarkerGroup], scale: CGFloat = 1, width: CGFloat = 400) -> [LaneSlot] {
        let xFor: (Date) -> CGFloat = { CGFloat($0.timeIntervalSince(base) / 60) * scale }
        return LaneSlot.make(
            ConsolidatedMarkerGroup.splitByRange(doses, width: width, xFor: xFor),
            laneWidth: width, width: InsulinBox.width, xFor: xFor
        )
    }

    private func mealSlots(_ meals: [ConsolidatedMarkerGroup], scale: CGFloat = 1, width: CGFloat = 400) -> [LaneSlot] {
        let xFor: (Date) -> CGFloat = { CGFloat($0.timeIntervalSince(base) / 60) * scale }
        return LaneSlot.make(
            ConsolidatedMarkerGroup.splitByRange(meals, width: width, xFor: xFor),
            laneWidth: width, width: { LaneSlot.textWidth($0.carbsLabel) }, xFor: xFor
        )
    }

    private func labels(_ slots: [LaneSlot]) -> [String] { slots.map { $0.text($0.markers.carbsLabel) } }

    // MARK: Meals

    @Test("close meals share one label, midway between them")
    func sharedLabel() {
        let result = mealSlots([meal("a", minute: 100, carbs: 20), meal("b", minute: 120, carbs: 40)])
        #expect(result.map(\.x) == [110])
        #expect(labels(result) == ["60g"])
    }

    @Test("zooming in splits a shared label")
    func zoomSplits() {
        let meals = [meal("a", minute: 30, carbs: 20), meal("b", minute: 50, carbs: 40)]
        #expect(labels(mealSlots(meals, scale: 1)) == ["60g"])
        #expect(labels(mealSlots(meals, scale: 4)) == ["20g", "40g"])
    }

    @Test("a meal without carbs is marked unknown, not 0g")
    func unknownCarbs() {
        #expect(labels(mealSlots([meal("a", minute: 100, carbs: nil), meal("b", minute: 300, carbs: 0)])) == ["?g", "0g"])
    }

    @Test("a shared label says when some of its meals have no carbs")
    func mixedUnknownCarbs() {
        #expect(labels(mealSlots([meal("a", minute: 100, carbs: 40), meal("b", minute: 120, carbs: nil)])) == ["40g+?"])
    }

    @Test("meals outside the visible range sit at the edge")
    func outsideRange() {
        let result = mealSlots([
            meal("a", minute: -200, carbs: 200), meal("b", minute: -90, carbs: 40),
            meal("c", minute: 5, carbs: 30), meal("d", minute: 500, carbs: 20),
        ])
        #expect(labels(result) == ["‹240g", "30g", "20g›"])
        #expect(result.group(at: 25)?.markers.count == 2)
        // A meal at the very edge still gets its own tap.
        #expect(result.group(at: 5)?.id == "group-c")
    }

    @Test("a meal just past the last reading keeps its label at the edge")
    func mealJustOutside() {
        #expect(mealSlots([meal("a", minute: 405, carbs: 30)]).map(\.edge) == [nil])
    }

    // MARK: Insulin

    @Test("a box sums up bolus and basal apart, and corrections count as bolus")
    func doseAmounts() {
        let result = boxes([
            entry("d", .basal, 20, minute: 101), entry("b", .bolus, 4, minute: 100), entry("c", .correction, 1.25, minute: 100),
        ])
        #expect(result.count == 1)
        #expect(result[0].markers.doseAmounts == [DoseAmount(type: .bolus, units: 5.25), DoseAmount(type: .basal, units: 20)])
        #expect(result[0].markers.doseAmounts.map(\.label) == ["\(5.25.asInsulin())U", "\(20.0.asInsulin())U"])
        // The sheet gets every dose.
        #expect(result.group(at: 100)?.markers.count == 3)
    }

    @Test("a shared box keeps the time of each dose")
    func sharedBox() {
        let result = boxes([entry("a", .bolus, 4, minute: 100), entry("b", .bolus, 5, minute: 120)])
        #expect(result.map(\.x) == [110])
        #expect(result.map(\.anchors) == [[100, 120]])
    }

    @Test("a tap inside a wide box means that box, not a narrow neighbour with a nearer centre")
    func tapInsideWideBox() {
        let wide = [entry("a", .bolus, 12.25, minute: 100), entry("b", .basal, 20, minute: 100)]
        let half = boxes(wide)[0].width / 2
        let result = boxes(wide + [entry("c", .bolus, 1, minute: 100 + half + 30)])
        #expect(result.count == 2)
        #expect(result.group(at: 100 + half - 1)?.markers.count == 2)
    }

    // MARK: Both

    @Test("labels stay inside the lane and never overlap, and no entry is lost")
    func labelsFit() {
        let minutes = [-90, 1.0, 40, 95, 130, 300, 330, 610, 719, 900]
        // From the narrowest phone (345pt) up.
        for scale in stride(from: 0.48, through: 3, by: 0.08) {
            let width = CGFloat(720 * scale)
            let lanes = [
                mealSlots(minutes.map { meal("m\($0)", minute: $0, carbs: 20) }, scale: scale, width: width),
                boxes(minutes.map { entry("i\($0)", $0 == 40 ? .basal : .bolus, 4, minute: $0) }, scale: scale, width: width),
            ]
            for slots in lanes {
                #expect(slots.flatMap(\.markers.markers).count == minutes.count)
                #expect(slots.allSatisfy { $0.x - $0.width / 2 >= -0.001 && $0.x + $0.width / 2 <= width + 0.001 })
                #expect(zip(slots, slots.dropFirst()).allSatisfy { $0.x + $0.width / 2 < $1.x - $1.width / 2 })
            }
        }
    }

    @Test("a tap picks the nearest entry, also a little beside it, and ignores empty space")
    func taps() {
        let result = mealSlots([meal("a", minute: 50, carbs: 20), meal("b", minute: 300, carbs: 4)])
        #expect(result.group(at: 60)?.id == "group-a")
        #expect(result.group(at: 270)?.id == "group-b")
        #expect(result.group(at: 175) == nil)
        #expect([LaneSlot]().group(at: 10) == nil)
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

    @Test("when space is short the context gives way first, then the meals, then the insulin, never the curve")
    func laneBudget() {
        let full = ChartLaneBudget(available: 300, hasContext: true)
        #expect(full.showsContext && full.showsMeals && full.showsInsulin && full.chartHeight == 218)
        #expect(ChartLaneBudget(available: 300, hasContext: false).chartHeight == 236)
        let tight = ChartLaneBudget(available: 210, hasContext: true)
        #expect(!tight.showsContext && tight.showsMeals && tight.showsInsulin && tight.chartHeight == 146)
        let tighter = ChartLaneBudget(available: 200, hasContext: true)
        #expect(!tighter.showsMeals && tighter.showsInsulin && tighter.chartHeight == 160)
        let tiny = ChartLaneBudget(available: 170, hasContext: true)
        #expect(!tiny.showsMeals && !tiny.showsInsulin && tiny.chartHeight == 170)
        #expect(ChartLaneBudget(available: 600, hasContext: true).chartHeight == ChartLaneBudget.maxChart)
        for available in stride(from: CGFloat(80), through: 600, by: 1) {
            let budget = ChartLaneBudget(available: available, hasContext: true)
            let lanes = (budget.showsMeals ? ChartLaneBudget.mealLane : 0) + (budget.showsInsulin ? ChartLaneBudget.insulinLane : 0)
                + (budget.showsContext ? ChartLaneBudget.contextStrip : 0)
            #expect(budget.chartHeight + lanes <= available)
        }
    }

    @Test("the lanes and the curve share one time axis")
    func timeAxis() {
        let axis = ChartTimeAxis(totalWidth: 430, timeRange: base...base.addingTimeInterval(3600))
        #expect(axis.x(for: base) == 0)
        #expect(axis.x(for: base.addingTimeInterval(1800)) == 200)
        #expect(axis.date(at: 200) == base.addingTimeInterval(1800))
        #expect(ChartTimeAxis(totalWidth: 430, timeRange: base...base).x(for: base) == 0)
    }
}

// MARK: - Food on the chart (DMNC-1888)

@Suite("Food absorption (DMNC-1888)")
struct FoodAbsorptionTests {
    private let base = Date(timeIntervalSince1970: 1_700_000_000)
    private func at(_ minutes: Double) -> Date { base.addingTimeInterval(minutes * 60) }
    private func portion(_ minutes: Double, _ grams: Double) -> CarbPortion { CarbPortion(time: at(minutes), grams: grams) }
    private func meal(_ minutes: Double, _ grams: Double?) -> MealEntry {
        MealEntry(id: UUID(), timestamp: at(minutes), mealDescription: "x", carbsGrams: grams)
    }

    /// Four hours on 400 pt.
    private var axis: ChartTimeAxis { ChartTimeAxis(totalWidth: 430, timeRange: base...at(240)) }

    @Test("all is left when eaten, half after 90 minutes, nothing after 3 hours, and it only falls")
    func curve() {
        #expect(CarbAbsorption.remainingFraction(after: 0, duration: 3 * 3600) == 1)
        #expect(CarbAbsorption.remainingFraction(after: 90 * 60, duration: 3 * 3600) == 0.5)
        #expect(CarbAbsorption.remainingFraction(after: 180 * 60, duration: 3 * 3600) == 0)
        let steps = stride(from: 0.0, through: 200, by: 1).map { CarbAbsorption.remainingFraction(after: $0 * 60, duration: 3 * 3600) }
        #expect(zip(steps, steps.dropFirst()).allSatisfy { $0 >= $1 })
    }

    @Test("meals add up, and food not eaten yet doesn't count")
    func sum() {
        let portions = [portion(0, 40), portion(90, 30), portion(200, 50)]
        #expect(CarbAbsorption.remaining(of: portions, at: at(90)) == 50)
        #expect(CarbAbsorption.remaining(of: portions, at: at(-1)) == 0)
    }

    @Test("sugar is fast, much fat and protein is slow, and anything unknown stays at 3 hours")
    func speed() {
        func speed(_ carbs: Double?, protein: Double? = nil, fat: Double? = nil, fiber: Double? = nil, sugar: Double? = nil) -> AbsorptionSpeed {
            AbsorptionSpeed(carbs: carbs, nutrients: FoodNutrients(proteinG: protein, fatG: fat, fiberG: fiber, sugarG: sugar))
        }
        #expect(speed(22, protein: 1, fat: 0, sugar: 21) == .fast) // juice
        #expect(speed(22, protein: 1, fat: 0, fiber: 5, sugar: 21) == .normal)
        #expect(speed(23, protein: 1, fat: 0, sugar: 12) == .normal) // banana
        #expect(speed(30, protein: 4, fat: 17, sugar: 29) == .normal) // chocolate
        #expect(speed(90, protein: 35, fat: 30, sugar: 8) == .slow) // pizza
        #expect(speed(10, protein: 80) == .slow)
        #expect(AbsorptionSpeed(carbs: 40, nutrients: nil) == .normal)
        #expect(speed(22, sugar: 22) == .normal)
        #expect(speed(22, protein: 0, fat: 0) == .normal)
        #expect(speed(nil, protein: 0, fat: 0, sugar: 0) == .normal)
        #expect(speed(0, protein: 0, fat: 0, sugar: 0) == .normal)
    }

    @Test("each meal is absorbed at its own speed, on the label and in the shape")
    func ownSpeed() {
        let juice = MealEntry(id: UUID(), timestamp: at(0), mealDescription: "Juice", carbsGrams: 40, proteinGrams: 0, fatGrams: 0, sugarGrams: 40)
        let pizza = MealEntry(id: UUID(), timestamp: at(0), mealDescription: "Pizza", carbsGrams: 40, proteinGrams: 35, fatGrams: 30)
        #expect([juice].foodLeftLabel(at: at(30)) == "~20g")
        #expect([juice].foodLeftLabel(at: at(61)) == nil)
        #expect([pizza].foodLeftLabel(at: at(150)) == "~20g")
        #expect([juice, pizza, meal(0, 40)].foodLeftLabel(at: at(90)) == "~53g")

        // The drip ends in the same shape for a slow meal.
        let slow = [pizza].carbPortions[0]
        let layout = FoodShapeLayout(portions: [slow], axis: axis, plotHeight: 200)
        #expect(layout.drippingBars(slow, onto: [], progress: 1) == layout.bars([slow]))
    }

    @Test("the label says about, never 0 for unknown carbs, and nothing when nothing is left")
    func label() {
        #expect([meal(0, 40)].foodLeftLabel(at: at(90)) == "~20g")
        #expect([meal(0, 40), meal(60, nil)].foodLeftLabel(at: at(90)) == "~20g+?")
        #expect([meal(60, nil)].foodLeftLabel(at: at(90)) == "?g")
        #expect([meal(0, 40), meal(0, nil)].foodLeftLabel(at: at(181)) == nil)
        #expect([meal(100, 40)].foodLeftLabel(at: at(90)) == nil)
    }

    @Test("bars hang from the top on a fixed scale that only a lot of food stretches")
    func bars() {
        let layout = FoodShapeLayout(portions: [portion(60, 50)], axis: axis, plotHeight: 200)
        let bars = layout.bars([portion(60, 50)])
        #expect(layout.fullScale == 100)
        #expect(bars.allSatisfy { $0.minY == 0 && $0.maxX <= axis.plotWidth })
        // 50 g of 100 on 30% of 200 pt.
        #expect(abs((bars.first?.height ?? 0) - 30) < 0.5)
        #expect(abs((bars.first?.minX ?? 0) - 100) <= 4)
        let feast = [portion(0, 90), portion(1, 90)]
        #expect(FoodShapeLayout(portions: feast, axis: axis, plotHeight: 200).fullScale > 175)
        #expect(FoodShapeLayout(portions: feast, axis: axis, plotHeight: 200).bars(feast).allSatisfy { $0.height <= 60.001 })
    }

    @Test("food from before the chart still hangs at its left edge")
    func leadIn() {
        let early = [portion(-60, 50)]
        #expect(FoodShapeLayout(portions: early, axis: axis, plotHeight: 200).bars(early).first?.minX == 0)
        // Only what is left of it at the edge counts for the scale.
        #expect(FoodShapeLayout(portions: [portion(-120, 140)], axis: axis, plotHeight: 200).fullScale == 100)
    }

    @Test("a logged meal drips down at its own place and ends as exactly its part of the shape")
    func drip() {
        let others = [portion(0, 40)]
        let new = portion(60, 50)
        let layout = FoodShapeLayout(portions: others + [new], axis: axis, plotHeight: 200)
        #expect(layout.drippingBars(new, onto: others, progress: 0).isEmpty)

        // First only the drip, and never anything before the meal.
        let drip = layout.drippingBars(new, onto: others, progress: 0.3)
        #expect(!drip.isEmpty && drip.allSatisfy { $0.minX > 95 && $0.maxX < 120 })
        for step in 0...20 {
            #expect(layout.drippingBars(new, onto: others, progress: Double(step) / 20).allSatisfy { $0.minX > 95 })
        }

        let landed = layout.drippingBars(new, onto: others, progress: 1)
        for bar in layout.bars(others + [new]) where bar.minX > 102 && bar.height > 1.5 {
            let end = landed.first { $0.minX == bar.minX }?.maxY ?? layout.bars(others).first { $0.minX == bar.minX }?.maxY
            #expect(abs((end ?? 0) - bar.maxY) < 1.01)
        }
        let edge = landed.first?.maxY ?? 0
        #expect(abs(layout.arrival(of: new, onto: others).y - edge) < 1)
    }

    @Test("a meal at the very edge of the plot still has a whole drip inside it")
    func dripAtEdge() {
        let new = portion(239, 10)
        let bars = FoodShapeLayout(portions: [new], axis: axis, plotHeight: 200).drippingBars(new, onto: [], progress: 0.35)
        #expect(bars.count >= 3 && bars.allSatisfy { $0.maxX <= axis.plotWidth })
    }

    @Test("a rising dose never moves the curve before it, also when it changes the scale")
    func rise() {
        let dates = stride(from: 0.0, through: 240, by: 1).map { at($0) }
        let before = dates.map { IOBPoint(date: $0, total: 2, basal: 0.5) }
        let after = dates.map { IOBPoint(date: $0, total: $0 >= at(200) ? 6 : 2, basal: 0.5) }
        let layout = InsulinRiseLayout(before: before, after: after, doseTime: at(200), axis: axis, fullHeight: 60)

        for step in 0...20 {
            let past = zip(dates, layout.columns(progress: Double(step) / 20)).filter { $0.0 < at(200) }
            #expect(past.allSatisfy { abs($0.1.total - 20) < 0.01 && abs($0.1.basal - 5) < 0.01 })
        }
        #expect(abs((layout.columns(progress: 0).last?.total ?? 0) - 20) < 0.01)
        #expect(abs((layout.columns(progress: 1).last?.total ?? 0) - 60) < 0.01)
        #expect(abs(layout.arrival(inBasal: false).height - 60) < 0.01)
        #expect(abs(layout.arrival(inBasal: true).height - 5) < 0.01)
        // Past the last reading's range it arrives at the edge.
        #expect(InsulinRiseLayout(before: before, after: after, doseTime: at(300), axis: axis, fullHeight: 60).arrival(inBasal: false).x == axis.plotWidth)
    }

    @Test("only doses logged now that still work rise into the curve")
    func risingDoses() {
        var state: DirectState = AppState(defaults: makeTestDefaults())
        func dose(_ hoursAgo: Double) -> InsulinDelivery {
            let time = Date().addingTimeInterval(-hoursAgo * 3600)
            return InsulinDelivery(id: UUID(), starts: time, ends: time, units: 4, type: .mealBolus)
        }
        let old = dose(20), new = dose(0)
        directReducer(state: &state, action: .addInsulinDelivery(insulinDeliveryValues: [old, new]))
        #expect(state.risingDoseIDs == [new.id])
        directReducer(state: &state, action: .doseRisePlayed)
        #expect(state.risingDoseIDs.isEmpty)
        directReducer(state: &state, action: .addInsulinDelivery(insulinDeliveryValues: [new]))
        directReducer(state: &state, action: .setAppState(appState: .background))
        #expect(state.risingDoseIDs.isEmpty)
        state.selectedDate = Date().addingTimeInterval(-86400)
        directReducer(state: &state, action: .addInsulinDelivery(insulinDeliveryValues: [new]))
        #expect(state.risingDoseIDs.isEmpty)
    }

    @Test("sleep joins short breaks and sources, and leaves out time awake or in bed")
    func sleep() {
        func sample(_ start: Double, _ end: Double, _ stage: SleepSample.Stage) -> SleepSample {
            SleepSample(start: at(start), end: at(end), stage: stage)
        }
        let spans = SleepTimeline.spans([
            sample(0, 500, .inBed), sample(20, 60, .core), sample(10, 40, .unspecified), sample(63, 100, .deep),
            sample(100, 130, .awake), sample(130, 200, .rem),
        ])
        #expect(spans == [DateInterval(start: at(10), end: at(100)), DateInterval(start: at(130), end: at(200))])
    }

    @Test("only a meal logged now drops in, and sleep for another day is ignored")
    func reducer() {
        var state: DirectState = AppState(defaults: makeTestDefaults())
        func add(_ meal: MealEntry) { directReducer(state: &state, action: .addMealEntry(mealEntryValues: [meal])) }
        let now = Date()
        add(MealEntry(id: UUID(), timestamp: now, mealDescription: "import", carbsGrams: 30, isImported: true))
        add(MealEntry(id: UUID(), timestamp: now.addingTimeInterval(-5 * 3600), mealDescription: "old", carbsGrams: 30))
        add(MealEntry(id: UUID(), timestamp: now, mealDescription: "unknown", carbsGrams: nil))
        #expect(state.droppingMealID == nil)
        let logged = MealEntry(id: UUID(), timestamp: now, mealDescription: "now", carbsGrams: 30)
        add(logged)
        #expect(state.droppingMealID == logged.id)
        directReducer(state: &state, action: .mealDropPlayed)
        #expect(state.droppingMealID == nil)
        add(logged)
        directReducer(state: &state, action: .setSelectedReportType(reportType: .glucose))
        #expect(state.droppingMealID == nil)

        let span = DateInterval(start: now, duration: 60)
        directReducer(state: &state, action: .setSleepSpans(spans: [span], selectedDate: now.addingTimeInterval(-86400)))
        #expect(state.sleepSpans.isEmpty)
        directReducer(state: &state, action: .setSleepSpans(spans: [span], selectedDate: nil))
        #expect(state.sleepSpans == [span])
    }
}

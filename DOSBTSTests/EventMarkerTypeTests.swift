//
//  EventMarkerTypeTests.swift
//  DOSBTSTests
//

import Foundation
import SwiftUI
import Testing
@testable import DOSBTSApp

@Suite("InsulinType → EventMarkerType mapping")
struct EventMarkerTypeTests {

    @Test("mealBolus maps to .bolus")
    func mealBolusMapsTobolus() {
        #expect(InsulinType.mealBolus.markerType == .bolus)
    }

    @Test("snackBolus maps to .bolus")
    func snackBolusMapsTobolus() {
        #expect(InsulinType.snackBolus.markerType == .bolus)
    }

    @Test("correctionBolus maps to .correction")
    func correctionBolusMapsToCorrection() {
        #expect(InsulinType.correctionBolus.markerType == .correction)
    }

    @Test("basal maps to .basal")
    func basalMapsToBasal() {
        #expect(InsulinType.basal.markerType == .basal)
    }

    @Test("all InsulinType cases have a distinct markerType (exhaustiveness guard)")
    func allCasesCovered() {
        let types = InsulinType.allCases
        #expect(types.count == 4)
        #expect(types.map(\.markerType).contains(.bolus))
        #expect(types.map(\.markerType).contains(.correction))
        #expect(types.map(\.markerType).contains(.basal))
    }
}

// MARK: - One colour per kind of entry (DMNC-1481, DMNC-1855)

@Suite("Event marker colours")
struct EventMarkerColorTests {
    @Test("meals are amber like the carb bars, insulin has the colours of the insulin on board curve")
    func colours() {
        #expect(EventMarkerType.meal.color == AmberTheme.amber)
        #expect(EventMarkerType.exercise.color == AmberTheme.cgaCyan)
        for type in [InsulinType.mealBolus, .snackBolus, .correctionBolus] {
            #expect(type.markerType.color == AmberTheme.iobBolus)
        }
        #expect(InsulinType.basal.markerType.color == AmberTheme.iobBasal)
    }

    @Test("meal, bolus, basal and exercise can be told apart")
    func distinct() {
        let colours = [EventMarkerType.meal, .bolus, .basal, .exercise].map(\.color)
        for (index, colour) in colours.enumerated() {
            #expect(!colours[(index + 1)...].contains(colour))
        }
    }
}

// MARK: - Insulin and exercise bars

@Suite("Dose bar layout")
struct DoseBarLayoutTests {
    private let base = Date(timeIntervalSince1970: 1_700_000_000)

    private func entry(_ type: EventMarkerType, _ value: Double, minute: Double = 100) -> ConsolidatedMarkerGroup {
        let id = UUID(), time = base.addingTimeInterval(minute * 60)
        let marker = EventMarker(id: id.uuidString, time: time, type: type, label: "", rawValue: value, sourceID: id)
        return ConsolidatedMarkerGroup(id: "group-\(id)", time: time, markers: [marker])
    }

    private func layout(_ entries: [ConsolidatedMarkerGroup], scale: CGFloat = 1, width: CGFloat = 400) -> DoseBarLayout {
        DoseBarLayout.make(entries: entries, laneWidth: width, laneHeight: ChartLaneBudget.doseLane) {
            CGFloat($0.timeIntervalSince(base) / 60) * scale
        }
    }

    private func labels(_ group: DoseBarLayout.Group) -> [String] {
        group.rows.map { "\($0.amount) \($0.name)" }
    }

    @Test("a shared label keeps the types apart, in a fixed order, and sums within a type")
    func rows() throws {
        let group = try #require(layout([
            entry(.exercise, 30), entry(.basal, 20), entry(.correction, 2.25), entry(.bolus, 3), entry(.bolus, 1)
        ]).groups.first)
        #expect(labels(group) == ["4U bolus", "2.25U corr", "20U basal", "30m sport"])
    }

    @Test("basal stands beside a bolus of the same minute, on its own scale")
    func basalBesideBolus() throws {
        let group = try #require(layout([entry(.bolus, 5), entry(.correction, 5), entry(.basal, 20)]).groups.first)
        #expect(group.bars.map(\.kind) == [.rapid, .basal])
        #expect(group.bars[1].x - group.bars[0].x == LaneSlot.barWidth + 1)
        #expect(group.bars[0].height == group.bars[1].height)
        #expect((group.bars[0].x + group.bars[1].x) / 2 == 100)
    }

    @Test("the height follows the units, and a small dose never fills the lane")
    func heights() {
        let heights = layout([entry(.bolus, 5), entry(.bolus, 10, minute: 250)]).groups.flatMap(\.bars).map(\.height)
        #expect(heights == [LaneSlot.maxBarHeight / 2, LaneSlot.maxBarHeight])
        #expect(layout([entry(.bolus, 1)]).groups[0].bars[0].height < LaneSlot.maxBarHeight / 4)
    }

    @Test("bars and labels never run into each other, and the tallest label still fits")
    func labelsClearTheBars() {
        let result = layout([
            entry(.bolus, 12), entry(.correction, 2), entry(.basal, 20), entry(.exercise, 45), entry(.bolus, 1, minute: 300)
        ])
        #expect(result.groups.flatMap(\.bars).allSatisfy { $0.height < result.labelTop })
        #expect(result.labelTop + 4 * DoseBarLayout.rowHeight <= ChartLaneBudget.doseLane)
    }

    @Test("labels stay inside the lane and never overlap, at any zoom")
    func labelsFit() {
        for scale in stride(from: 0.1, through: 3, by: 0.1) {
            let width = CGFloat(720 * scale)
            let groups = layout([1.0, 40, 95, 130, 300, 330, 610, 719].map { entry(.bolus, 4, minute: $0) }, scale: scale, width: width).groups
            #expect(groups.flatMap(\.markers.markers).count == 8)
            for group in groups where width >= DoseBarLayout.labelWidth {
                #expect(group.labelX - group.labelWidth / 2 >= -0.01)
                #expect(group.labelX + group.labelWidth / 2 <= width + 0.01)
            }
            for (left, right) in zip(groups, groups.dropFirst()) {
                #expect(left.labelX + left.labelWidth / 2 <= right.labelX - right.labelWidth / 2 + 0.01)
            }
        }
    }

    @Test("a dose outside the visible range keeps its label at the edge, and covers no other")
    func outsideRange() {
        let result = layout([entry(.bolus, 3, minute: -90), entry(.basal, 22, minute: -60), entry(.bolus, 5, minute: 10), entry(.bolus, 2, minute: 500)])
        #expect(result.groups.map(\.edge) == [.earlier, nil, .later])
        #expect(result.groups.map(labels) == [["3U bolus", "22U basal"], ["5U bolus"], ["2U bolus"]])
        #expect(result.groups.map(\.bars.count) == [0, 1, 0])
        #expect(result.groups.group(at: 10)?.markers.map(\.rawValue) == [5])
        for (left, right) in zip(result.groups, result.groups.dropFirst()) {
            #expect(left.labelX + left.labelWidth / 2 <= right.labelX - right.labelWidth / 2 + 0.01)
        }
    }
}

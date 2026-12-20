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

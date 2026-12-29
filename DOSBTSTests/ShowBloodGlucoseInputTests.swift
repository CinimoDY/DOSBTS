//
//  ShowBloodGlucoseInputTests.swift
//  DOSBTSTests
//

import Foundation
import Testing
@testable import DOSBTSApp

@Suite("showBloodGlucoseInput setting")
struct ShowBloodGlucoseInputTests {

    @Test("Blood glucose input is on until the user turns it off")
    func defaultsToOn() {
        let state = AppState(defaults: makeTestDefaults())

        #expect(state.showBloodGlucoseInput == true)
    }

    @Test("Turning it off survives a relaunch, and it can be turned on again")
    func togglePersists() {
        let defaults = makeTestDefaults()
        var state: DirectState = AppState(defaults: defaults)

        directReducer(state: &state, action: .setShowBloodGlucoseInput(enabled: false))
        #expect(state.showBloodGlucoseInput == false)
        #expect(AppState(defaults: defaults).showBloodGlucoseInput == false)

        directReducer(state: &state, action: .setShowBloodGlucoseInput(enabled: true))
        #expect(AppState(defaults: defaults).showBloodGlucoseInput == true)
    }
}

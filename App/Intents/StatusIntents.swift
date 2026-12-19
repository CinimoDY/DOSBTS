//
//  StatusIntents.swift
//  DOSBTSApp
//
//  "What's my glucose?" and "How much insulin is active?", answered without opening the app.
//

import AppIntents
import Foundation

struct CheckGlucoseIntent: AppIntent {
    static let title: LocalizedStringResource = "Check glucose"
    static let description = IntentDescription("Says your latest glucose reading, how old it is and where it is heading.", categoryName: "Status")
    static let supportedModes: IntentModes = .background

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let state = AppStore.current?.state else { throw SiriError.notReady }
        return .result(dialog: "\(SpokenStatus.glucose(state.latestSensorGlucose, unit: state.glucoseUnit))")
    }
}

struct CheckInsulinOnBoardIntent: AppIntent {
    static let title: LocalizedStringResource = "Check insulin on board"
    static let description = IntentDescription("Says how much of your logged insulin is still active.", categoryName: "Status")
    static let supportedModes: IntentModes = .background

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let state = AppStore.current?.state else { throw SiriError.notReady }

        // Read here: the list in the state isn't reloaded while the app is in the background.
        let now = Date()
        let longestAction = max(state.bolusInsulinPreset.diaMinutes, state.basalDIAMinutes)
        let deliveries = try await DataStore.shared.getIOBDeliveries(diaMinutes: longestAction, selectedDate: nil).value
        let hasLogged = !deliveries.isEmpty || state.latestInsulinDelivery != nil
        let result = computeIOB(
            deliveries: deliveries,
            bolusModel: state.bolusInsulinPreset.model,
            basalModel: .basal(diaMinutes: state.basalDIAMinutes),
            at: now
        )
        return .result(dialog: "\(SpokenStatus.insulinOnBoard(hasLogged ? result : nil, isSplit: state.showSplitIOB))")
    }
}

enum SiriError: Error, CustomLocalizedStringResourceConvertible {
    case notReady
    case insulinNotLogged
    case foodNotFound

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notReady: return "DOSBTS is still starting. Try again in a moment."
        case .insulinNotLogged: return "The meal is logged, but the insulin is not. Log the insulin again."
        case .foodNotFound: return "That food is no longer in DOSBTS."
        }
    }
}

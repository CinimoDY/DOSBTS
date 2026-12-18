//
//  IOBMiddleware.swift
//  DOSBTSApp
//

import Combine
import Foundation

func iobMiddleware() -> Middleware<DirectState, DirectAction> {
    return { state, action, _ in
        switch action {
        case .addSensorGlucose:
            return Just(DirectAction.loadIOBDeliveries)
                .setFailureType(to: DirectError.self)
                .eraseToAnyPublisher()

        case .addInsulinDelivery:
            return Just(DirectAction.loadIOBDeliveries)
                .setFailureType(to: DirectError.self)
                .eraseToAnyPublisher()

        case .deleteInsulinDelivery, .updateInsulinDelivery, .restoreInsulinDelivery:
            return Just(DirectAction.loadIOBDeliveries)
                .setFailureType(to: DirectError.self)
                .eraseToAnyPublisher()

        // The chart draws IOB from the same list, so a past day needs its own doses.
        case .setBolusInsulinPreset, .setBasalDIAMinutes, .setSelectedDate:
            return Just(DirectAction.loadIOBDeliveries)
                .setFailureType(to: DirectError.self)
                .eraseToAnyPublisher()

        case .setAppState(appState: let appState):
            guard appState == .active else {
                break
            }

            return Just(DirectAction.loadIOBDeliveries)
                .setFailureType(to: DirectError.self)
                .eraseToAnyPublisher()

        case .loadIOBDeliveries:
            guard state.appState == .active else {
                break
            }

            let maxDIAMinutes = max(state.bolusInsulinPreset.diaMinutes, state.basalDIAMinutes)

            return DataStore.shared.getIOBDeliveries(diaMinutes: maxDIAMinutes, selectedDate: state.selectedDate).map { deliveries in
                DirectAction.setIOBDeliveries(deliveries: deliveries)
            }.eraseToAnyPublisher()

        default:
            break
        }

        return Empty().eraseToAnyPublisher()
    }
}

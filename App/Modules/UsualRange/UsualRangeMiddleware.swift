//
//  UsualRangeMiddleware.swift
//  DOSBTSApp
//
//  Loads the 30-day evidence behind the main chart's usual-range band.
//
//  Nothing is read while the setting is off. While it is on, the read happens when
//  it is switched on and when the app comes to the foreground with evidence that is
//  missing or over an hour old.
//
//  Reuses the clinic report's single read (`getClinicReportData`, no writes).
//

import Combine
import Foundation

/// Off the database queue: a month of one-minute readings is ~43 000 rows to bucket.
private let usualRangeQueue = DispatchQueue(label: "dosbts.usual-range-calculation", qos: .utility)

func usualRangeMiddleware() -> Middleware<DirectState, DirectAction> {
    return { state, action, _ in
        switch action {
        case .setShowUsualRange(enabled: let enabled):
            guard enabled else { break }
            return Just(.loadUsualRange).setFailureType(to: DirectError.self).eraseToAnyPublisher()

        case .setAppState(appState: let appState):
            guard appState == .active, state.showUsualRange, state.usualRange?.isStale() ?? true else { break }
            return Just(.loadUsualRange).setFailureType(to: DirectError.self).eraseToAnyPublisher()

        case .loadUsualRange:
            guard state.appState == .active, state.showUsualRange else { break }
            return DataStore.shared.getClinicReportData(days: UsualRangeEvidence.lookbackDays)
                .receive(on: usualRangeQueue)
                .map { raw in
                    .setUsualRange(evidence: UsualRangeEvidence(
                        hourly: ClinicReportBuilder.hourlyPatterns(from: raw.readings),
                        loadedAt: Date()
                    ))
                }
                .catch { error -> Empty<DirectAction, DirectError> in
                    // No evidence means no band; the next foreground asks again.
                    DirectLog.error("Usual range load failed: \(error)")
                    return Empty()
                }
                .eraseToAnyPublisher()

        default:
            break
        }

        return Empty().eraseToAnyPublisher()
    }
}

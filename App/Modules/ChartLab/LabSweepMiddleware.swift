//
//  LabSweepMiddleware.swift
//  DOSBTSApp
//
//  Evidence loader for Food Impact's MEAL SWEEP screen (DMNC-1503).
//
//  Data flow:
//    LabSweepView (onAppear, day chips, scene activation, log edits, live readings)
//      → .loadLabSweeps(days:)
//      labSweepMiddleware (guard .active)
//        └─ DataStore.getLabSweepRaw(days:)        ONE asyncRead, no writes
//             → SweepStatistics.build off the main thread
//             → .setLabSweeps(evidence:)
//    LabSweepView renders the sweeps (pure).
//
//  No triggers of its own: the read stays cold for everyone who never opens the
//  screen, whatever tab or report type is selected.
//

import Combine
import Foundation

/// Off the main thread for the build: a 90-day set is ~270 meals × 55 grid points,
/// small, but it runs on every chip tap and has no business on the UI thread.
/// One shared serial queue, so two loads cannot interleave.
private let labSweepQueue = DispatchQueue(label: "dosbts.lab-sweep-calculation", qos: .utility)

func labSweepMiddleware() -> Middleware<DirectState, DirectAction> {
    return { state, action, _ in
        switch action {
        case .loadLabSweeps(days: let days):
            // The guard every DataStore middleware uses. A drop is recoverable: the
            // view asks again when the scene becomes active.
            guard state.appState == .active else {
                break
            }

            let effectiveDays = LabSweepStore.effectiveDays(days)

            // On a GRDB read error the Future emits `.failure`, which the Store logs
            // but never re-dispatches — so `.setLabSweeps` would never land and the
            // view (which treats `labSweeps == nil` as loading) would spin forever.
            // Fall back to an empty evidence set for the window that was asked for:
            // the screen shows its "no meals in the last N days · n=0" state instead.
            return DataStore.shared.getLabSweepRaw(days: effectiveDays)
                .receive(on: labSweepQueue)
                .map { raw -> DirectAction in
                    let sweeps = SweepStatistics.build(
                        meals: raw.meals,
                        readings: raw.readings,
                        deliveries: raw.deliveries,
                        exercise: raw.exercise,
                        now: raw.now
                    )
                    return .setLabSweeps(evidence: LabSweepEvidence(
                        days: raw.days,
                        sweeps: sweeps,
                        loadedAt: raw.now
                    ))
                }
                .catch { error -> Just<DirectAction> in
                    DirectLog.error("Lab sweep load failed: \(error)")
                    return Just(.setLabSweeps(evidence: LabSweepEvidence(
                        days: effectiveDays,
                        sweeps: [],
                        loadedAt: Date()
                    )))
                }
                .setFailureType(to: DirectError.self)
                .eraseToAnyPublisher()

        default:
            break
        }

        return Empty().eraseToAnyPublisher()
    }
}

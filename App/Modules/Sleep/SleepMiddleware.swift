//
//  SleepMiddleware.swift
//  DOSBTSApp
//
//  Time asleep for the strip under the glucose chart (DMNC-1888).
//

import Combine
import Foundation

func sleepMiddleware() -> Middleware<DirectState, DirectAction> {
    sleepMiddleware(service: LazyService<LabHealthKitService>(initialization: { LabHealthKitService() }))
}

private func sleepMiddleware(service: LazyService<LabHealthKitService>) -> Middleware<DirectState, DirectAction> {
    return { state, action, _ in
        switch action {
        case .setAppState(appState: .active), .setSelectedDate, .setAppleHealthImport:
            guard state.appState == .active else { break }
            let selectedDate = state.selectedDate
            guard state.appleHealthImport else {
                return Just(DirectAction.setSleepSpans(spans: [], selectedDate: selectedDate))
                    .setFailureType(to: DirectError.self)
                    .eraseToAnyPublisher()
            }

            let start = DayLog.loadedFrom(selectedDate: selectedDate)
            let end = selectedDate == nil ? Date() : Calendar.current.date(byAdding: .day, value: 1, to: start) ?? Date()

            return Future<DirectAction, DirectError> { promise in
                Task {
                    var samples: [SleepSample] = []
                    let health = service.value
                    // Never asks for access: a system question could cover a low prompt here.
                    // Switching Health import on asks, and so does the NIGHT tab.
                    if health.sleepAvailability == .available {
                        do {
                            samples = try await health.fetchSleep(in: DateInterval(start: start, end: max(start, end)))
                        } catch {
                            DirectLog.error("Sleep read failed: \(error.localizedDescription)")
                        }
                    }
                    promise(.success(.setSleepSpans(spans: SleepTimeline.spans(samples), selectedDate: selectedDate)))
                }
            }.eraseToAnyPublisher()

        default:
            break
        }

        return Empty().eraseToAnyPublisher()
    }
}

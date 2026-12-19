//
//  NightscoutInsulinSync.swift
//  DOSBTS
//

import Foundation
import UIKit

// MARK: - NightscoutInsulinSync

/// Sends insulin doses to Nightscout as treatments, one request at a time, so an
/// edit never overtakes the add or the delete before it.
///
/// What a POST overwrites depends on the server. Up to 15.0.3 it is the treatment with
/// the same `created_at` and `eventType`, and our UUID is stored as `_id`. Newer servers
/// assign an ObjectID, and also compare the amount, so posting new units there adds a
/// second treatment. A PUT replaces exactly the treatment with that ObjectID on all of
/// them, but old servers fail on any other `_id`.
///
/// So an edit writes the new values, reads them back, and only then deletes other copies
/// of the dose. A failure on the way leaves the old dose, or both, but never neither.
final class NightscoutInsulinSync {
    // MARK: Lifecycle

    init(session: URLSession = .shared, backgroundTasks: BackgroundTasks? = nil, logError: @escaping (String) -> Void = { DirectLog.error($0) }) {
        self.session = session
        self.backgroundTasks = backgroundTasks
        self.logError = logError
    }

    // MARK: Internal

    struct Server {
        let url: String
        let apiSecret: String
    }

    @discardableResult
    func add(_ deliveries: [InsulinDelivery], to server: Server) -> Task<Void, Never> {
        enqueue {
            try await self.write("POST", deliveries.compactMap { $0.toNightscoutInsulinDelivery() }, to: server)
        }
    }

    @discardableResult
    func delete(_ delivery: InsulinDelivery, from server: Server) -> Task<Void, Never> {
        enqueue {
            try await self.send("DELETE", query: Self.allCopies(of: delivery), to: server)
        }
    }

    /// Also right for a dose the server does not have, or still has.
    @discardableResult
    func replace(_ delivery: InsulinDelivery, on server: Server) -> Task<Void, Never> {
        enqueue {
            guard var payload = delivery.toNightscoutInsulinDelivery() else {
                return
            }

            let stored = try await self.fetch(Self.allCopies(of: delivery), from: server)
            let objectID = stored.first(where: \.hasObjectID)?._id

            do {
                if let objectID {
                    payload["_id"] = objectID
                    try await self.write("PUT", payload, to: server)
                } else {
                    // An `_id` can neither change nor repeat: keep it when the server may
                    // overwrite in place, take a new one when the dose moved.
                    if let current = stored.first(where: { $0.hasSameKey(as: delivery) }) {
                        payload["_id"] = current._id
                    } else if !stored.isEmpty {
                        payload["_id"] = UUID().uuidString
                    }
                    try await self.write("POST", [payload], to: server)
                }
            } catch {
                // It may have arrived all the same (timeout), so let the check below decide.
                self.logError("Nightscout: sending the edited insulin dose failed: \(error)")
            }

            let copies = try await self.fetch(Self.allCopies(of: delivery), from: server)
            let edited = copies.filter { $0.hasSameKey(as: delivery) && $0.insulin == delivery.units }

            guard let kept = edited.first(where: { $0._id == objectID }) ?? edited.first else {
                throw RequestError("edited insulin dose not found on the server, old one kept")
            }

            for copy in copies where copy._id != kept._id {
                // One by one: a copy that has to stay must not keep the others.
                do {
                    try await self.deleteCopy(copy, of: delivery, keeping: kept, from: server)
                } catch {
                    self.logError("Nightscout: removing an old copy of an insulin dose failed: \(error)")
                }
            }
        }
    }

    // MARK: Private

    private struct Treatment: Decodable {
        let _id: String
        let eventType: String
        let created_at: String
        let insulin: Double?

        /// Nil when unreadable. Servers may return local time with an offset.
        var createdAt: Date? {
            try? Date(created_at, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))
        }

        var hasObjectID: Bool {
            _id.count == 24 && _id.allSatisfy(\.isHexDigit)
        }

        func hasSameKey(as delivery: InsulinDelivery) -> Bool {
            createdAt == delivery.starts && eventType == delivery.type.toNightscoutEventType()
        }
    }

    /// Built from the method and a code only: the URL may carry a token and a reply
    /// may carry health data, so neither belongs in the log.
    private struct RequestError: Error, CustomStringConvertible {
        let description: String

        init(_ description: String) {
            self.description = description
        }
    }

    private let session: URLSession
    private let backgroundTasks: BackgroundTasks?
    private let logError: (String) -> Void
    private var lastTask: Task<Void, Never>?

    /// Every copy of a dose carries our own id field.
    private static func idQuery(_ delivery: InsulinDelivery) -> URLQueryItem {
        URLQueryItem(name: "find[glucoseDirect]", value: delivery.id.uuidString)
    }

    private static func allCopies(of delivery: InsulinDelivery) -> [URLQueryItem] {
        // Without a date the server only searches the last few days.
        [idQuery(delivery), URLQueryItem(name: "find[created_at][$gte]", value: "1970-01-01")]
    }

    private func deleteCopy(_ copy: Treatment, of delivery: InsulinDelivery, keeping kept: Treatment, from server: Server) async throws {
        guard let createdAt = copy.createdAt else {
            throw RequestError("old copy of an edited insulin dose has no readable date, kept")
        }

        var query = [Self.idQuery(delivery)]
        if createdAt == kept.createdAt, copy.eventType == kept.eventType {
            // With an `_id` the server adds no date limit of its own.
            query.append(URLQueryItem(name: "find[_id]", value: copy._id))
        } else {
            // Both bounds, because servers fail on a date without an operator.
            let time = createdAt.toISOStringFromDate()
            query += [
                URLQueryItem(name: "find[created_at][$gte]", value: time),
                URLQueryItem(name: "find[created_at][$lte]", value: time),
                URLQueryItem(name: "find[eventType]", value: copy.eventType)
            ]
        }

        // A GET and a DELETE select alike, so look first what this would remove.
        let selected = try await fetch(query, from: server).map(\._id)
        guard !selected.contains(kept._id) else {
            throw RequestError("old copy of an edited insulin dose cannot be told apart, kept")
        }
        // Gone with another copy of the same time and type.
        guard selected.contains(copy._id) else {
            return
        }

        do {
            try await send("DELETE", query: query, to: server)
        } catch {
            // Once more: a leftover copy counts the dose twice.
            try await send("DELETE", query: query, to: server)
        }
    }

    /// Call from the main thread, like every middleware.
    private func enqueue(_ work: @escaping () async throws -> Void) -> Task<Void, Never> {
        let previous = lastTask
        let task = Task { @MainActor in
            let backgroundTime = BackgroundTime(backgroundTasks ?? UIApplication.shared, name: "Nightscout insulin")
            defer { backgroundTime.end() }

            await previous?.value

            do {
                try await work()
            } catch {
                logError("Nightscout: syncing an insulin dose failed: \(error)")
            }
        }
        lastTask = task

        return task
    }

    private func fetch(_ query: [URLQueryItem], from server: Server) async throws -> [Treatment] {
        let data = try await send("GET", query: query, to: server)

        guard let treatments = try? JSONDecoder().decode([Treatment].self, from: data) else {
            throw RequestError("GET treatments: unreadable reply")
        }

        return treatments
    }

    private func write(_ method: String, _ json: Any, to server: Server) async throws {
        try await send(method, body: JSONSerialization.data(withJSONObject: json), to: server)
    }

    @discardableResult
    private func send(_ method: String, query: [URLQueryItem] = [], body: Data? = nil, to server: Server) async throws -> Data {
        var components = URLComponents(string: "\(server.url)/api/v1/treatments")

        if !query.isEmpty {
            components?.queryItems = query
        }

        guard let url = components?.url else {
            throw RequestError("bad nightscout url")
        }

        // Never from the cache: the check before a delete has to see the server's state.
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = method
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(server.apiSecret, forHTTPHeaderField: "api-secret")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw RequestError("\(method) treatments: network error \((error as NSError).code)")
        }

        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            throw RequestError("\(method) treatments: status \(status)")
        }

        return data
    }
}

// MARK: - BackgroundTasks

/// The part of `UIApplication` that asks for time after leaving the foreground.
@MainActor
protocol BackgroundTasks {
    func beginBackgroundTask(withName taskName: String?, expirationHandler handler: (@MainActor @Sendable () -> Void)?) -> UIBackgroundTaskIdentifier
    func endBackgroundTask(_ identifier: UIBackgroundTaskIdentifier)
}

extension UIApplication: BackgroundTasks {}

// MARK: - BackgroundTime

/// Keeps the app running until `end()`, or until the system's limit. At the limit the
/// work is not cancelled: it goes on when the app next runs, rather than stopping
/// between writing an edited dose and deleting the old one.
@MainActor
final class BackgroundTime {
    init(_ tasks: BackgroundTasks, name: String) {
        self.tasks = tasks
        identifier = tasks.beginBackgroundTask(withName: name) { self.end() }
    }

    func end() {
        guard identifier != .invalid else {
            return
        }

        tasks.endBackgroundTask(identifier)
        identifier = .invalid
    }

    private let tasks: BackgroundTasks
    private var identifier = UIBackgroundTaskIdentifier.invalid
}

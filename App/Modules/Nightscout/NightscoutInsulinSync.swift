//
//  NightscoutInsulinSync.swift
//  DOSBTS
//

import Foundation

/// Sends insulin doses to Nightscout as treatments, one request at a time, so an
/// edit never overtakes the add or the delete before it.
///
/// Nightscout's v1 API has no safe "update by our id": a POST overwrites the
/// treatment with the same `created_at` and `eventType`, and is rejected when it
/// reuses an `_id` that sits under another time or type. So an edit that moves a
/// dose posts a second copy and deletes the old one only after reading the new one
/// back. A failure on the way leaves the old dose, or both, but never neither.
final class NightscoutInsulinSync {
    // MARK: Lifecycle

    init(session: URLSession = .shared) {
        self.session = session
    }

    // MARK: Internal

    struct Server {
        let url: String
        let apiSecret: String
    }

    @discardableResult
    func add(_ deliveries: [InsulinDelivery], to server: Server) -> Task<Void, Never> {
        enqueue {
            try await self.post(deliveries.compactMap { $0.toNightscoutInsulinDelivery() }, to: server)
        }
    }

    @discardableResult
    func delete(_ delivery: InsulinDelivery, from server: Server) -> Task<Void, Never> {
        enqueue {
            try await self.send("DELETE", query: [Self.idQuery(delivery)], to: server)
        }
    }

    @discardableResult
    func replace(_ delivery: InsulinDelivery, on server: Server) -> Task<Void, Never> {
        enqueue {
            guard var payload = delivery.toNightscoutInsulinDelivery() else {
                return
            }

            let stored = try await self.fetch(delivery, from: server)
            let outdated = stored.filter { !$0.hasSameKey(as: delivery) }

            if let current = stored.first(where: { $0.hasSameKey(as: delivery) }) {
                // Overwritten in place. The server cannot change an `_id`, so send its own,
                // or none if it assigned an ObjectID (24 hex digits, not comparable as text).
                payload["_id"] = current._id.count == 24 ? nil : current._id
            } else if !outdated.isEmpty {
                payload["_id"] = UUID().uuidString
            }

            do {
                try await self.post([payload], to: server)
            } catch {
                // It may have arrived all the same (timeout), so let the check below decide.
                DirectLog.error("Nightscout: posting the edited insulin dose failed: \(error)")
            }

            guard !outdated.isEmpty else {
                return
            }

            guard try await self.fetch(delivery, from: server).contains(where: { $0.hasSameKey(as: delivery) && $0.insulin == delivery.units }) else {
                DirectLog.error("Nightscout: edited insulin dose not found on the server, old one kept")
                return
            }

            for treatment in outdated {
                let query = [
                    Self.idQuery(delivery),
                    URLQueryItem(name: "find[created_at]", value: treatment.created_at),
                    URLQueryItem(name: "find[eventType]", value: treatment.eventType)
                ]

                do {
                    try await self.send("DELETE", query: query, to: server)
                } catch {
                    // Once more: a leftover copy counts the dose twice.
                    try await self.send("DELETE", query: query, to: server)
                }
            }
        }
    }

    // MARK: Private

    private struct StoredTreatment: Decodable {
        let _id: String
        let eventType: String
        let created_at: String
        let insulin: Double?

        /// `created_at` and `eventType` are what Nightscout overwrites by.
        func hasSameKey(as delivery: InsulinDelivery) -> Bool {
            created_at == delivery.starts.toISOStringFromDate() && eventType == delivery.type.toNightscoutEventType()
        }
    }

    private let session: URLSession
    private var lastTask: Task<Void, Never>?

    /// Our own id field. Every copy of a dose carries it, so deleting the dose also
    /// removes a copy that a failed edit left behind.
    private static func idQuery(_ delivery: InsulinDelivery) -> URLQueryItem {
        URLQueryItem(name: "find[glucoseDirect]", value: delivery.id.uuidString)
    }

    /// Call from the main thread, like every middleware.
    private func enqueue(_ work: @escaping () async throws -> Void) -> Task<Void, Never> {
        let previous = lastTask
        let task = Task {
            await previous?.value

            do {
                try await work()
            } catch {
                DirectLog.error("Nightscout: syncing an insulin dose failed: \(error)")
            }
        }
        lastTask = task

        return task
    }

    private func fetch(_ delivery: InsulinDelivery, from server: Server) async throws -> [StoredTreatment] {
        let data = try await send("GET", query: [
            Self.idQuery(delivery),
            // Without a date the server only searches the last few days.
            URLQueryItem(name: "find[created_at][$gte]", value: "1970-01-01")
        ], to: server)

        return try JSONDecoder().decode([StoredTreatment].self, from: data)
    }

    private func post(_ treatments: [[String: Any]], to server: Server) async throws {
        try await send("POST", body: JSONSerialization.data(withJSONObject: treatments), to: server)
    }

    @discardableResult
    private func send(_ method: String, query: [URLQueryItem] = [], body: Data? = nil, to server: Server) async throws -> Data {
        guard var components = URLComponents(string: "\(server.url)/api/v1/treatments") else {
            throw DirectError.withMessage("bad nightscout url")
        }

        if !query.isEmpty {
            components.queryItems = query
            // URLComponents leaves "+" alone, which a server reads as a space.
            components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }

        guard let url = components.url else {
            throw DirectError.withMessage("bad nightscout url")
        }

        // Never from the cache: the check before a delete has to see the server's state.
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = method
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(server.apiSecret, forHTTPHeaderField: "api-secret")

        let (data, response) = try await session.data(for: request)

        guard let status = (response as? HTTPURLResponse)?.statusCode, status == 200 else {
            throw DirectError.withMessage("\(method) treatments: \((response as? HTTPURLResponse)?.statusCode ?? 0) \(String(decoding: data, as: UTF8.self))")
        }

        return data
    }
}

//
//  BloodGlucose.swift
//  DOSBTS
//

import Foundation

// MARK: - BloodGlucose

struct BloodGlucose: Glucose, CustomStringConvertible, Codable, Identifiable {
    // MARK: Lifecycle

    init(timestamp: Date, glucoseValue: Int) {
        let roundedTimestamp = timestamp.toRounded(on: 1, .minute)

        self.id = UUID()
        self.timestamp = roundedTimestamp
        self.glucoseValue = glucoseValue
        self.timegroup = roundedTimestamp.toRounded(on: DirectConfig.timegroupRounding, .minute)
        self.isImported = false
    }

    init(id: UUID, timestamp: Date, glucoseValue: Int, isImported: Bool = false) {
        let roundedTimestamp = timestamp.toRounded(on: 1, .minute)

        self.id = id
        self.timestamp = roundedTimestamp
        self.glucoseValue = glucoseValue
        self.timegroup = roundedTimestamp.toRounded(on: DirectConfig.timegroupRounding, .minute)
        self.isImported = isImported
    }

    /// `latestBloodGlucose` can have been saved before there was `isImported`.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        timestamp = try container.decode(Date.self, forKey: .timestamp)
        glucoseValue = try container.decode(Int.self, forKey: .glucoseValue)
        timegroup = try container.decode(Date.self, forKey: .timegroup)
        isImported = try container.decodeIfPresent(Bool.self, forKey: .isImported) ?? false
    }

    // MARK: Internal

    let id: UUID
    let timestamp: Date
    let glucoseValue: Int
    let timegroup: Date
    /// From Apple Health (id = Health's UUID): never exported.
    let isImported: Bool

    var description: String {
        "{ id: \(id), timestamp: \(timestamp.toLocalTime()), glucoseValue: \(glucoseValue.description) }"
    }
}

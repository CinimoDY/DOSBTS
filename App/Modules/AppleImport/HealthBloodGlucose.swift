//
//  HealthBloodGlucose.swift
//  DOSBTSApp
//
//  Blood glucose that was typed into Apple Health, shown like a finger-prick.
//
//  Only what somebody typed (`HKMetadataKeyWasUserEntered`): sensor apps save hundreds of
//  readings a day, which would double the sensor's own. Never send `.addBloodGlucose` for
//  these values, it would export them to Health and Nightscout.
//

import Foundation
import GRDB
import HealthKit

// MARK: - Health

enum HealthBloodGlucose {
    static func firstTime(now: Date) -> Date { now.addingTimeInterval(-30 * 24 * 3600) }

    static let typedByHand = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeyWasUserEntered, operatorType: .equalTo, value: true)

    static func samples(from healthStore: HKHealthStore, ownBundleID: String, excludedSources: Set<String>, now: Date) async throws -> [BloodGlucose] {
        let time = HKQuery.predicateForSamples(withStart: firstTime(now: now), end: now)
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [time, typedByHand])
        return try await HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(.bloodGlucose), predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        .result(for: healthStore)
        .filter { $0.sourceRevision.source.bundleIdentifier != ownBundleID && !excludedSources.contains($0.sourceRevision.source.name) }
        .map(BloodGlucose.init(imported:))
    }

    /// Which of these were deleted in Health. A sample that is only missing doesn't count:
    /// that also happens without permission.
    static func deleted(among ids: Set<UUID>, from healthStore: HKHealthStore) async throws -> Set<UUID> {
        guard !ids.isEmpty else { return [] }

        let result = try await HKAnchoredObjectQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(.bloodGlucose), predicate: HKQuery.predicateForObjects(with: ids))],
            anchor: nil,
            limit: nil
        ).result(for: healthStore)
        return ids.intersection(result.deletedObjects.map(\.uuid))
    }
}

extension BloodGlucose {
    init(imported sample: HKQuantitySample) {
        let mgdL = HKUnit.gramUnit(with: .milli).unitDivided(by: .literUnit(with: .deci))
        self.init(id: sample.uuid, timestamp: sample.startDate, glucoseValue: Int(sample.quantity.doubleValue(for: mgdL).rounded()), isImported: true)
    }

    /// One finger-prick entered in both apps: the times differ by how long that took, the
    /// values by the rounding of mmol/L.
    func isSameMeasurement(as other: BloodGlucose) -> Bool {
        abs(timestamp.timeIntervalSince(other.timestamp)) <= Self.sameMeasurementTime && abs(glucoseValue - other.glucoseValue) <= 1
    }

    static let sameMeasurementTime: TimeInterval = 15 * 60
}

// MARK: - Storage

/// The ids of all samples ever looked at. One without an entry was deleted here, or was
/// the same measurement as an entry made here, and stays away.
enum SeenHealthGlucose {
    static let table = "SeenHealthGlucose"

    static func createTable(_ db: Database) throws {
        try db.create(table: table) { t in
            t.column("id", .text).primaryKey()
        }
    }
}

extension DataStore {
    func importedBloodGlucoseIDs(since start: Date) async throws -> Set<UUID> {
        guard let dbQueue = dbQueue else {
            throw DirectError.withMessage("Health blood glucose: database unavailable")
        }

        return try await dbQueue.read { db in
            let entries = try BloodGlucose
                .filter(Column(BloodGlucose.Columns.isImported.name) == true && Column(BloodGlucose.Columns.timestamp.name) >= start)
                .fetchAll(db)
            return Set(entries.map(\.id))
        }
    }

    /// Returns whether anything changed.
    func syncHealthBloodGlucose(samples: [BloodGlucose], deletedInHealth: Set<UUID>) async throws -> Bool {
        guard let dbQueue = dbQueue else {
            throw DirectError.withMessage("Health blood glucose: database unavailable")
        }

        return try await dbQueue.write { db in
            var hasChanged = false
            for id in deletedInHealth {
                if let entry = try BloodGlucose.fetchOne(db, id: id), entry.isImported {
                    hasChanged = try entry.delete(db) || hasChanged
                }
            }

            for sample in samples {
                try db.execute(sql: "INSERT OR IGNORE INTO \(SeenHealthGlucose.table) (id) VALUES (?)", arguments: [sample.id.uuidString])
                guard db.changesCount > 0, try sample.sameMeasurements(db).isEmpty else { continue }

                try sample.insert(db)
                hasChanged = true
            }
            return hasChanged
        }
    }
}

extension BloodGlucose {
    /// The stored entries for the same finger-prick.
    func sameMeasurements(_ db: Database) throws -> [BloodGlucose] {
        let near = timestamp.addingTimeInterval(-Self.sameMeasurementTime) ... timestamp.addingTimeInterval(Self.sameMeasurementTime)
        return try BloodGlucose
            .filter(near.contains(Column(Columns.timestamp.name)))
            .fetchAll(db)
            .filter(isSameMeasurement)
    }
}

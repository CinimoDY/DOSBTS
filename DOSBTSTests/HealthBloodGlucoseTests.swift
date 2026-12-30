import Foundation
import GRDB
import HealthKit
import Testing
@testable import DOSBTSApp

private let start = Date(timeIntervalSince1970: 1_800_000_000)

@Suite("Blood glucose from Apple Health")
struct HealthBloodGlucoseTests {
    private let store: DataStore

    init() throws {
        store = DataStore(dbQueue: try DatabaseQueue())
        store.createBloodGlucoseTable()
    }

    private func imported(_ minute: Double, _ value: Int, id: UUID = UUID()) -> BloodGlucose {
        BloodGlucose(id: id, timestamp: start.addingTimeInterval(minute * 60), glucoseValue: value, isImported: true)
    }

    private func own(_ minute: Double, _ value: Int) -> BloodGlucose {
        BloodGlucose(timestamp: start.addingTimeInterval(minute * 60), glucoseValue: value)
    }

    private func stored() async throws -> [BloodGlucose] {
        try await store.dbQueue!.read { try BloodGlucose.order(Column("timestamp")).fetchAll($0) }
    }

    @discardableResult
    private func sync(_ samples: [BloodGlucose], deleted: Set<UUID> = []) async throws -> Bool {
        try await store.syncHealthBloodGlucose(samples: samples, deletedInHealth: deleted)
    }

    @Test("A value is added once, however often Health is read")
    func repeatedSync() async throws {
        let sample = imported(0, 110)
        #expect(try await sync([sample]))
        #expect(try await sync([sample]) == false)
        #expect(try await stored() == [sample])
        #expect(try await store.importedBloodGlucoseIDs(since: start) == [sample.id])
    }

    @Test("Logged here first, then typed into Health: only the entry made here")
    func ownFirst() async throws {
        let entry = own(0, 110)
        store.insertBloodGlucose([entry])
        #expect(try await sync([imported(10, 111)]) == false)
        #expect(try await stored() == [entry])
    }

    @Test("Typed into Health first, then logged here: only the entry made here")
    func healthFirst() async throws {
        let sample = imported(0, 110), entry = own(5, 110)
        try await sync([sample])
        store.insertBloodGlucose([entry])
        try await sync([sample])
        #expect(try await stored() == [entry])
    }

    @Test("Deleting the entry made here does not bring up its copy in Health")
    func deletedOwn() async throws {
        let entry = own(0, 110), sample = imported(1, 110)
        store.insertBloodGlucose([entry])
        try await sync([sample])
        store.deleteBloodGlucose(entry)
        try await sync([sample])
        #expect(try await stored().isEmpty)
    }

    @Test("Another value, or the same one later, is another measurement")
    func differentMeasurements() async throws {
        store.insertBloodGlucose([own(0, 110)])
        try await sync([imported(1, 112), imported(17, 110)])
        #expect(try await stored().map(\.glucoseValue) == [110, 112, 110])
        // Two entries made here are never merged.
        store.insertBloodGlucose([own(1, 110)])
        #expect(try await stored().count == 4)
    }

    @Test("An imported value deleted here stays away, and UNDO brings it back")
    func deletedHere() async throws {
        let sample = imported(0, 110)
        try await sync([sample])
        store.deleteBloodGlucose(sample)
        try await sync([sample])
        #expect(try await stored().isEmpty)
        store.insertBloodGlucose([sample])
        try await sync([sample])
        #expect(try await stored() == [sample])
    }

    @Test("Deleted in Health, it goes here too, but never an entry made here")
    func deletedInHealth() async throws {
        let entry = own(0, 90), sample = imported(1, 110)
        store.insertBloodGlucose([entry])
        try await sync([sample])
        #expect(try await sync([], deleted: [entry.id, sample.id]))
        #expect(try await stored() == [entry])
    }

    @Test("A sample keeps its value in mg/dL, whatever unit it was saved in")
    func unit() {
        let mmol = HKUnit.moleUnit(with: .milli, molarMass: HKUnitMolarMassBloodGlucose).unitDivided(by: .liter())
        let sample = HKQuantitySample(type: HKQuantityType(.bloodGlucose), quantity: HKQuantity(unit: mmol, doubleValue: 5.5), start: start, end: start)
        let glucose = BloodGlucose(imported: sample)
        #expect(glucose.glucoseValue == 99)
        #expect(glucose.isImported)
        #expect(glucose.id == sample.uuid)
    }

    @Test("Entries from before the update keep working")
    func migration() async throws {
        let queue = try DatabaseQueue()
        let old = own(0, 110)
        try await queue.write { db in
            try db.create(table: BloodGlucose.Table) { t in
                t.column("id", .text).primaryKey()
                t.column("timestamp", .date).notNull()
                t.column("glucoseValue", .integer).notNull()
                t.column("timegroup", .date).notNull()
            }
            try db.execute(sql: "INSERT INTO BloodGlucose VALUES (?, ?, ?, ?)", arguments: [old.id.uuidString, old.timestamp, 110, old.timegroup])
        }
        let updated = DataStore(dbQueue: queue) // closes the database when it goes
        updated.createBloodGlucoseTable()
        #expect(try await updated.dbQueue?.read { try BloodGlucose.fetchAll($0) } == [old])

        var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any])
        json["isImported"] = nil
        #expect(try JSONDecoder().decode(BloodGlucose.self, from: JSONSerialization.data(withJSONObject: json)) == old)
    }

    @Test("Exports and alarms have no part in it")
    func noExportsNoAlarms() throws {
        let modules = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("App/Modules")
        for file in ["GlucoseNotification/GlucoseNotification.swift", "Nightscout/Nightscout.swift", "AppleExport/AppleHealthExport.swift"] {
            let source = try String(contentsOf: modules.appendingPathComponent(file), encoding: .utf8)
            #expect(!source.contains("bloodGlucoseSyncedFromHealth"), "\(file)")
        }
    }
}

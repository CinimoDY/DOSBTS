//
//  PayloadMapperTests.swift
//  DOSBTSTests
//
//  Pins the pure widget/Nightscout payload mappers (DMNC-1405): key sets, values, and
//  JSON-serializability. These feed the silent guard-return upload sites — a regression
//  that makes a payload non-serializable (e.g. a raw Date/UUID) now fails here at Cmd+U
//  instead of silently dropping a widget update or Nightscout upload at runtime.
//

import Foundation
import GRDB
import HealthKit
import Testing
@testable import DOSBTSApp

// MARK: - Helpers

/// True iff `JSONSerialization` would accept the payload — the exact predicate the
/// production guard sites depend on. Callers wrap the dict in an array, so mirror that.
private func isSerializable(_ dict: [String: Any]) -> Bool {
    JSONSerialization.isValidJSONObject([dict])
}

// MARK: - FreeAPS (App Group / widget)

@Suite("Payload mappers — FreeAPS")
struct FreeAPSMapperTests {
    @Test("SensorGlucose.toFreeAPS has the expected keys and serializes")
    func sensorGlucose() throws {
        let reading = SensorGlucose(timestamp: Date(timeIntervalSince1970: 1_700_000_000), rawGlucoseValue: 120, intGlucoseValue: 120)
        let mapped = try #require(reading.toFreeAPS())
        #expect(Set(mapped.keys) == ["Value", "Trend", "DT", "direction", "from"])
        #expect(mapped["Value"] as? Int == 120)
        #expect(isSerializable(mapped))
    }

    @Test("BloodGlucose.toFreeAPS has the expected keys and serializes")
    func bloodGlucose() throws {
        let reading = BloodGlucose(timestamp: Date(timeIntervalSince1970: 1_700_000_000), glucoseValue: 95)
        let mapped = try #require(reading.toFreeAPS())
        #expect(Set(mapped.keys) == ["Value", "Trend", "DT", "direction", "from"])
        #expect(mapped["Value"] as? Int == 95)
        #expect(isSerializable(mapped))
    }
}

// MARK: - Nightscout

@Suite("Payload mappers — Nightscout")
struct NightscoutMapperTests {
    @Test("SensorGlucose.toNightscoutGlucose keys + sgv + serializes")
    func sensorGlucose() throws {
        let reading = SensorGlucose(timestamp: Date(timeIntervalSince1970: 1_700_000_000), rawGlucoseValue: 120, intGlucoseValue: 120)
        let mapped = try #require(reading.toNightscoutGlucose())
        #expect(Set(mapped.keys) == ["_id", "device", "date", "dateString", "type", "sgv", "rawbg", "direction", "trend", "glucoseDirect"])
        #expect(mapped["type"] as? String == "sgv")
        #expect(mapped["sgv"] as? Int == 120)
        #expect(isSerializable(mapped))
    }

    @Test("BloodGlucose.toNightscoutGlucose keys + mbg + serializes")
    func bloodGlucose() throws {
        let reading = BloodGlucose(timestamp: Date(timeIntervalSince1970: 1_700_000_000), glucoseValue: 95)
        let mapped = try #require(reading.toNightscoutGlucose())
        #expect(Set(mapped.keys) == ["_id", "device", "date", "dateString", "type", "mbg", "glucoseDirect"])
        #expect(mapped["type"] as? String == "mbg")
        #expect(mapped["mbg"] as? Int == 95)
        #expect(isSerializable(mapped))
    }

    @Test("InsulinDelivery.toNightscoutInsulinDelivery keys + insulin + serializes")
    func insulinDelivery() throws {
        let dose = InsulinDelivery(starts: Date(timeIntervalSince1970: 1_700_000_000), ends: Date(timeIntervalSince1970: 1_700_000_000), units: 4.5, type: .mealBolus)
        let mapped = try #require(dose.toNightscoutInsulinDelivery())
        #expect(Set(mapped.keys) == ["_id", "enteredBy", "created_at", "eventType", "insulin", "glucoseDirect"])
        #expect(mapped["insulin"] as? Double == 4.5)
        #expect(mapped["eventType"] as? String == "Meal Bolus")
        #expect(isSerializable(mapped))
    }

    @Test("Sensor.toNightscoutSensorStart returns a serializable dict with serial + startTimestamp")
    func sensorStart() throws {
        var sensor = makeSensor(serial: "TEST123")
        sensor.startTimestamp = Date(timeIntervalSince1970: 1_700_000_000)
        let mapped = try #require(sensor.toNightscoutSensorStart())
        #expect(Set(mapped.keys) == ["_id", "eventType", "created_at", "enteredBy"])
        #expect(mapped["_id"] as? String == "TEST123")
        #expect(mapped["eventType"] as? String == "Sensor Start")
        #expect(isSerializable(mapped))
    }

    @Test("Sensor.toNightscoutSensorStart is nil without a serial")
    func sensorStartNilSerial() {
        var sensor = makeSensor(serial: nil)
        sensor.startTimestamp = Date(timeIntervalSince1970: 1_700_000_000)
        #expect(sensor.toNightscoutSensorStart() == nil)
    }

    @Test("Sensor.toNightscoutSensorStart is nil without a startTimestamp")
    func sensorStartNilTimestamp() {
        let sensor = makeSensor(serial: "TEST123") // startTimestamp defaults to nil
        #expect(sensor.toNightscoutSensorStart() == nil)
    }

    private func makeSensor(serial: String?) -> Sensor {
        Sensor(family: .libre2, type: .libre2EU, region: .european, serial: serial, state: .ready, age: 100, lifetime: 20160)
    }
}

// MARK: - Apple Health

@Suite("Apple Health meals")
struct AppleHealthMealTests {
    private let time = Date(timeIntervalSince1970: 1_700_000_000)

    private func sample(carbs: Double, from source: String = "Diary", minutes: Double = 0) -> HealthCarbs {
        HealthCarbs(uuid: UUID(), syncIdentifier: nil, sourceID: source, sourceName: source, date: time.addingTimeInterval(minutes * 60), grams: carbs)
    }

    /// A database as an earlier build left it, with one meal.
    private func oldStore(_ meal: MealEntry) throws -> DataStore {
        let queue = try DatabaseQueue()
        try queue.write { db in
            try db.execute(sql: """
                CREATE TABLE MealEntry (id TEXT PRIMARY KEY, timestamp DATE NOT NULL, mealDescription TEXT NOT NULL, carbsGrams DOUBLE, timegroup DATE NOT NULL,
                    proteinGrams DOUBLE, fatGrams DOUBLE, calories DOUBLE, fiberGrams DOUBLE, analysisSessionId TEXT);
                CREATE TABLE grdb_migrations (identifier TEXT NOT NULL PRIMARY KEY);
                INSERT INTO grdb_migrations VALUES ('Add nutrition columns to MealEntry'), ('Add analysisSessionId to MealEntry');
                """)
            try db.execute(
                sql: "INSERT INTO MealEntry (id, timestamp, mealDescription, carbsGrams, timegroup) VALUES (?, ?, ?, ?, ?)",
                arguments: [meal.id.uuidString, meal.timestamp, meal.mealDescription, meal.carbsGrams, meal.timegroup]
            )
        }
        let store = DataStore(dbQueue: queue)
        store.createMealEntryTable()
        return store
    }

    @Test("the migration keeps existing meals; the import lookup finds meals by time or id, with their flag")
    func storedMeals() async throws {
        let existing = MealEntry(timestamp: time, mealDescription: "Toast", carbsGrams: 30)
        let store = try oldStore(existing)
        let imported = MealEntry(id: UUID(), timestamp: time.addingTimeInterval(86400), mealDescription: "Diary", carbsGrams: 12, isImported: true)
        try await #require(store.dbQueue).write { try imported.insert($0) }

        let aroundExisting = DateInterval(start: time.addingTimeInterval(-600), duration: 1200)
        let byTime = try await store.getMealEntries(in: aroundExisting, orWithIDs: [])
        let byTimeOrID = try await store.getMealEntries(in: aroundExisting, orWithIDs: [imported.id, UUID()])
        #expect(byTime == [existing])
        #expect(byTimeOrID == [existing, imported])
        #expect(byTimeOrID.map(\.isImported) == [false, true])
    }

    @Test("one meal reported by two apps is imported once, two servings from one app stay two")
    func twoSources() {
        let samples = [sample(carbs: 15), sample(carbs: 15), sample(carbs: 15, from: "Scale", minutes: 2), sample(carbs: 15, from: "Scale", minutes: 2)]
        #expect(newImportedMeals(from: samples, existingMeals: []).map(\.mealDescription) == ["Diary", "Diary"])
        #expect(newImportedMeals(from: [sample(carbs: 15), sample(carbs: 40, from: "Scale")], existingMeals: []).count == 2)
        #expect(newImportedMeals(from: [sample(carbs: 15), sample(carbs: 15, from: "Scale", minutes: 30)], existingMeals: []).count == 2)
    }

    @Test("a logged meal is exported, an imported one never is")
    func importedMealsAreNotExported() throws {
        let logged = MealEntry(timestamp: time, mealDescription: "Toast", carbsGrams: 30, calories: 150)
        let samples = logged.toHealthNutritionSamples()
        #expect(samples.map(\.sampleType) == [HKQuantityType(.dietaryCarbohydrates), HKQuantityType(.dietaryEnergyConsumed)])
        #expect(samples.first?.quantity.doubleValue(for: .gram()) == 30)
        #expect(samples.first?.metadata?[HKMetadataKeySyncIdentifier] as? String == logged.id.uuidString)

        let imported = try #require(newImportedMeals(from: [sample(carbs: 30)], existingMeals: []).first)
        #expect(imported.carbsGrams == 30)
        #expect(imported.toHealthNutritionSamples().isEmpty)
        #expect(QuantityCommit.scaled(imported, count: 3).toHealthNutritionSamples().isEmpty)
    }

    @Test("an imported meal is not imported again after its carbs and time were changed")
    func editedImportIsRecognised() throws {
        let source = sample(carbs: 30)
        let imported = try #require(newImportedMeals(from: [source], existingMeals: []).first)
        let edited = MealEntry(id: imported.id, timestamp: time.addingTimeInterval(3600), mealDescription: "Lunch", carbsGrams: 55, isImported: imported.isImported)
        #expect(newImportedMeals(from: [source], existingMeals: [edited]).isEmpty)
        #expect(newImportedMeals(from: [source], existingMeals: []).count == 1)
    }
}

// MARK: - Nightscout insulin edits

/// Stands in for a Nightscout server: v1 treatments are overwritten by `created_at` +
/// `eventType`, an `_id` can neither change nor repeat, `find[...]` filters. No network.
private final class FakeNightscout: URLProtocol {
    static let host = "nightscout.test"
    private static let lock = NSLock()
    private static var storedDocs: [[String: Any]] = []
    private static var storedLog: [String] = []
    /// Per method, how many of the next requests fail, and whether they still take effect.
    private static var failures: [String: (count: Int, applied: Bool)] = [:]

    static var docs: [[String: Any]] { lock.withLock { storedDocs } }
    static var log: [String] { lock.withLock { storedLog } }

    static func reset(docs: [[String: Any]] = []) {
        lock.withLock { storedDocs = docs; storedLog = []; failures = [:] }
    }

    static func fail(_ method: String, count: Int = .max, applied: Bool = false) {
        lock.withLock { failures[method] = (count, applied) }
    }

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == host }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, let method = request.httpMethod else { return }
        var body = Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while case let read = stream.read(&buffer, maxLength: buffer.count), read > 0 { body.append(buffer, count: read) }
        }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []

        let (status, reply) = Self.lock.withLock { () -> (Int, Data) in
            Self.storedLog.append(method)
            if let failure = Self.failures[method], failure.count > 0 {
                Self.failures[method] = (failure.count - 1, failure.applied)
                if failure.applied { _ = Self.handle(method, query: query, body: body) }
                return (500, Data())
            }
            return Self.handle(method, query: query, body: body)
        }

        if let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil) {
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        }
        client?.urlProtocol(self, didLoad: reply)
        client?.urlProtocolDidFinishLoading(self)
    }

    private static func handle(_ method: String, query: [URLQueryItem], body: Data) -> (Int, Data) {
        func matches(_ doc: [String: Any]) -> Bool {
            query.allSatisfy { item in
                let value = item.value ?? ""
                if item.name == "find[created_at][$gte]" { return (doc["created_at"] as? String ?? "") >= value }
                return doc[item.name.replacingOccurrences(of: "find[", with: "").replacingOccurrences(of: "]", with: "")] as? String == value
            }
        }

        switch method {
        case "GET":
            return (200, (try? JSONSerialization.data(withJSONObject: storedDocs.filter(matches))) ?? Data())
        case "DELETE":
            storedDocs.removeAll(where: matches)
        default:
            for var doc in (try? JSONSerialization.jsonObject(with: body) as? [[String: Any]]) ?? [] {
                let id = doc["_id"] as? String
                if let index = storedDocs.firstIndex(where: { $0["created_at"] as? String == doc["created_at"] as? String && $0["eventType"] as? String == doc["eventType"] as? String }) {
                    let storedID = storedDocs[index]["_id"] as? String
                    guard id == nil || id == storedID else { return (500, Data()) }
                    doc["_id"] = storedID
                    storedDocs[index] = doc
                } else {
                    guard !storedDocs.contains(where: { $0["_id"] as? String == id }) else { return (500, Data()) }
                    storedDocs.append(doc)
                }
            }
        }
        return (200, Data("[]".utf8))
    }
}

@Suite("Nightscout insulin edits", .serialized)
struct NightscoutInsulinSyncTests {
    private let server = NightscoutInsulinSync.Server(url: "https://\(FakeNightscout.host)", apiSecret: "x")
    private let original = InsulinDelivery(starts: Date(timeIntervalSince1970: 1_700_000_000), ends: Date(timeIntervalSince1970: 1_700_000_000), units: 10, type: .mealBolus)
    private let sync: NightscoutInsulinSync

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeNightscout.self]
        sync = NightscoutInsulinSync(session: URLSession(configuration: configuration))
        FakeNightscout.reset()
    }

    private func edited(units: Double = 1, minutes: Double = 0, type: InsulinType = .mealBolus) -> InsulinDelivery {
        let time = original.starts.addingTimeInterval(minutes * 60)
        return InsulinDelivery(id: original.id, starts: time, ends: time, units: units, type: type)
    }

    private var doses: [Double] { FakeNightscout.docs.compactMap { $0["insulin"] as? Double } }

    @Test("changed units overwrite the treatment in place, without a delete")
    func unitsInPlace() async {
        sync.add([original], to: server)
        await sync.replace(edited(), on: server).value
        #expect(doses == [1])
        #expect(FakeNightscout.log == ["POST", "GET", "POST"])
    }

    @Test("a treatment whose _id the server assigned is overwritten too")
    func serverAssignedID() async throws {
        var doc = try #require(original.toNightscoutInsulinDelivery())
        doc["_id"] = "0123456789abcdef01234567"
        FakeNightscout.reset(docs: [doc])
        await sync.replace(edited(), on: server).value
        #expect(doses == [1])
    }

    @Test("a moved or retyped dose replaces the old one, again and again, and can be deleted")
    func movedDose() async {
        sync.add([original], to: server)
        await sync.replace(edited(minutes: 30), on: server).value
        #expect(doses == [1])
        #expect(FakeNightscout.log == ["POST", "GET", "POST", "GET", "DELETE"])

        sync.replace(edited(units: 2, minutes: 30, type: .correctionBolus), on: server)
        await sync.replace(edited(units: 3), on: server).value
        #expect(doses == [3])

        await sync.delete(original, from: server).value
        #expect(doses.isEmpty)
    }

    @Test("an edit only touches its own dose")
    func otherDoseUntouched() async {
        let other = InsulinDelivery(starts: original.starts.addingTimeInterval(1800), ends: original.starts.addingTimeInterval(1800), units: 7, type: .mealBolus)
        sync.add([original, other], to: server)
        await sync.replace(edited(minutes: 60), on: server).value
        #expect(doses.sorted() == [1, 7])

        // Moved onto the other dose's minute and type: the server refuses, nothing is lost.
        await sync.replace(edited(minutes: 30), on: server).value
        #expect(doses.sorted() == [1, 7])
    }

    @Test("a dose that never reached the server is added")
    func missingDose() async {
        await sync.replace(edited(minutes: 30), on: server).value
        #expect(doses == [1])
    }

    @Test("failed lookup or post keeps the old dose", arguments: ["GET", "POST"])
    func failureKeepsOld(method: String) async {
        await sync.add([original], to: server).value
        FakeNightscout.fail(method)
        await sync.replace(edited(minutes: 30), on: server).value
        #expect(doses == [10])
        #expect(!FakeNightscout.log.contains("DELETE"))
    }

    @Test("a post that arrived without a reply still ends as one dose")
    func lostReply() async {
        await sync.add([original], to: server).value
        FakeNightscout.fail("POST", count: 1, applied: true)
        await sync.replace(edited(minutes: 30), on: server).value
        #expect(doses == [1])
    }

    @Test("one failed delete is retried; a leftover copy goes with the next edit")
    func failedDelete() async {
        await sync.add([original], to: server).value
        FakeNightscout.fail("DELETE", count: 1)
        await sync.replace(edited(minutes: 30), on: server).value
        #expect(doses == [1])

        FakeNightscout.fail("DELETE", count: 2)
        await sync.replace(edited(units: 2, minutes: 60), on: server).value
        #expect(doses.sorted() == [1, 2])

        await sync.replace(edited(units: 3, minutes: 60), on: server).value
        #expect(doses == [3])
    }

    @Test("the middleware sends an edit")
    func middlewareSendsEdit() async throws {
        URLProtocol.registerClass(FakeNightscout.self)
        defer { URLProtocol.unregisterClass(FakeNightscout.self) }
        var state = AppState(defaults: makeTestDefaults())
        state.nightscoutUpload = true
        state.nightscoutURL = server.url
        state.nightscoutApiSecret = "x"

        _ = nightscoutMiddleware()(state, .updateInsulinDelivery(insulinDelivery: edited()), state)

        for _ in 0 ..< 100 where doses.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        #expect(doses == [1])
    }
}

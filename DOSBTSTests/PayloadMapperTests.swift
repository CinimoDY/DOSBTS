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
import UIKit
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
        let imported = MealEntry(id: UUID(), timestamp: time.addingTimeInterval(86400), mealDescription: "Diary", carbsGrams: 12, sugarGrams: 7, isImported: true)
        try await #require(store.dbQueue).write { try imported.insert($0) }

        let aroundExisting = DateInterval(start: time.addingTimeInterval(-600), duration: 1200)
        let byTime = try await store.getMealEntries(in: aroundExisting, orWithIDs: [])
        let byTimeOrID = try await store.getMealEntries(in: aroundExisting, orWithIDs: [imported.id, UUID()])
        #expect(byTime == [existing])
        #expect(byTimeOrID == [existing, imported])
        #expect(byTimeOrID.map(\.isImported) == [false, true])
        #expect(byTimeOrID.map(\.sugarGrams) == [nil, 7])
    }

    @Test("one meal reported by two apps is imported once, two servings from one app stay two")
    func twoSources() {
        let samples = [sample(carbs: 15), sample(carbs: 15), sample(carbs: 15, from: "Scale", minutes: 2), sample(carbs: 15, from: "Scale", minutes: 2)]
        #expect(newImportedMeals(from: samples, existingMeals: []).map(\.mealDescription) == ["Diary", "Diary"])
        #expect(newImportedMeals(from: [sample(carbs: 15), sample(carbs: 40, from: "Scale")], existingMeals: []).count == 2)
        #expect(newImportedMeals(from: [sample(carbs: 15), sample(carbs: 15, from: "Scale", minutes: 30)], existingMeals: []).count == 2)
    }

    @Test("a second app's copy stays out after the imported meal was edited")
    func twoSourcesAfterEdit() throws {
        let samples = [sample(carbs: 30, from: "Scale"), sample(carbs: 30)]
        let imported = try #require(newImportedMeals(from: samples, existingMeals: []).first)
        let edited = MealEntry(id: imported.id, timestamp: time.addingTimeInterval(3600), mealDescription: "Lunch", carbsGrams: 55, isImported: true)
        #expect(newImportedMeals(from: samples, existingMeals: [edited]).isEmpty)
        #expect(newImportedMeals(from: samples.reversed(), existingMeals: [edited]).isEmpty)
        // A second serving from the same app is still new.
        #expect(newImportedMeals(from: samples + [sample(carbs: 30, from: "Scale")], existingMeals: [edited]).isEmpty == false)
    }

    @Test("a deleted import stays deleted, and so does another app's copy of it")
    func deletedStaysDeleted() {
        let deleted = sample(carbs: 15)
        let samples = [deleted, sample(carbs: 15, from: "Scale"), sample(carbs: 40, minutes: 60)]
        #expect(newImportedMeals(from: samples, existingMeals: [], deletedIDs: [deleted.uuid]).map(\.carbsGrams) == [40])

        let defaults = makeTestDefaults()
        let ids = (0 ..< 501).map { _ in UUID() }
        ids.forEach { DeletedHealthImports.add($0, to: defaults) }
        #expect(DeletedHealthImports.ids(in: defaults) == Set(ids.dropFirst()))

        // A workout stored before it took Health's UUID is known by its start.
        DeletedHealthImports.addWorkout(startingAt: time, to: defaults)
        #expect(DeletedHealthImports.workoutStarts(in: defaults) == [time.toRounded(on: 1, .minute)])
        #expect(DeletedHealthImports.ids(in: defaults) == Set(ids.dropFirst(2)))
    }

    @Test("a logged meal is exported, an imported one never is")
    func importedMealsAreNotExported() throws {
        let logged = MealEntry(timestamp: time, mealDescription: "Toast", carbsGrams: 30, calories: 150, sugarGrams: 4)
        let samples = logged.toHealthNutritionSamples()
        #expect(samples.map(\.sampleType) == [HKQuantityType(.dietaryCarbohydrates), HKQuantityType(.dietaryEnergyConsumed), HKQuantityType(.dietarySugar)])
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

/// Stands in for a Nightscout server, after its `lib/server/treatments.js`. No network.
private final class FakeNightscout: URLProtocol {
    enum Version: CaseIterable {
        /// Up to 15.0.3: a POST overwrites by time and type, an `_id` is kept as sent and
        /// cannot change, a PUT fails on anything but an ObjectID.
        case old
        /// Newer: our UUID moves from `_id` to `identifier`, which then finds the treatment.
        case current
        /// Newer with UUID handling off: our UUID is dropped, a POST overwrites by time, type and amount.
        case currentWithoutUUIDs
    }

    static let host = "nightscout.test"
    private static let lock = NSLock()
    private static var version = Version.old
    private static var storedDocs: [[String: Any]] = []
    private static var storedLog: [String] = []
    private static var nextID = 0
    /// Per method, how many of the next requests fail, and whether they still take effect.
    private static var failures: [String: (count: Int, applied: Bool)] = [:]
    private static var sendsLocalTime = false
    private static var ignoresIDFilter = false

    static var docs: [[String: Any]] { lock.withLock { storedDocs } }
    static var log: [String] { lock.withLock { storedLog } }

    static func reset(_ version: Version = .old, docs: [[String: Any]] = [], sendsLocalTime: Bool = false, ignoresIDFilter: Bool = false) {
        lock.withLock {
            self.version = version
            storedDocs = docs
            storedLog = []
            failures = [:]
            self.sendsLocalTime = sendsLocalTime
            self.ignoresIDFilter = ignoresIDFilter
        }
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
                return (500, Data("private-reply".utf8))
            }
            return Self.handle(method, query: query, body: body)
        }

        if let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil) {
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        }
        client?.urlProtocol(self, didLoad: reply)
        client?.urlProtocolDidFinishLoading(self)
    }

    private static func isObjectID(_ id: String?) -> Bool { id?.count == 24 }

    private static func matches(_ doc: [String: Any], _ query: [URLQueryItem]) -> Bool {
        let createdAt = doc["created_at"] as? String ?? ""
        // Without a date or an `_id`, only the last four days.
        if !query.contains(where: { $0.name.hasPrefix("find[created_at]") || $0.name == "find[_id]" }), createdAt < Date().addingTimeInterval(-4 * 86400).toISOStringFromDate() {
            return false
        }
        return query.allSatisfy { item in
            let value = item.value ?? ""
            switch item.name {
            case "find[created_at][$gte]":
                return createdAt >= value
            case "find[created_at][$lte]":
                return createdAt <= value
            case "find[_id]":
                return ignoresIDFilter || doc["_id"] as? String == value || (version == .current && doc["identifier"] as? String == value)
            default:
                return doc[item.name.replacingOccurrences(of: "find[", with: "").replacingOccurrences(of: "]", with: "")] as? String == value
            }
        }
    }

    private static func handle(_ method: String, query: [URLQueryItem], body: Data) -> (Int, Data) {
        // `enforceDateFilter` in query.js rewrites the operand of each operator, and
        // throws on a plain string. It is skipped when the query has an `_id`.
        let names = query.map(\.name)
        if names.contains("find[created_at]"), !names.contains("find[_id]") {
            return (500, Data())
        }
        if version == .old, let id = query.first(where: { $0.name == "find[_id]" })?.value, !isObjectID(id) {
            return (500, Data())
        }

        switch method {
        case "GET":
            var found = storedDocs.filter { matches($0, query) }
            if sendsLocalTime {
                for index in found.indices {
                    found[index]["created_at"] = (found[index]["created_at"] as? String).flatMap { try? Date($0, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) }
                        .map { $0.addingTimeInterval(3600).toISOStringFromDate().replacingOccurrences(of: "Z", with: "+01:00") }
                }
            }
            return (200, (try? JSONSerialization.data(withJSONObject: found)) ?? Data())
        case "DELETE":
            storedDocs.removeAll { matches($0, query) }
        case "PUT":
            guard let doc = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
                  version != .old || isObjectID(doc["_id"] as? String)
            else { return (500, Data()) }
            guard write(doc, byID: true) else { return (500, Data()) }
        default:
            for doc in (try? JSONSerialization.jsonObject(with: body) as? [[String: Any]]) ?? [] {
                guard write(doc, byID: version != .old) else { return (500, Data()) }
            }
        }
        return (200, Data("[]".utf8))
    }

    private static func write(_ sent: [String: Any], byID: Bool) -> Bool {
        var doc = sent
        if version != .old, let id = doc["_id"] as? String, !isObjectID(id) {
            if version == .current { doc["identifier"] = id }
            doc["_id"] = nil
        }
        func same(_ other: [String: Any], _ field: String) -> Bool { other[field] as? String == doc[field] as? String }

        let id = doc["_id"] as? String
        let index = storedDocs.firstIndex { stored in
            if let identifier = doc["identifier"] as? String {
                return stored["identifier"] as? String == identifier || stored["_id"] as? String == identifier
            }
            if byID, id != nil { return same(stored, "_id") }
            return same(stored, "created_at") && same(stored, "eventType")
                && (version == .old || stored["insulin"] as? Double == doc["insulin"] as? Double)
        }

        if let index {
            let storedID = storedDocs[index]["_id"] as? String
            guard id == nil || id == storedID else { return false }
            doc["_id"] = storedID
            storedDocs[index] = doc
        } else {
            guard id == nil || !storedDocs.contains(where: { same($0, "_id") }) else { return false }
            nextID += 1
            doc["_id"] = id ?? String(format: "%024x", nextID)
            storedDocs.append(doc)
        }
        return true
    }
}

@MainActor
private final class FakeBackgroundTasks: BackgroundTasks {
    var expirations: [@MainActor @Sendable () -> Void] = []
    var ended: [Int] = []

    func beginBackgroundTask(withName taskName: String?, expirationHandler handler: (@MainActor @Sendable () -> Void)?) -> UIBackgroundTaskIdentifier {
        expirations.append(handler ?? {})
        return UIBackgroundTaskIdentifier(rawValue: expirations.count)
    }

    func endBackgroundTask(_ identifier: UIBackgroundTaskIdentifier) {
        ended.append(identifier.rawValue)
    }
}

@Suite("Nightscout insulin edits", .serialized)
struct NightscoutInsulinSyncTests {
    private let server = NightscoutInsulinSync.Server(url: "https://\(FakeNightscout.host)", apiSecret: "x")
    private let original = InsulinDelivery(starts: Date(timeIntervalSince1970: 1_700_000_000), ends: Date(timeIntervalSince1970: 1_700_000_000), units: 10, type: .mealBolus)
    private let session: URLSession
    private let sync: NightscoutInsulinSync

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeNightscout.self]
        session = URLSession(configuration: configuration)
        sync = NightscoutInsulinSync(session: session)
        FakeNightscout.reset()
    }

    private func edited(units: Double = 1, minutes: Double = 0, type: InsulinType = .mealBolus) -> InsulinDelivery {
        let time = original.starts.addingTimeInterval(minutes * 60)
        return InsulinDelivery(id: original.id, starts: time, ends: time, units: units, type: type)
    }

    /// A treatment as a server may already hold it.
    private func doc(_ delivery: InsulinDelivery, id: String) throws -> [String: Any] {
        var doc = try #require(delivery.toNightscoutInsulinDelivery())
        doc["_id"] = id
        return doc
    }

    private var doses: [Double] { FakeNightscout.docs.compactMap { $0["insulin"] as? Double } }

    private func expectOnly(_ delivery: InsulinDelivery, _ comment: Comment? = nil) {
        #expect(doses == [delivery.units], comment)
        #expect(FakeNightscout.docs.first?["created_at"] as? String == delivery.starts.toISOStringFromDate(), comment)
        #expect(FakeNightscout.docs.first?["eventType"] as? String == delivery.type.toNightscoutEventType(), comment)
    }

    @Test("a dose logged with Siri is uploaded once")
    @MainActor
    func siriDose() async throws {
        URLProtocol.registerClass(FakeNightscout.self)
        defer { URLProtocol.unregisterClass(FakeNightscout.self) }
        var state: DirectState = AppState(defaults: makeTestDefaults())
        state.nightscoutUpload = true
        state.nightscoutURL = server.url
        state.nightscoutApiSecret = "x"
        let middleware = nightscoutMiddleware()
        _ = middleware(state, .exportInsulinStoredOutsideStore(insulinDelivery: original), state)

        let deadline = Date().addingTimeInterval(10)
        while doses.isEmpty, Date() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        expectOnly(original)
        #expect(FakeNightscout.log == ["POST"])
    }

    @Test("Siri and the notification buttons can reach the running store")
    @MainActor
    func storeIsReachable() throws {
        #expect(AppStore.current != nil)
        let delegate = try #require(UNUserNotificationCenter.current().delegate as? DOSBTSAppDelegate)
        #expect(delegate.store != nil)
    }

    @Test("every kind of edit leaves exactly one treatment, with the new values", arguments: FakeNightscout.Version.allCases)
    fileprivate func edits(version: FakeNightscout.Version) async {
        FakeNightscout.reset(version)
        sync.add([original], to: server)
        for edit in [edited(), edited(minutes: 30), edited(units: 2, minutes: 30, type: .correctionBolus), edited(units: 3), edited(units: 3), original] {
            await sync.replace(edit, on: server).value
            expectOnly(edit, "\(version): \(edit)")
        }
    }

    @Test("an edit also replaces a treatment an older server stored under our UUID", arguments: FakeNightscout.Version.allCases)
    fileprivate func editsAfterServerUpgrade(version: FakeNightscout.Version) async throws {
        for edit in [edited(), edited(minutes: 30), edited(type: .snackBolus)] {
            FakeNightscout.reset(version, docs: [try doc(original, id: original.id.uuidString)])
            await sync.replace(edit, on: server).value
            expectOnly(edit, "\(version): \(edit)")
        }
    }

    @Test("leftover copies go, also one at the same time and type with the old amount", arguments: FakeNightscout.Version.allCases)
    fileprivate func leftoverCopies(version: FakeNightscout.Version) async throws {
        FakeNightscout.reset(version, docs: [
            try doc(original, id: "00000000000000000000000a"),
            try doc(edited(units: 4), id: "00000000000000000000000b"),
            try doc(edited(units: 5, minutes: 60), id: "00000000000000000000000c")
        ])
        await sync.replace(edited(), on: server).value
        expectOnly(edited())
    }

    @Test("two leftovers at the same old time do not keep a third one alive", arguments: FakeNightscout.Version.allCases)
    fileprivate func leftoversSharingATime(version: FakeNightscout.Version) async throws {
        FakeNightscout.reset(version, docs: [
            try doc(original, id: "00000000000000000000000a"),
            try doc(edited(units: 5, minutes: 60), id: "00000000000000000000000b"),
            try doc(edited(units: 6, minutes: 60), id: "00000000000000000000000c"),
            try doc(edited(units: 7, minutes: 90), id: "00000000000000000000000d")
        ])
        await sync.replace(edited(), on: server).value
        expectOnly(edited())
    }

    @Test("with an ObjectID the treatment is replaced by it, without a delete")
    func objectIDUsesPut() async {
        FakeNightscout.reset(.current)
        sync.add([original], to: server)
        await sync.replace(edited(minutes: 30), on: server).value
        #expect(FakeNightscout.log == ["POST", "GET", "PUT", "GET"])
    }

    @Test("a server that answers in local time is understood", arguments: FakeNightscout.Version.allCases)
    fileprivate func localTime(version: FakeNightscout.Version) async throws {
        FakeNightscout.reset(version, docs: [try doc(original, id: original.id.uuidString)], sendsLocalTime: true)
        await sync.replace(edited(), on: server).value
        expectOnly(edited())
        await sync.replace(edited(minutes: 30), on: server).value
        expectOnly(edited(minutes: 30))
    }

    @Test("copies that cannot be told apart are not deleted")
    func indistinguishableCopies() async throws {
        FakeNightscout.reset(.current, docs: [try doc(original, id: "00000000000000000000000a"), try doc(edited(units: 4), id: "00000000000000000000000b")], ignoresIDFilter: true)
        await sync.replace(edited(), on: server).value
        #expect(doses == [1, 4])
        #expect(!FakeNightscout.log.contains("DELETE"))
    }

    @Test("a delete also reaches an old dose, and undoing it brings it back once", arguments: FakeNightscout.Version.allCases)
    fileprivate func deleteAndUndo(version: FakeNightscout.Version) async {
        FakeNightscout.reset(version)
        sync.add([original], to: server)
        await sync.delete(original, from: server).value
        #expect(doses.isEmpty)

        await sync.replace(original, on: server).value
        expectOnly(original)

        // The delete never arrived, so there is nothing to bring back.
        FakeNightscout.fail("DELETE", count: 1)
        sync.delete(original, from: server)
        await sync.replace(original, on: server).value
        expectOnly(original)
    }

    @Test("an edit only touches its own dose", arguments: FakeNightscout.Version.allCases)
    fileprivate func otherDoseUntouched(version: FakeNightscout.Version) async {
        FakeNightscout.reset(version)
        let other = InsulinDelivery(starts: original.starts.addingTimeInterval(1800), ends: original.starts.addingTimeInterval(1800), units: 7, type: .mealBolus)
        sync.add([original, other], to: server)
        await sync.replace(edited(minutes: 60), on: server).value
        #expect(doses.sorted() == [1, 7])

        // Onto the other dose's minute and type. An old server refuses; nothing is lost.
        await sync.replace(edited(minutes: 30), on: server).value
        #expect(doses.sorted() == [1, 7])
    }

    @Test("a dose that never reached the server is added", arguments: FakeNightscout.Version.allCases)
    fileprivate func missingDose(version: FakeNightscout.Version) async {
        FakeNightscout.reset(version)
        await sync.replace(edited(minutes: 30), on: server).value
        expectOnly(edited(minutes: 30))
    }

    @Test("a failed lookup or write keeps the old dose", arguments: FakeNightscout.Version.allCases, ["GET", "write"])
    fileprivate func failureKeepsOld(version: FakeNightscout.Version, failing: String) async {
        FakeNightscout.reset(version)
        await sync.add([original], to: server).value
        for method in failing == "GET" ? ["GET"] : ["POST", "PUT"] { FakeNightscout.fail(method) }
        await sync.replace(edited(minutes: 30), on: server).value
        expectOnly(original)
        #expect(!FakeNightscout.log.contains("DELETE"))
    }

    @Test("a write that arrived without a reply still ends as one dose", arguments: FakeNightscout.Version.allCases)
    fileprivate func lostReply(version: FakeNightscout.Version) async {
        FakeNightscout.reset(version)
        await sync.add([original], to: server).value
        for method in ["POST", "PUT"] { FakeNightscout.fail(method, count: 1, applied: true) }
        await sync.replace(edited(minutes: 30), on: server).value
        expectOnly(edited(minutes: 30))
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

    @Test("the log names method and status, never the reply or the address")
    func logIsPrivate() async {
        final class Log { var lines: [String] = [] }
        let log = Log()
        let sync = NightscoutInsulinSync(session: session, logError: { log.lines.append($0) })
        let server = NightscoutInsulinSync.Server(url: server.url + "/token-abc", apiSecret: "x")
        let nowhere = NightscoutInsulinSync.Server(url: "unsupported://token-abc", apiSecret: "x")
        FakeNightscout.fail("POST")
        sync.add([original], to: server)
        await sync.add([original], to: nowhere).value

        #expect(log.lines.count == 2)
        #expect(log.lines.first?.contains("POST treatments: status 500") == true)
        #expect(!log.lines.joined().contains("private-reply"))
        #expect(!log.lines.joined().contains("token-abc"))
    }

    @Test("background time is asked for per dose and given back once, on success, failure and expiry")
    @MainActor func backgroundTime() async {
        let tasks = FakeBackgroundTasks()
        let sync = NightscoutInsulinSync(session: session, backgroundTasks: tasks)
        await sync.add([original], to: server).value
        FakeNightscout.fail("GET")
        await sync.replace(edited(), on: server).value
        #expect(tasks.ended == [1, 2])

        let running = sync.delete(original, from: server)
        while tasks.expirations.count < 3 { await Task.yield() }
        tasks.expirations[2]()
        #expect(tasks.ended == [1, 2, 3])
        await running.value
        #expect(tasks.ended == [1, 2, 3])
        #expect(doses.isEmpty)
    }

    @Test("the middleware sends an edit, and the undo of a delete", arguments: [false, true])
    func middleware(restores: Bool) async throws {
        URLProtocol.registerClass(FakeNightscout.self)
        defer { URLProtocol.unregisterClass(FakeNightscout.self) }
        var state = AppState(defaults: makeTestDefaults())
        state.nightscoutUpload = true
        state.nightscoutURL = server.url
        state.nightscoutApiSecret = "x"

        let action = restores ? DirectAction.restoreInsulinDelivery(insulinDelivery: edited()) : .updateInsulinDelivery(insulinDelivery: edited())
        _ = nightscoutMiddleware()(state, action, state)

        for _ in 0 ..< 100 where doses.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        #expect(doses == [1])
    }
}

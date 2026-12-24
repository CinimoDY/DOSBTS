//
//  HealthMeals.swift
//  DOSBTSApp
//
//  Which meals an Apple Health import adds, corrects or removes (DMNC-1888). No Health queries here.
//

import Foundation
import GRDB
import HealthKit

/// What an import needs from a carb sample. A struct because the source of an
/// `HKQuantitySample` cannot be set, so tests could not tell two apps apart.
struct HealthCarbs: Codable, Equatable {
    let uuid: UUID
    let syncIdentifier: String?
    let sourceID: String
    let sourceName: String
    let date: Date
    let grams: Double
    var nutrients = HealthNutrients()

    /// The same food as far as Health can tell: within 5 minutes and 0.1 g.
    func matches(date otherDate: Date, grams otherGrams: Double?) -> Bool {
        guard let otherGrams else { return false }
        return abs(otherDate.timeIntervalSince(date)) < 300 && abs(otherGrams - grams) < 0.1
    }

    func hasSameTime(as other: HealthCarbs) -> Bool { abs(date.timeIntervalSince(other.date)) < 1 }
    func hasSameGrams(as other: HealthCarbs) -> Bool { abs(grams - other.grams) < 0.01 }
}

extension HealthCarbs {
    init(_ sample: HKQuantitySample, nutrients: HealthNutrients) {
        uuid = sample.uuid
        syncIdentifier = sample.metadata?[HKMetadataKeySyncIdentifier] as? String
        sourceID = sample.sourceRevision.source.bundleIdentifier
        sourceName = sample.sourceRevision.source.name
        date = sample.startDate
        grams = sample.quantity.doubleValue(for: .gram())
        self.nutrients = nutrients
    }
}

/// Entries the user deleted. Their samples are still in Health, so the next sync would
/// bring them back.
enum DeletedHealthImports {
    private static let key = "libre-direct.settings.deleted-health-imports"
    private static let limit = 500

    static func ids(in defaults: UserDefaults = .standard) -> Set<UUID> {
        Set((defaults.stringArray(forKey: key) ?? []).compactMap(UUID.init(uuidString:)))
    }

    /// Workouts stored before they took Health's UUID can only be known by their start.
    static func workoutStarts(in defaults: UserDefaults = .standard) -> Set<Date> {
        Set((defaults.stringArray(forKey: key) ?? []).compactMap(TimeInterval.init).map(Date.init(timeIntervalSince1970:)))
    }

    static func add(_ id: UUID, to defaults: UserDefaults = .standard) {
        add(id.uuidString, to: defaults)
    }

    static func addWorkout(startingAt start: Date, to defaults: UserDefaults = .standard) {
        add(String(start.toRounded(on: 1, .minute).timeIntervalSince1970), to: defaults)
    }

    private static func add(_ entry: String, to defaults: UserDefaults) {
        let stored = (defaults.stringArray(forKey: key) ?? []).filter { $0 != entry }
        defaults.set(Array((stored + [entry]).suffix(limit)), forKey: key)
    }
}

// MARK: - Nutrients

enum HealthNutrient: CaseIterable {
    case protein, fat, calories, fiber, sugar

    var identifier: HKQuantityTypeIdentifier {
        switch self {
        case .protein: return .dietaryProtein
        case .fat: return .dietaryFatTotal
        case .calories: return .dietaryEnergyConsumed
        case .fiber: return .dietaryFiber
        case .sugar: return .dietarySugar
        }
    }

    var unit: HKUnit { self == .calories ? .kilocalorie() : .gram() }

    fileprivate var field: WritableKeyPath<HealthNutrients, Double?> {
        switch self {
        case .protein: return \.protein
        case .fat: return \.fat
        case .calories: return \.calories
        case .fiber: return \.fiber
        case .sugar: return \.sugar
        }
    }
}

/// nil is unknown, never 0.
struct HealthNutrients: Codable, Equatable {
    var protein: Double?
    var fat: Double?
    var calories: Double?
    var fiber: Double?
    var sugar: Double?
}

/// One nutrition sample, reduced to what tells which food it belongs to.
struct HealthAmount {
    let uuid: UUID
    let sourceID: String
    let date: Date
    let foodName: String?
    let value: Double
}

extension HealthAmount {
    init(_ sample: HKQuantitySample, unit: HKUnit) {
        uuid = sample.uuid
        sourceID = sample.sourceRevision.source.bundleIdentifier
        date = sample.startDate
        foodName = sample.metadata?[HKMetadataKeyFoodType] as? String
        value = sample.quantity.doubleValue(for: unit)
    }
}

/// The nutrients of each carb sample, by its UUID. Samples belong together when their app
/// saved them as one food, or else at the same moment under the same name. Where that fits
/// more than one carb sample, the nutrients stay unknown.
func matchNutrients(to carbs: [HealthAmount], amounts: [HealthNutrient: [HealthAmount]], foods: [Set<UUID>]) -> [UUID: HealthNutrients] {
    enum Food: Hashable {
        case saved(Int)
        case logged(source: String, date: Date, name: String?)
    }

    var savedFoods: [UUID: Int] = [:]
    for (index, food) in foods.enumerated() {
        food.forEach { savedFoods[$0] = index }
    }
    func food(of amount: HealthAmount) -> Food {
        savedFoods[amount.uuid].map(Food.saved) ?? .logged(source: amount.sourceID, date: amount.date, name: amount.foodName)
    }

    let nutrientsByFood = amounts.reduce(into: [Food: HealthNutrients]()) { result, entry in
        for amount in entry.value {
            let key = food(of: amount)
            let sum = result[key]?[keyPath: entry.key.field] ?? 0
            result[key, default: HealthNutrients()][keyPath: entry.key.field] = sum + amount.value
        }
    }

    return Dictionary(grouping: carbs, by: food).reduce(into: [:]) { result, group in
        if group.value.count == 1 {
            result[group.value[0].uuid] = nutrientsByFood[group.key]
        }
    }
}

// MARK: - Following Health

/// Which meal a carb sample stands for. A link whose meal is gone means the user deleted it here.
struct HealthSampleLink: Equatable {
    var sample: HealthCarbs
    var mealID: UUID
    let linkedAt: Date
    /// Health reported the sample as deleted. Its app may save the replacement only later.
    var deletedAt: Date?
    /// The meal as it was when that deletion removed it here.
    var removedMeal: MealEntry?
}

/// Brings the stored meals in line with what other apps have in Health.
///
/// Health samples can't be edited: an app deletes one and saves another with a new UUID. Some
/// do that for the whole day when one food changes, and two apps can report the same meal. So
/// every sample is linked to its meal. The meal keeps its id, and takes only the values that
/// differ in Health, so what the user corrected here stays.
struct HealthMealSync {
    private(set) var meals: [UUID: MealEntry]
    private(set) var links: [UUID: HealthSampleLink]
    private let mealsBefore: [UUID: MealEntry]
    private let linksBefore: [UUID: HealthSampleLink]

    init(meals: [MealEntry], links: [HealthSampleLink]) {
        self.meals = Dictionary(meals.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        self.links = Dictionary(links.map { ($0.sample.uuid, $0) }, uniquingKeysWith: { $1 })
        mealsBefore = self.meals
        linksBefore = self.links
    }

    // MARK: What changed

    var added: [MealEntry] { meals.values.filter { mealsBefore[$0.id] == nil }.sorted { $0.timestamp < $1.timestamp } }
    var updated: [MealEntry] { meals.values.filter { meal in mealsBefore[meal.id].map { $0 != meal } ?? false } }
    var removed: [MealEntry] { mealsBefore.values.filter { meals[$0.id] == nil } }
    var savedLinks: [HealthSampleLink] { links.values.filter { linksBefore[$0.sample.uuid] != $0 } }
    var removedLinkIDs: [UUID] { linksBefore.keys.filter { links[$0] == nil } }

    // MARK: Sync

    /// How long a deleted sample waits for a replacement with other carbs.
    static let replacementWait: TimeInterval = 48 * 3600
    /// An app that saves the new sample before it deletes the old one does both within this time.
    private static let rewriteTime: TimeInterval = 3600

    /// - Parameters:
    ///   - deletedInHealth: samples Health reported as deleted. One that is only missing from
    ///     `samples` says nothing: its app may be switched off, or the permission withdrawn.
    ///   - deletedHere: imported meals the user deleted before samples were linked.
    ///   - firstTime: older samples are only used to recognise meals, not to add them.
    mutating func apply(samples: [HealthCarbs], deletedInHealth: Set<UUID> = [], deletedHere: Set<UUID> = [], excludedSources: Set<String> = [], addingFrom firstTime: Date, now: Date) {
        // Imported before samples were linked. Its app is unknown, so with one switched off it stays.
        let linkedMeals = Set(links.values.map(\.mealID))
        for id in deletedInHealth where !linkedMeals.contains(id) && links[id] == nil && excludedSources.isEmpty {
            guard let meal = meals[id], meal.isImported, let carbs = meal.carbsGrams else { continue }
            let sample = HealthCarbs(uuid: id, syncIdentifier: nil, sourceID: "", sourceName: "", date: meal.timestamp, grams: carbs)
            links[id] = HealthSampleLink(sample: sample, mealID: id, linkedAt: now)
        }
        let deleted = deletedInHealth.filter { links[$0] != nil && links[$0]?.deletedAt == nil }
        deleted.forEach { links[$0]?.deletedAt = now }

        var new: [HealthCarbs] = []
        for sample in samples {
            if let link = links[sample.uuid] {
                // Nutrients can turn up later, once their permission is given.
                if link.sample != sample {
                    correct(link.mealID, from: link.sample, to: sample, now: now)
                    links[sample.uuid]?.sample = sample
                }
            } else if meals[sample.uuid] != nil || deletedHere.contains(sample.uuid) {
                // Imported before samples were linked.
                links[sample.uuid] = HealthSampleLink(sample: sample, mealID: sample.uuid, linkedAt: now)
                correct(sample.uuid, from: sample, to: sample, now: now)
            } else {
                new.append(sample)
            }
        }

        let current = Set(samples.map(\.uuid))
        replaceDeleted(with: &new, current: current, now: now)
        replaceDeletedLater(deleted, now: now)

        var tooOld: [HealthCarbs] = []
        for sample in new {
            if let mealID = mealReportedElsewhere(sample, current: current) {
                // Its app rewrote it, too long ago for Health to report the deletion.
                for (id, link) in links where link.mealID == mealID && link.deletedAt == nil && link.sample.sourceID == sample.sourceID && !current.contains(id) {
                    links[id] = nil
                }
                links[sample.uuid] = HealthSampleLink(sample: sample, mealID: mealID, linkedAt: now)
            } else if sample.date < firstTime {
                tooOld.append(sample)
            } else {
                links[sample.uuid] = HealthSampleLink(sample: sample, mealID: sample.uuid, linkedAt: now)
                meals[sample.uuid] = MealEntry(id: sample.uuid, timestamp: sample.date, mealDescription: sample.sourceName, carbsGrams: sample.grams, nutrients: sample.nutrients)
            }
        }

        for id in deleted {
            guard let link = links[id], !excludedSources.contains(link.sample.sourceName),
                  !links.values.contains(where: { $0.mealID == link.mealID && $0.deletedAt == nil }),
                  // Rewritten, not deleted, but its new sample is too old to be added.
                  !tooOld.contains(where: { $0.sourceID == link.sample.sourceID && $0.hasSameTime(as: link.sample) }),
                  let meal = meals[link.mealID], canChange(meal, now: now) else { continue }
            meals[meal.id] = nil
            setRemovedMeal(meal, of: meal.id)
        }
    }

    // MARK: Private

    private func canChange(_ meal: MealEntry, now: Date) -> Bool {
        meal.isImported && !EntryLock.isLocked(meal.timestamp, now: now)
    }

    /// On every deleted sample of the meal: any of them can bring it back.
    private mutating func setRemovedMeal(_ meal: MealEntry?, of mealID: UUID) {
        for (id, link) in links where link.mealID == mealID && link.deletedAt != nil {
            links[id]?.removedMeal = meal
        }
    }

    /// Finds the new sample for each deleted one. The surest signs go first, for all samples,
    /// so that a rewritten day is not matched up wrongly. The same carbs at another time are
    /// other food: at worst the user's own name for it is lost, never the right amount.
    private mutating func replaceDeleted(with new: inout [HealthCarbs], current: Set<UUID>, now: Date) {
        let signs: [(isSame: (HealthCarbs, HealthCarbs) -> Bool, isSure: Bool)] = [
            ({ $0.syncIdentifier != nil && $0.syncIdentifier == $1.syncIdentifier }, true),
            ({ $0.hasSameTime(as: $1) && $0.hasSameGrams(as: $1) }, true),
            ({ $0.hasSameTime(as: $1) }, false),
        ]

        for (isSame, isSure) in signs {
            let waiting = links.values
                .filter { link in link.deletedAt.map { isSure || $0 > now.addingTimeInterval(-Self.replacementWait) } ?? false }
                .sorted(by: isReplacedFirst)

            for link in waiting {
                let matches = new.filter { $0.sourceID == link.sample.sourceID && isSame(link.sample, $0) }
                guard let replacement = matches.first else { continue }
                if !isSure {
                    // A meal deleted here is only kept out on a sure sign: better one too many than one lost.
                    guard meals[link.mealID] != nil || link.removedMeal != nil else { continue }
                    // More than one possible pair: no guessing.
                    let rivals = waiting.filter { links[$0.sample.uuid] != nil && $0.sample.sourceID == replacement.sourceID && isSame($0.sample, replacement) }
                    guard matches.count == 1, rivals.count == 1 else { continue }
                }

                var mealID = link.mealID
                if meals[mealID] == nil, let meal = link.removedMeal {
                    if let other = mealReportedElsewhere(replacement, current: current) {
                        // Logged again in the meantime.
                        mealID = other
                    } else {
                        meals[mealID] = meal
                        setRemovedMeal(nil, of: mealID)
                    }
                }
                if mealID == link.mealID {
                    correct(mealID, from: link.sample, to: replacement, now: now)
                }
                links[link.sample.uuid] = nil
                links[replacement.uuid] = HealthSampleLink(sample: replacement, mealID: mealID, linkedAt: now)
                new.removeAll { $0.uuid == replacement.uuid }
            }
        }
    }

    /// Of two alike, the one whose meal is still there is replaced first, then the one that
    /// was deleted last. The rest only keeps the order the same every time.
    private func isReplacedFirst(_ first: HealthSampleLink, _ second: HealthSampleLink) -> Bool {
        func rank(_ link: HealthSampleLink) -> Int { meals[link.mealID] != nil ? 0 : link.removedMeal != nil ? 1 : 2 }
        func order(_ link: HealthSampleLink) -> (Int, TimeInterval, TimeInterval, String) {
            (rank(link), -(link.deletedAt?.timeIntervalSinceReferenceDate ?? 0), link.sample.date.timeIntervalSinceReferenceDate, link.sample.uuid.uuidString)
        }
        return order(first) < order(second)
    }

    /// The new sample can come first: then it was imported as a meal of its own until the
    /// deletion followed. The older meal stays, with what the user corrected.
    private mutating func replaceDeletedLater(_ deleted: Set<UUID>, now: Date) {
        for old in deleted.compactMap({ links[$0] }).sorted(by: isReplacedFirst) {
            let copy = links.values.first { link in
                link.deletedAt == nil && link.mealID != old.mealID
                    && link.sample.sourceID == old.sample.sourceID
                    && link.sample.hasSameTime(as: old.sample) && link.sample.hasSameGrams(as: old.sample)
                    && link.linkedAt > old.linkedAt && link.linkedAt > now.addingTimeInterval(-Self.rewriteTime)
                    && isAsImported(link)
            }
            guard let copy, let meal = meals[copy.mealID], canChange(meal, now: now) else { continue }
            meals[meal.id] = nil
            links[copy.sample.uuid]?.mealID = old.mealID
            links[old.sample.uuid] = nil
        }
    }

    private func isAsImported(_ link: HealthSampleLink) -> Bool {
        guard let meal = meals[link.mealID], link.mealID == link.sample.uuid else { return false }
        return meal.mealDescription == link.sample.sourceName && link.sample.matches(date: meal.timestamp, grams: meal.carbsGrams)
    }

    /// The meal that another app, or the user here, already logged for the same food.
    /// Two alike from one app are two servings, as long as Health still has both.
    private func mealReportedElsewhere(_ sample: HealthCarbs, current: Set<UUID>) -> UUID? {
        if let id = sample.syncIdentifier.flatMap(UUID.init(uuidString:)), meals[id] != nil { return id }

        let live = links.values.filter { $0.deletedAt == nil }
        let ownMeals = Set(live.filter { $0.sample.sourceID == sample.sourceID && current.contains($0.sample.uuid) }.map(\.mealID))

        // As Health has the other sample: the meal may have been corrected here since.
        let copies = live.filter { !ownMeals.contains($0.mealID) && sample.matches(date: $0.sample.date, grams: $0.sample.grams) }
        if let copy = copies.min(by: { ($0.sample.date, $0.mealID.uuidString) < ($1.sample.date, $1.mealID.uuidString) }) { return copy.mealID }

        return meals.values
            .filter { !ownMeals.contains($0.id) && sample.matches(date: $0.timestamp, grams: $0.carbsGrams) }
            .min { ($0.timestamp, $0.id.uuidString) < ($1.timestamp, $1.id.uuidString) }?.id
    }

    private mutating func correct(_ mealID: UUID, from before: HealthCarbs, to after: HealthCarbs, now: Date) {
        guard let meal = meals[mealID], canChange(meal, now: now) else { return }
        let carbsChanged = !after.hasSameGrams(as: before)
        var nutrients = HealthNutrients(protein: meal.proteinGrams, fat: meal.fatGrams, calories: meal.calories, fiber: meal.fiberGrams, sugar: meal.sugarGrams)

        if carbsChanged {
            nutrients = after.nutrients
        } else if let carbs = meal.carbsGrams, abs(carbs - before.grams) < 0.01 {
            for nutrient in HealthNutrient.allCases {
                nutrients[keyPath: nutrient.field] = after.nutrients[keyPath: nutrient.field] ?? nutrients[keyPath: nutrient.field]
            }
        } // Else the user changed the amount here, and nutrients for the full amount don't fit.

        meals[mealID] = MealEntry(
            id: mealID,
            timestamp: after.hasSameTime(as: before) ? meal.timestamp : after.date,
            mealDescription: meal.mealDescription,
            carbsGrams: carbsChanged ? after.grams : meal.carbsGrams,
            nutrients: nutrients,
            analysisSessionId: meal.analysisSessionId
        )
    }
}

private extension MealEntry {
    init(id: UUID, timestamp: Date, mealDescription: String, carbsGrams: Double?, nutrients: HealthNutrients, analysisSessionId: UUID? = nil) {
        self.init(
            id: id,
            timestamp: timestamp,
            mealDescription: mealDescription,
            carbsGrams: carbsGrams,
            proteinGrams: nutrients.protein,
            fatGrams: nutrients.fat,
            calories: nutrients.calories,
            fiberGrams: nutrients.fiber,
            sugarGrams: nutrients.sugar,
            analysisSessionId: analysisSessionId,
            isImported: true
        )
    }
}

// MARK: - Storage

extension HealthSampleLink: FetchableRecord, PersistableRecord {
    static let databaseTableName = "HealthSampleLink"

    /// JSON, only read here. New fields must be optional, in `HealthCarbs` and `MealEntry` too:
    /// one row that can't be decoded stops every import.
    private struct Content: Codable {
        let sample: HealthCarbs
        let linkedAt: Date
        let removedMeal: MealEntry?
    }

    static func createTable(_ db: Database) throws {
        try db.create(table: databaseTableName) { t in
            t.column("id", .text).primaryKey()
            t.column("mealID", .text).notNull()
            t.column("date", .date).notNull().indexed()
            t.column("deletedAt", .date).indexed()
            t.column("content", .blob).notNull()
        }
    }

    init(row: Row) throws {
        let content = try JSONDecoder().decode(Content.self, from: row["content"])
        self.init(sample: content.sample, mealID: row["mealID"], linkedAt: content.linkedAt, deletedAt: row["deletedAt"], removedMeal: content.removedMeal)
    }

    func encode(to container: inout PersistenceContainer) throws {
        container["id"] = sample.uuid.uuidString
        container["mealID"] = mealID.uuidString
        container["date"] = sample.date
        container["deletedAt"] = deletedAt
        container["content"] = try JSONEncoder().encode(Content(sample: sample, linkedAt: linkedAt, removedMeal: removedMeal))
    }
}

extension DataStore {
    /// Reads, decides and writes in one transaction: a meal never changes without its links,
    /// and an edit made meanwhile is not overwritten.
    func syncHealthMeals(in range: DateInterval, samples: [HealthCarbs], deletedInHealth: Set<UUID> = [], now: Date, _ apply: @escaping @Sendable (inout HealthMealSync) -> Void) async throws -> HealthMealSync {
        guard let dbQueue = dbQueue else {
            throw DirectError.withMessage("Health meals: database unavailable")
        }

        return try await dbQueue.write { db in
            // Wider than the samples: a meal can have been moved within the time it can be corrected.
            let margin = Double(EntryLock.hours) * 3600
            let near = range.start.addingTimeInterval(-margin) ... range.end.addingTimeInterval(margin)
            let ids = samples.map(\.uuid.uuidString)

            var links = try HealthSampleLink
                .filter(near.contains(Column("date")) || ids.contains(Column("id")) || Column("deletedAt") > now.addingTimeInterval(-HealthMealSync.replacementWait))
                .fetchAll(db)
            // In parts: Health can report thousands the first time.
            let deleted = deletedInHealth.subtracting(links.map(\.sample.uuid)).map(\.uuidString)
            for start in stride(from: 0, to: deleted.count, by: 500) {
                let part = Array(deleted[start ..< min(start + 500, deleted.count)])
                links += try HealthSampleLink.filter(part.contains(Column("id"))).fetchAll(db)
            }
            let mealIDs = links.map(\.mealID.uuidString) + ids + samples.compactMap(\.syncIdentifier)
            let meals = try MealEntry
                .filter(near.contains(Column(MealEntry.Columns.timestamp.name)) || mealIDs.contains(Column(MealEntry.Columns.id.name)))
                .fetchAll(db)

            var sync = HealthMealSync(meals: meals, links: links)
            apply(&sync)

            for meal in sync.removed { try meal.delete(db) }
            for meal in sync.added + sync.updated { try meal.save(db) }
            for id in sync.removedLinkIDs { try HealthSampleLink.deleteOne(db, key: id.uuidString) }
            for link in sync.savedLinks { try link.save(db) }
            return sync
        }
    }
}

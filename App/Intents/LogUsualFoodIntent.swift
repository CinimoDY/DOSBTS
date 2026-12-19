//
//  LogUsualFoodIntent.swift
//  DOSBTSApp
//
//  "Log porridge": your favourites and the foods you log most, by name.
//

import AppIntents
import Foundation

// MARK: - FoodEntity

struct FoodEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Food")
    static let defaultQuery = FoodEntityQuery()

    let id: String
    let name: String
    let carbsGrams: Double

    init?(_ food: UsualFood) {
        guard let carbs = food.carbsGrams else { return nil }
        id = food.id
        name = food.name
        carbsGrams = carbs
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(SpokenStatus.grams(carbsGrams)) carbs")
    }
}

// MARK: - FoodEntityQuery

struct FoodEntityQuery: EntityStringQuery {
    func entities(for identifiers: [FoodEntity.ID]) async throws -> [FoodEntity] {
        let foods = try await DataStore.shared.usualFoods(limit: .max, minimumCount: 1)
        return identifiers.compactMap { id in foods.first { $0.id == id }.flatMap(FoodEntity.init) }
    }

    func entities(matching string: String) async throws -> [FoodEntity] {
        try await DataStore.shared.usualFoods(limit: .max, minimumCount: 1)
            .filter { $0.name.localizedStandardContains(string) }
            .prefix(20)
            .compactMap(FoodEntity.init)
    }

    func suggestedEntities() async throws -> [FoodEntity] {
        try await DataStore.shared.usualFoods().compactMap(FoodEntity.init)
    }
}

extension DataStore {
    /// From the last 90 days, plus all favourites.
    func usualFoods(limit: Int = 30, minimumCount: Int = 2) async throws -> [UsualFood] {
        let now = Date()
        let favorites = try await favoriteFoodsForNotificationAction().value
        let meals = try await getMealEntries(in: DateInterval(start: now.addingTimeInterval(-90 * 24 * 60 * 60), end: now), orWithIDs: [])
        return UsualFoods.rank(favorites: favorites, meals: meals, minimumCount: minimumCount, limit: limit)
    }
}

// MARK: - LogUsualFoodIntent

struct LogUsualFoodIntent: AppIntent {
    static let title: LocalizedStringResource = "Log a usual food"
    static let description = IntentDescription("Logs one of your favourites, or a food you log often, with its usual carbs.", categoryName: "Logging")
    static let supportedModes: IntentModes = .background

    @Parameter(title: "Food", requestValueDialog: "Which food?")
    var food: FoodEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$food)")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        // Looked up again: the carbs may have been changed since the shortcut was made.
        let foods = try await DataStore.shared.usualFoods(limit: .max, minimumCount: 1)
        guard let usual = foods.first(where: { $0.id == food.id }), let entry = usual.entry(), let carbs = entry.carbsGrams else {
            throw SiriError.foodNotFound
        }

        try await SiriLogging.log(entry)
        if let favorite = usual.favorite {
            // Only marks it as used; the meal is already stored.
            await MainActor.run { AppStore.current?.dispatch(.logFavoriteFood(favoriteFood: favorite)) }
        }
        return .result(dialog: "Logged \(food.name), \(SpokenStatus.grams(carbs)) of carbs.")
    }
}

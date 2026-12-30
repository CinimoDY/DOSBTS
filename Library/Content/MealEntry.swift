//
//  MealEntry.swift
//  DOSBTS
//

import Foundation

// MARK: - MealEntry

struct MealEntry: CustomStringConvertible, Codable, Identifiable {
    // MARK: Lifecycle

    init(timestamp: Date, mealDescription: String, carbsGrams: Double?, proteinGrams: Double? = nil, fatGrams: Double? = nil, calories: Double? = nil, fiberGrams: Double? = nil, sugarGrams: Double? = nil, analysisSessionId: UUID? = nil) {
        let roundedTimestamp = timestamp.toRounded(on: 1, .minute)

        self.id = UUID()
        self.timestamp = roundedTimestamp
        self.mealDescription = mealDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        self.carbsGrams = carbsGrams
        self.proteinGrams = proteinGrams
        self.fatGrams = fatGrams
        self.calories = calories
        self.fiberGrams = fiberGrams
        self.sugarGrams = sugarGrams
        self.timegroup = roundedTimestamp.toRounded(on: DirectConfig.timegroupRounding, .minute)
        self.analysisSessionId = analysisSessionId
        self.isImported = false
        self.foods = nil
    }

    init(id: UUID, timestamp: Date, mealDescription: String, carbsGrams: Double?, proteinGrams: Double? = nil, fatGrams: Double? = nil, calories: Double? = nil, fiberGrams: Double? = nil, sugarGrams: Double? = nil, analysisSessionId: UUID? = nil, isImported: Bool = false, foods: [MealFood]? = nil) {
        let roundedTimestamp = timestamp.toRounded(on: 1, .minute)

        self.id = id
        self.timestamp = roundedTimestamp
        self.mealDescription = mealDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        self.carbsGrams = carbsGrams
        self.proteinGrams = proteinGrams
        self.fatGrams = fatGrams
        self.calories = calories
        self.fiberGrams = fiberGrams
        self.sugarGrams = sugarGrams
        self.timegroup = roundedTimestamp.toRounded(on: DirectConfig.timegroupRounding, .minute)
        self.analysisSessionId = analysisSessionId
        self.isImported = isImported
        self.foods = foods
    }

    // MARK: Internal

    let id: UUID
    let timestamp: Date
    let mealDescription: String
    let carbsGrams: Double?
    let proteinGrams: Double?
    let fatGrams: Double?
    let calories: Double?
    let fiberGrams: Double?
    let sugarGrams: Double?
    let timegroup: Date
    let analysisSessionId: UUID?

    /// Read from Apple Health, where another app keeps it. Never exported back, not
    /// even after an edit: the other app's sample stays, so ours would count twice.
    /// False for meals imported before this was recorded.
    let isImported: Bool

    /// What was on the plate, when that was more than one food. Read it through `breakdown`.
    let foods: [MealFood]?

    var description: String {
        "{ id: \(id), timestamp: \(timestamp.toLocalTime()), mealDescription: \(mealDescription), carbsGrams: \(carbsGrams ?? 0) }"
    }
}

// MARK: Equatable

/// Compares every field, not just `id`: see `InsulinDelivery`.
extension MealEntry: Equatable {}

// MARK: Hashable

extension MealEntry: Hashable {
    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

// MARK: - Staging Plate Hydration

extension MealEntry {
    /// Build a `NutritionEstimate` for the staging plate: per-item breakdown if a matching `PersonalFood` cluster exists, otherwise a single aggregate item.
    /// The cluster holds only the items the user corrected, so it counts as the breakdown only when it adds up to the logged carbs.
    func toNutritionEstimate(personalFoods: [PersonalFood]) -> NutritionEstimate {
        let linked = analysisSessionId.map { id in
            personalFoods.filter { $0.analysisSessionId == id }
        } ?? []

        let items: [NutritionItem]
        if !linked.isEmpty, let carbsGrams, abs(linked.reduce(0) { $0 + $1.carbsG } - carbsGrams) <= 0.5 {
            items = linked.map { food in
                NutritionItem(
                    name: food.name,
                    carbsG: food.carbsG,
                    proteinG: nil,
                    fatG: nil,
                    calories: nil,
                    fiberG: nil,
                    sugarG: nil,
                    servingSize: nil
                )
            }
        } else {
            items = [
                NutritionItem(
                    name: mealDescription.isEmpty ? "Meal" : mealDescription,
                    carbsG: carbsGrams ?? 0,
                    proteinG: proteinGrams,
                    fatG: fatGrams,
                    calories: calories,
                    fiberG: fiberGrams,
                    sugarG: sugarGrams,
                    servingSize: nil
                ),
            ]
        }

        return NutritionEstimate(
            description: mealDescription,
            items: items,
            totalCarbsG: carbsGrams ?? 0,
            totalCalories: calories,
            confidence: .high,
            confidenceNotes: nil,
            rawAssistantJSON: nil
        )
    }
}

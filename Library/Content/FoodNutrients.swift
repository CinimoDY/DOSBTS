//
//  FoodNutrients.swift
//  DOSBTS
//
//  What a food contains besides carbs. A value nobody knows stays nil, never 0.
//

import Foundation

// MARK: - FoodNutrients

struct FoodNutrients: Equatable {
    var proteinG: Double?
    var fatG: Double?
    var calories: Double?
    var fiberG: Double?
    var sugarG: Double?

    /// Nil when nothing is known at all.
    var ifAnyKnown: FoodNutrients? { self == FoodNutrients() ? nil : self }

    /// Adds up foods. One food with an unknown value makes that total unknown: a sum of
    /// the others would look complete and be too low. A food without carbs has no sugar.
    static func total(_ foods: [(nutrients: FoodNutrients?, carbsG: Double)]) -> FoodNutrients {
        func sum(_ value: (FoodNutrients?, Double) -> Double?) -> Double? {
            guard !foods.isEmpty else { return nil }
            var total = 0.0
            for food in foods {
                guard let value = value(food.nutrients, food.carbsG) else { return nil }
                total += value
            }
            return total
        }

        return FoodNutrients(
            proteinG: sum { nutrients, _ in nutrients?.proteinG },
            fatG: sum { nutrients, _ in nutrients?.fatG },
            calories: sum { nutrients, _ in nutrients?.calories },
            fiberG: sum { nutrients, _ in nutrients?.fiberG },
            // Sugar is part of the carbs, so it can't be more than them.
            sugarG: sum { nutrients, carbs in
                guard let sugar = nutrients?.sugarG else { return carbs == 0 ? 0 : nil }
                return carbs == 0 ? sugar : min(sugar, carbs)
            }
        )
    }

    func scaled(by factor: Double) -> FoodNutrients {
        FoodNutrients(
            proteinG: proteinG.map { $0 * factor },
            fatG: fatG.map { $0 * factor },
            calories: calories.map { $0 * factor },
            fiberG: fiberG.map { $0 * factor },
            sugarG: sugarG.map { $0 * factor }
        )
    }
}

// MARK: - Sources

extension NutritionItem {
    var nutrients: FoodNutrients? {
        FoodNutrients(proteinG: proteinG, fatG: fatG, calories: calories, fiberG: fiberG, sugarG: sugarG).ifAnyKnown
    }
}

extension MealEntry {
    var nutrients: FoodNutrients? {
        FoodNutrients(proteinG: proteinGrams, fatG: fatGrams, calories: calories, fiberG: fiberGrams, sugarG: sugarGrams).ifAnyKnown
    }
}

extension FavoriteFood {
    var nutrients: FoodNutrients? {
        FoodNutrients(proteinG: proteinGrams, fatG: fatGrams, calories: calories, fiberG: fiberGrams, sugarG: sugarGrams).ifAnyKnown
    }
}

// MARK: - Staging plate

extension EditableFoodItem {
    /// The nutrients of the portion on the plate. The amount decides the portion; without
    /// one, or with the field emptied, the carbs do.
    var portionNutrients: FoodNutrients? {
        guard let nutrients else { return nil }
        if let currentAmountG, let baseServingG, baseServingG > 0,
           currentAmountG > 0 || carbsG == 0 {
            return nutrients.scaled(by: currentAmountG / baseServingG)
        }
        guard let nutrientsCarbsG, nutrientsCarbsG > 0 else { return nutrients }
        return nutrients.scaled(by: carbsG / nutrientsCarbsG)
    }

    /// What to save for the plate. A repeated meal whose foods are still the same keeps its
    /// own nutrients, scaled to the carbs: its rows may not know them. Otherwise the rows
    /// decide, so a replaced food never inherits what the old one contained.
    static func plateNutrients(of items: [EditableFoodItem], multiplier: Double, repeating meal: MealEntry?, stagedFrom original: [NutritionItem]) -> FoodNutrients {
        let isSameFood = items.count == original.count && items.allSatisfy { item in
            guard let index = item.originalIndex, original.indices.contains(index) else { return false }
            return item.name == original[index].name
        }
        guard let meal, isSameFood else {
            return totalNutrients(of: items, multiplier: multiplier)
        }

        let carbs = items.reduce(0) { $0 + $1.carbsG } * multiplier
        guard let mealCarbs = meal.carbsGrams, mealCarbs > 0 else { return meal.nutrients ?? FoodNutrients() }
        // Only some of several foods may have shrunk: then nobody knows the rest.
        let isEvenlyScaled = items.allSatisfy { item in
            guard let index = item.originalIndex else { return false }
            return abs(item.carbsG * multiplier - original[index].carbsG * carbs / mealCarbs) <= 0.5
        }
        return isEvenlyScaled ? meal.nutrients?.scaled(by: carbs / mealCarbs) ?? FoodNutrients() : totalNutrients(of: items, multiplier: multiplier)
    }

    static func totalNutrients(of items: [EditableFoodItem], multiplier: Double) -> FoodNutrients {
        // A row that was added and never filled in is not a food.
        let foods = items.filter { !$0.name.isEmpty || $0.carbsG > 0 }
        return FoodNutrients.total(foods.map { ($0.portionNutrients, $0.carbsG) }).scaled(by: multiplier)
    }
}

//
//  UsualFoods.swift
//  DOSBTS
//

import Foundation

// MARK: - UsualFood

/// A food that can be logged by its name alone.
struct UsualFood: Equatable, Identifiable {
    /// The name in lower case, so a shortcut made for a food keeps working when the
    /// food becomes a favourite or is logged again.
    var id: String { Self.id(for: name) }
    let name: String
    let favorite: FavoriteFood?
    /// The last time it was logged; nil for a favourite.
    let meal: MealEntry?

    var carbsGrams: Double? { favorite?.carbsGrams ?? meal?.carbsGrams }

    static func id(for name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func == (lhs: UsualFood, rhs: UsualFood) -> Bool {
        lhs.name == rhs.name && lhs.carbsGrams == rhs.carbsGrams
    }

    func entry(at now: Date = Date()) -> MealEntry? {
        if let favorite {
            return favorite.toMealEntry(timestamp: now)
        }
        guard let meal else { return nil }
        return MealEntry(
            timestamp: now,
            mealDescription: meal.mealDescription,
            carbsGrams: meal.carbsGrams,
            proteinGrams: meal.proteinGrams,
            fatGrams: meal.fatGrams,
            calories: meal.calories,
            fiberGrams: meal.fiberGrams,
            sugarGrams: meal.sugarGrams
        )
    }
}

// MARK: - UsualFoods

enum UsualFoods {
    /// Favourites first, then what was logged most often. Foods without carbs are left
    /// out: logging one by voice would look complete and isn't.
    static func rank(favorites: [FavoriteFood], meals: [MealEntry], minimumCount: Int = 2, limit: Int = 30) -> [UsualFood] {
        var foods: [UsualFood] = []
        var seen: Set<String> = []

        for favorite in favorites where favorite.carbsGrams != nil {
            // The short name is the one on the button, so it is also the one to say.
            let food = UsualFood(name: favorite.chipLabel, favorite: favorite, meal: nil)
            guard !food.id.isEmpty, seen.insert(food.id).inserted else { continue }
            seen.insert(UsualFood.id(for: favorite.mealDescription))
            foods.append(food)
        }

        let frequent = Dictionary(grouping: meals.filter { $0.carbsGrams != nil }) { UsualFood.id(for: $0.mealDescription) }
            .filter { !$0.key.isEmpty && $0.key != "meal" && $0.value.count >= minimumCount }
            .sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }

        for (id, entries) in frequent where seen.insert(id).inserted {
            guard let latest = entries.max(by: { $0.timestamp < $1.timestamp }) else { continue }
            foods.append(UsualFood(name: latest.mealDescription, favorite: nil, meal: latest))
        }

        return Array(foods.prefix(limit))
    }
}

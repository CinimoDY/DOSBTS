//
//  MealConfounders.swift
//  DOSBTS
//

import Foundation

// MARK: - MealConfounders

/// What else could have moved glucose in the 2 hours after a meal.
///
/// The one rule for a "clean" meal: the meal popup, the meal sweep, the stored meal
/// impacts and the Ratio Lab all ask here.
struct MealConfounders: Equatable {
    /// How long a meal or a correction bolus keeps acting. It counts in both directions:
    /// a meal logged as several entries shares one bolus and one rise, so its last entry
    /// is no more clean than its first.
    static let window: TimeInterval = 2 * 60 * 60

    let hasCorrectionBolus: Bool
    let hasExercise: Bool
    let hasStackedMeal: Bool

    var isClean: Bool { !hasCorrectionBolus && !hasExercise && !hasStackedMeal }
}

/// The lists must reach `MealConfounders.window` to both sides of the meal.
func detectMealConfounders(
    meal: MealEntry,
    insulinDeliveryValues: [InsulinDelivery],
    exerciseEntryValues: [ExerciseEntry],
    mealEntryValues: [MealEntry]
) -> MealConfounders {
    let start = meal.timestamp.addingTimeInterval(-MealConfounders.window)
    let end = meal.timestamp.addingTimeInterval(MealConfounders.window)

    return MealConfounders(
        hasCorrectionBolus: insulinDeliveryValues.contains {
            $0.type == .correctionBolus && $0.starts >= start && $0.starts <= end
        },
        hasExercise: exerciseEntryValues.contains {
            $0.startTime <= end && $0.endTime >= meal.timestamp
        },
        hasStackedMeal: mealEntryValues.contains {
            $0.id != meal.id && $0.timestamp >= start && $0.timestamp <= end
        }
    )
}

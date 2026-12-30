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

    /// The one closest to the meal, each.
    let correctionBolus: InsulinDelivery?
    let exercise: ExerciseEntry?
    let stackedMeal: MealEntry?

    var isClean: Bool { correctionBolus == nil && exercise == nil && stackedMeal == nil }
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

    func distance(_ time: Date) -> TimeInterval { abs(time.timeIntervalSince(meal.timestamp)) }

    return MealConfounders(
        correctionBolus: insulinDeliveryValues
            .filter { $0.type == .correctionBolus && $0.starts >= start && $0.starts <= end }
            .min { distance($0.starts) < distance($1.starts) },
        exercise: exerciseEntryValues
            .filter { $0.startTime <= end && $0.endTime >= meal.timestamp }
            .min { distance($0.startTime) < distance($1.startTime) },
        stackedMeal: mealEntryValues
            .filter { $0.id != meal.id && $0.timestamp >= start && $0.timestamp <= end }
            .min { distance($0.timestamp) < distance($1.timestamp) }
    )
}

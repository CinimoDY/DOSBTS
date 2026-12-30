//
//  MealResult.swift
//  DOSBTS
//

import Foundation

// MARK: - MealFood

/// One food of a meal, as it was on the plate.
struct MealFood: Codable, Equatable {
    let name: String
    let carbsG: Double
}

extension MealEntry {
    /// The foods with their carbs. nil once the meal's carbs were changed to something
    /// they no longer add up to.
    var breakdown: [MealFood]? {
        guard let foods, let carbsGrams, abs(foods.reduce(0) { $0 + $1.carbsG } - carbsGrams) <= 0.5 else { return nil }
        return foods
    }
}

// MARK: - MealCard

/// What the card of one meal needs besides the meal itself.
struct MealCard: Equatable {
    let mealID: UUID
    /// nil when it couldn't be read.
    let around: MealSurroundings?
    let pastRises: PastRises
    /// nil with too few meals to compare with.
    let usualRise: UsualRise?
}

struct MealSurroundings: Equatable {
    let curve: MealCurve?
    let confounders: MealConfounders
    /// Everything else logged in the 2 hours before and after, oldest first.
    let factors: [DayLogEntry]

    /// The lists may reach further than the 2 hours to both sides.
    init(meal: MealEntry, readings: [SensorGlucose], insulin: [InsulinDelivery], exercise: [ExerciseEntry], meals: [MealEntry], now: Date = Date()) {
        curve = .build(meal: meal, readings: readings, now: now)
        confounders = detectMealConfounders(meal: meal, insulinDeliveryValues: insulin, exerciseEntryValues: exercise, mealEntryValues: meals)

        let start = meal.timestamp.addingTimeInterval(-MealConfounders.window)
        let end = meal.timestamp.addingTimeInterval(MealConfounders.window)
        factors = (
            insulin.filter { $0.starts >= start && $0.starts <= end }.map(DayLogEntry.insulin)
                + exercise.filter { $0.endTime >= start && $0.startTime <= end }.map(DayLogEntry.exercise)
                + meals.filter { $0.id != meal.id && $0.timestamp >= start && $0.timestamp <= end }.map(DayLogEntry.meal)
        ).sorted { $0.time < $1.time }
    }
}

/// How far glucose rose after the user's own meals, whatever they were. Clean meals only.
struct UsualRise: Equatable {
    static let needed = 10

    enum Size { case small, usual, big }

    let mealCount: Int
    /// Half of the meals rose between these two.
    let low: Int
    let high: Int

    init?(rises: [Int]) {
        guard rises.count >= Self.needed else { return nil }
        let sorted = rises.sorted().map(Double.init)
        mealCount = sorted.count
        // Below 0 glucose only fell: that is no rise.
        low = max(0, Int(RatioEstimator.percentile(sorted, 0.25).rounded()))
        high = max(0, Int(RatioEstimator.percentile(sorted, 0.75).rounded()))
    }

    /// In the unit shown, so the word never contradicts the numbers beside it.
    func size(of rise: Int, glucoseUnit: GlucoseUnit) -> Size {
        func shown(_ value: Int) -> String { value.asGlucose(glucoseUnit: glucoseUnit) }
        if rise > high, shown(rise) != shown(high) { return .big }
        return rise < low && shown(rise) != shown(low) ? .small : .usual
    }
}

/// How far glucose rose after the same meal before, newest first. Clean meals only.
struct PastRises: Equatable {
    static let shown = 4
    /// One time says nothing about the next.
    static let needed = 2
    /// What Siri calls a meal without a name.
    static let unnamed = "meal"

    let rises: [Int]

    var average: Int? {
        guard rises.count >= Self.needed else { return nil }
        return Int((Double(rises.reduce(0, +)) / Double(rises.count)).rounded())
    }

    /// The same name and about the same carbs. Meals named after the app they came from,
    /// or not named at all, share a name without being the same food.
    static func same(as meal: MealEntry, among meals: [MealEntry]) -> [MealEntry] {
        guard let carbs = meal.carbsGrams, !meal.mealDescription.isEmpty,
              meal.mealDescription.localizedCaseInsensitiveCompare(unnamed) != .orderedSame
        else { return [] }
        let named = meals.filter { $0.mealDescription.localizedCaseInsensitiveCompare(meal.mealDescription) == .orderedSame }
        guard !meal.isImported, !named.contains(where: \.isImported) else { return [] }
        return named.filter { past in past.carbsGrams.map { abs($0 - carbs) <= carbs / 4 } ?? false }
    }
}

// MARK: - MealResult

/// What the meal card says two hours after a meal, in words.
enum MealResult: Equatable {
    /// The 2 hours are not over.
    case pending(until: Date)
    case rise(Int)
    /// The rise can't be put down to this meal.
    case none(reason: String)

    init(meal: MealEntry, around: MealSurroundings, now: Date = Date()) {
        let end = meal.timestamp.addingTimeInterval(ResponseKernel.mealLagSeconds)
        // What else happened is known before the 2 hours are over, and stays.
        if let reason = around.confounders.reason(for: meal) {
            self = .none(reason: reason)
        } else if now < end {
            self = .pending(until: end)
        } else if let change = around.curve?.change {
            self = .rise(change)
        } else {
            self = .none(reason: "Gaps in the readings could hide the highest value.")
        }
    }
}

extension MealConfounders {
    func reason(for meal: MealEntry) -> String? {
        if let stackedMeal {
            let name = stackedMeal.mealDescription.isEmpty ? "something else" : stackedMeal.mealDescription
            return "You also ate \(name) \(Self.distance(from: meal.timestamp, to: stackedMeal.timestamp)), so the rise can't be put down to this meal alone."
        }
        if let bolus {
            let distance = Self.distance(from: meal.timestamp, to: bolus.starts)
            return bolus.type == .correctionBolus
                ? "You took correction insulin \(distance), which lowers glucose too."
                : "You took meal insulin \(distance). That changes how far glucose rises."
        }
        if let exercise {
            return "You were active in the 2 hours after it (\(exercise.activityType)), which can lower glucose."
        }
        return nil
    }

    static func distance(from meal: Date, to other: Date) -> String {
        let minutes = Int((other.timeIntervalSince(meal) / 60).rounded())
        switch minutes {
        case 0: return "at the same time"
        case 1...: return "\(minutes) min later"
        default: return "\(-minutes) min before"
        }
    }
}

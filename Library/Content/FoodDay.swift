//
//  FoodDay.swift
//  DOSBTS
//
//  The Digest's food day: one row per meal with its carbs and how far glucose
//  rose in the 2 hours after it, plus the day's carbs next to the user's usual.
//
//  Anything that was not logged or not measured stays nil / its own case. It
//  must never turn into a 0.
//

import Foundation

// MARK: - FoodDay

struct FoodDay: Equatable {
    enum Rise: Equatable {
        /// Peak minus baseline in mg/dL, signed (`ResponseKernel`'s meal window).
        case measured(Int)
        /// The 2-hour window has not closed yet.
        case inProgress
        /// Too few readings to say anything.
        case noReadings
    }

    struct Meal: Equatable, Identifiable {
        let entry: MealEntry
        let rise: Rise

        var id: UUID { entry.id }

        /// Filled 5 g blocks. Any logged carbs get at least one; the cap only
        /// stops a typo from drawing hundreds (the grams are shown as logged).
        var blocks: Int {
            guard let carbs = entry.carbsGrams, carbs > 0 else { return 0 }
            return Int(min(max((carbs / FoodDay.gramsPerBlock).rounded(), 1), FoodDay.maxBlocks))
        }
    }

    static let gramsPerBlock: Double = 5
    static let maxBlocks: Double = 60
    /// Days before the shown one that the usual is taken from.
    static let usualLookbackDays = 28
    /// Fewer days with logged carbs than this and there is no usual yet.
    static let usualMinDays = 5

    let meals: [Meal]
    /// Sum of the carbs that were logged; nil when no meal has any.
    let loggedCarbs: Double?
    /// Some meals have carbs and others don't, so the sum is a minimum.
    var isTotalIncomplete: Bool {
        loggedCarbs != nil && meals.contains { $0.entry.carbsGrams == nil }
    }

    /// Median daily carbs over the lookback; nil below `usualMinDays`.
    let usualCarbs: Double?
    /// Days with logged carbs in the lookback.
    let usualDays: Int

    /// `meals` covers the lookback plus `date`; `readings` covers `date` plus
    /// the meal window either side. Both time-sorted.
    static func build(date: Date, meals: [MealEntry], readings: [SensorGlucose], now: Date, calendar: Calendar = .current) -> FoodDay {
        let day = calendar.startOfDay(for: date)
        let byDay = Dictionary(grouping: meals) { calendar.startOfDay(for: $0.timestamp) }

        let rows = (byDay[day] ?? []).map { meal in
            Meal(entry: meal, rise: rise(after: meal, readings: readings, now: now))
        }
        let usualTotals = byDay.filter { $0.key < day }.compactMap { totalCarbs($0.value) }

        return FoodDay(
            meals: rows,
            loggedCarbs: totalCarbs(rows.map(\.entry)),
            usualCarbs: usualTotals.count >= usualMinDays ? RatioEstimator.median(usualTotals) : nil,
            usualDays: usualTotals.count
        )
    }

    /// nil when none of the meals has carbs logged.
    static func totalCarbs(_ meals: [MealEntry]) -> Double? {
        let logged = meals.compactMap(\.carbsGrams)
        return logged.isEmpty ? nil : logged.reduce(0, +)
    }

    private static func rise(after meal: MealEntry, readings: [SensorGlucose], now: Date) -> Rise {
        let summary = ResponseKernel.summarize(.meal(at: meal.timestamp), readings: readings, now: now)
        if summary.isInProgress { return .inProgress }
        guard let delta = summary.delta, !summary.isLowConfidence else { return .noReadings }
        return .measured(delta)
    }
}

// MARK: - DigestFood

/// What `.loadDigestFood` puts in state for one Digest date. Transient.
struct DigestFood: Equatable {
    /// Start of the day this was loaded for. The view ignores any other day's.
    let date: Date
    /// nil when the read failed, so an error never reads as "no meals".
    let content: Content?

    struct Content: Equatable {
        let day: FoodDay
        let week: FoodWeek
    }
}

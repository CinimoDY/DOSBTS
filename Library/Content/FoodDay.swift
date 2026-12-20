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
        /// No baseline, or a gap that could hide the peak.
        case noReadings
    }

    struct Meal: Equatable, Identifiable {
        let entry: MealEntry
        let rise: Rise
        /// Another meal within 2 hours either way: both rows show the same rise.
        let sharesRise: Bool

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
    /// Longest stretch without a reading. Fits 15-minute sensors with some
    /// jitter, but not one missed 15-minute reading: a peak fits in that hole.
    static let maxGapSeconds: TimeInterval = 20 * 60
    /// Days before the shown one that the usual is taken from.
    static let usualLookbackDays = 28
    /// Fewer fully logged days than this and there is no usual yet.
    static let usualMinDays = 5

    let meals: [Meal]
    /// Sum of the carbs that were logged; nil when no meal has any.
    let loggedCarbs: Double?
    /// Median daily carbs over the lookback; nil below `usualMinDays`.
    let usualCarbs: Double?
    /// Days in the lookback where every meal has carbs. A partly logged day is
    /// only a minimum and would pull the usual down.
    let usualDays: Int

    /// How long a closed window waits for its last reading: the longest gap that still counts as covered.
    static let lastReadingGrace = maxGapSeconds

    /// When the next open 2-hour window closes and its rise can be read.
    var nextWindowEnd: Date? {
        meals.filter { $0.rise == .inProgress }
            .map { $0.entry.timestamp.addingTimeInterval(ResponseKernel.mealLagSeconds) }
            .min()
    }

    /// `meals` covers the lookback, `date` and the 2 hours after it; `readings` covers `date` plus
    /// the meal window either side. Both time-sorted.
    static func build(date: Date, meals: [MealEntry], readings: [SensorGlucose], now: Date, calendar: Calendar = .current) -> FoodDay {
        let day = calendar.startOfDay(for: date)
        let byDay = Dictionary(grouping: meals) { calendar.startOfDay(for: $0.timestamp) }

        let rows = (byDay[day] ?? []).map { meal in
            Meal(
                entry: meal,
                rise: rise(after: meal, readings: readings, now: now),
                // `detectMealConfounders`' stacked-meal window, both ways: the
                // later meal's rise is no more its own than the earlier one's.
                sharesRise: meals.contains {
                    $0.id != meal.id && abs($0.timestamp.timeIntervalSince(meal.timestamp)) <= ResponseKernel.mealLagSeconds
                }
            )
        }
        let usualTotals = byDay.filter { $0.key < day && !hasUnloggedCarbs($0.value) }.compactMap { totalCarbs($0.value) }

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

    static func hasUnloggedCarbs(_ meals: [MealEntry]) -> Bool {
        meals.contains { $0.carbsGrams == nil }
    }

    /// `72g`, `72g+?` when some carbs are missing, nil when all are.
    static func carbsLabel(_ meals: [MealEntry]) -> String? {
        totalCarbs(meals).map { "\(Int($0.rounded()))g\(hasUnloggedCarbs(meals) ? "+?" : "")" }
    }

    private static func rise(after meal: MealEntry, readings: [SensorGlucose], now: Date) -> Rise {
        let summary = ResponseKernel.summarize(.meal(at: meal.timestamp), readings: readings, now: now)
        if summary.isInProgress { return .inProgress }
        // The last reading can arrive after the window closed. Wait for it, but not for long.
        if now < summary.end.addingTimeInterval(lastReadingGrace), readings.last.map({ $0.timestamp < summary.end }) ?? true { return .inProgress }
        guard let delta = summary.delta, isCovered(meal.timestamp, until: summary.end, by: readings) else { return .noReadings }
        return .measured(delta)
    }

    /// A reading before the meal, and no long gap from there to `end`. The
    /// kernel only counts readings, so four in a row before a dropout pass it.
    static func isCovered(_ start: Date, until end: Date, by readings: [SensorGlucose]) -> Bool {
        let times = readings.map(\.timestamp).filter {
            $0 >= start.addingTimeInterval(-ResponseKernel.mealLeadSeconds) && $0 <= end
        }
        guard let first = times.first, first < start else { return false }
        return zip(times, times.dropFirst() + [end]).allSatisfy { $1.timeIntervalSince($0) <= maxGapSeconds }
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
        let insulinUnits: Double
        /// nil without readings on that day.
        var glucose: DayGlucose?
    }
}

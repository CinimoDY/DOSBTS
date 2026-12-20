//
//  FoodsAroundNow.swift
//  DOSBTS
//

import Foundation

/// Foods often logged around this time of day, worked out on the phone. Transient.
struct FoodsAroundNow: Equatable {
    static let lookbackDays = 60
    static let windowMinutes = 90
    static let minimumDays = 3
    static let limit = 3

    /// The full hour the list stands for.
    let hour: Date
    /// The last entry of each food, most frequent first.
    let foods: [MealEntry]

    /// Today doesn't count, so the rows stay put while something is being logged.
    /// Hypo treatments are left out: they are no habit.
    static func build(
        meals: [MealEntry],
        hypoFoodNames: [String],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> FoodsAroundNow {
        let today = calendar.startOfDay(for: now)
        let excluded = Set(hypoFoodNames.map { UsualFood.id(for: $0) } + ["", "meal"])
        let minuteNow = minuteOfDay(now, calendar)

        let nearby = meals.filter { meal in
            guard meal.timestamp < today else { return false }
            let distance = abs(minuteOfDay(meal.timestamp, calendar) - minuteNow)
            // Across midnight the short way round counts.
            return min(distance, 24 * 60 - distance) <= windowMinutes
        }

        let foods = Dictionary(grouping: nearby) { UsualFood.id(for: $0.mealDescription) }
            .filter { !excluded.contains($0.key) }
            .compactMap { _, entries -> (days: Int, latest: MealEntry)? in
                let days = Set(entries.map { calendar.startOfDay(for: $0.timestamp) }).count
                guard days >= minimumDays, let latest = entries.max(by: { $0.timestamp < $1.timestamp }) else { return nil }
                return (days, latest)
            }
            .sorted { ($0.days, $0.latest.timestamp) > ($1.days, $1.latest.timestamp) }
            .prefix(limit)
            .map(\.latest)

        let hourStart = calendar.dateInterval(of: .hour, for: now)?.start ?? now
        let isPastHalf = now.timeIntervalSince(hourStart) >= 30 * 60
        return FoodsAroundNow(hour: hourStart.addingTimeInterval(isPastHalf ? 60 * 60 : 0), foods: foods)
    }

    private static func minuteOfDay(_ date: Date, _ calendar: Calendar) -> Int {
        calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
    }
}

//
//  FoodWeek.swift
//  DOSBTS
//
//  The Digest's week grid: carbs per day and time of day over the 7 days ending
//  on the shown date. Bucketed by calendar day and wall-clock hour, so 23 h and
//  25 h days land in the right cells.
//

import Foundation

struct FoodWeek: Equatable {
    struct Slot: Equatable {
        let startHour: Int
        let endHour: Int

        var label: String { String(format: "%02d–%02d", startHour, endHour) }
    }

    struct Cell: Equatable {
        let slot: Slot
        let meals: [MealEntry]

        /// nil when no meal here has carbs logged.
        var carbs: Double? { FoodDay.totalCarbs(meals) }
        var hasUnloggedCarbs: Bool { FoodDay.hasUnloggedCarbs(meals) }
    }

    struct Day: Equatable, Identifiable {
        let date: Date
        /// One per `FoodWeek.slots`, same order.
        let cells: [Cell]

        var id: Date { date }
    }

    /// The night is one wide slot, and only shown when something was eaten in it.
    static let night = Slot(startHour: 0, endHour: 6)
    static let daytime = stride(from: 6, to: 24, by: 3).map { Slot(startHour: $0, endHour: $0 + 3) }
    /// Carbs that fill a cell, unless a cell in this week holds more.
    static let fullCellCarbs: Double = 80
    /// Smallest mark, so a logged 0 g still shows.
    static let minSideFraction = 1.0 / 9

    let slots: [Slot]
    /// Oldest first; the last one is the shown date.
    let days: [Day]
    let fullCarbs: Double

    var isEmpty: Bool {
        days.allSatisfy { $0.cells.allSatisfy(\.meals.isEmpty) }
    }

    /// `meals` may reach further back than the week.
    static func build(endingOn date: Date, meals: [MealEntry], calendar: Calendar = .current) -> FoodWeek {
        let lastDay = calendar.startOfDay(for: date)
        // `startOfDay` again: where DST skips midnight, adding days can land an hour off.
        let dates = (0 ..< 7).reversed().compactMap {
            calendar.date(byAdding: .day, value: -$0, to: lastDay).map(calendar.startOfDay(for:))
        }
        let byDay = Dictionary(grouping: meals) { calendar.startOfDay(for: $0.timestamp) }
        let hour = { (meal: MealEntry) in calendar.component(.hour, from: meal.timestamp) }

        let ateAtNight = dates.contains { (byDay[$0] ?? []).contains { hour($0) < night.endHour } }
        let slots = (ateAtNight ? [night] : []) + daytime

        let days = dates.map { date in
            Day(date: date, cells: slots.map { slot in
                Cell(slot: slot, meals: (byDay[date] ?? []).filter { slot.startHour ..< slot.endHour ~= hour($0) })
            })
        }
        let largest = days.flatMap(\.cells).compactMap(\.carbs).max() ?? 0
        return FoodWeek(slots: slots, days: days, fullCarbs: max(fullCellCarbs, largest))
    }

    /// Side of the cell's square as a share of the cell, so AREA follows carbs.
    /// 0 when no carbs were logged there.
    func sideFraction(_ cell: Cell) -> Double {
        guard let carbs = cell.carbs else { return 0 }
        return max(Self.minSideFraction, (carbs / fullCarbs).squareRoot())
    }

    /// One sentence per day for VoiceOver, instead of a stop per cell.
    static func summary(of day: Day, locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.setLocalizedDateFormatFromTemplate("EEEEMMMMd")
        let name = formatter.string(from: day.date)

        let eaten = day.cells.filter { !$0.meals.isEmpty }
        guard !eaten.isEmpty else { return "\(name): no meals logged" }

        let slots = eaten.map { cell in
            "\(cell.slot.startHour) to \(cell.slot.endHour): \(spokenCarbs(cell.meals, unit: "grams"))"
        }
        let total = spokenCarbs(eaten.flatMap(\.meals), unit: "grams of carbs")
        return "\(name): \(total). \(slots.joined(separator: ", "))"
    }

    private static func spokenCarbs(_ meals: [MealEntry], unit: String) -> String {
        guard let carbs = FoodDay.totalCarbs(meals) else { return "carbs not logged" }
        return "\(Int(carbs.rounded())) \(unit)\(FoodDay.hasUnloggedCarbs(meals) ? " and some not logged" : "")"
    }
}

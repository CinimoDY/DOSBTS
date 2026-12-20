//
//  DayLog.swift
//  DOSBTS
//

import Foundation

// MARK: - DayLogEntry

enum DayLogEntry: Identifiable, Equatable {
    case meal(MealEntry)
    case insulin(InsulinDelivery)
    case note(JournalNote)
    case bloodGlucose(BloodGlucose)
    case exercise(ExerciseEntry)

    var id: UUID {
        switch self {
        case .meal(let meal): return meal.id
        case .insulin(let delivery): return delivery.id
        case .note(let note): return note.id
        case .bloodGlucose(let glucose): return glucose.id
        case .exercise(let exercise): return exercise.id
        }
    }

    var time: Date {
        switch self {
        case .meal(let meal): return meal.timestamp
        case .insulin(let delivery): return delivery.starts
        case .note(let note): return note.timestamp
        case .bloodGlucose(let glucose): return glucose.timestamp
        case .exercise(let exercise): return exercise.startTime
        }
    }
}

// MARK: - DayLogFilter

enum DayLogFilter: CaseIterable {
    case all, meals, insulin, notes

    var label: String {
        switch self {
        case .all: return "ALL"
        case .meals: return "MEALS"
        case .insulin: return "INSULIN"
        case .notes: return "NOTES"
        }
    }

    var emptyText: String {
        switch self {
        case .all: return "Nothing logged"
        case .meals: return "No meals logged"
        case .insulin: return "No insulin logged"
        case .notes: return "No notes"
        }
    }

    func includes(_ entry: DayLogEntry) -> Bool {
        switch (self, entry) {
        case (.all, _), (.meals, .meal), (.insulin, .insulin), (.notes, .note): return true
        default: return false
        }
    }
}

// MARK: - DayLog

/// Everything logged, as it happened: one block per day, newest first.
struct DayLog: Equatable, Identifiable {
    /// Start of the day.
    let date: Date
    let entries: [DayLogEntry]
    /// `148g · 15U`, whatever the filter. nil when the day is only partly loaded or
    /// nothing counts towards it.
    let totals: String?
    /// Set when entries before this moment are not loaded.
    let since: Date?

    var id: Date { date }

    /// Where the shown time starts: 24 hours ago, or the start of `selectedDate`.
    static func loadedFrom(selectedDate: Date?, now: Date = Date(), calendar: Calendar = .current) -> Date {
        selectedDate.map { calendar.startOfDay(for: $0) }
            ?? now.addingTimeInterval(-Double(DirectConfig.lastChartHours) * 60 * 60)
    }

    /// `entries` are the last 24 hours, or all of `selectedDate`. A basal dose is loaded for
    /// as long as it lasts, so one from before that is left out. The day itself always
    /// comes back, also when it is empty.
    static func build(
        _ entries: [DayLogEntry],
        filter: DayLogFilter = .all,
        selectedDate: Date?,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [DayLog] {
        let shownDay = calendar.startOfDay(for: selectedDate ?? now)
        let loadedFrom = loadedFrom(selectedDate: selectedDate, now: now, calendar: calendar)

        var byDay = Dictionary(grouping: entries.filter { $0.time >= loadedFrom }) { calendar.startOfDay(for: $0.time) }
        byDay[shownDay, default: []] += []

        return byDay.compactMap { day, all in
            let shown = all.filter(filter.includes)
            guard !shown.isEmpty || day == shownDay else { return nil }
            let isPartial = day < loadedFrom
            return DayLog(
                date: day,
                // The id settles entries of the same minute, so rows never swap places.
                entries: shown.sorted { ($0.time, $0.id.uuidString) > ($1.time, $1.id.uuidString) },
                totals: isPartial ? nil : totals(all),
                since: isPartial ? loadedFrom : nil
            )
        }
        .sorted { $0.date > $1.date }
    }

    private static func totals(_ entries: [DayLogEntry]) -> String? {
        var meals: [MealEntry] = []
        var units: [Double] = []
        for entry in entries {
            switch entry {
            case .meal(let meal): meals.append(meal)
            case .insulin(let delivery): units.append(delivery.units)
            default: break
            }
        }
        let parts = [
            meals.isEmpty ? nil : FoodDay.carbsLabel(meals) ?? "?g",
            units.isEmpty ? nil : "\(units.reduce(0, +).asInsulin())U"
        ].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

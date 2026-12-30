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

/// Everything logged on one day, newest first.
struct DayLog: Equatable {
    let entries: [DayLogEntry]
    /// `148g · 15U`, whatever the filter. nil when nothing counts towards it.
    let totals: String?

    /// Where the shown time starts: 24 hours ago, or the start of `selectedDate`.
    static func loadedFrom(selectedDate: Date?, now: Date = Date(), calendar: Calendar = .current) -> Date {
        selectedDate.map { calendar.startOfDay(for: $0) }
            ?? now.addingTimeInterval(-Double(DirectConfig.lastChartHours) * 60 * 60)
    }

    /// Loaded are the last 24 hours, or all of `selectedDate`, and basal doses that still
    /// last. What started on another day belongs to that day's page.
    static func build(
        _ loaded: [DayLogEntry],
        filter: DayLogFilter = .all,
        selectedDate: Date?,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> DayLog {
        let all = loaded.filter { calendar.isDate($0.time, inSameDayAs: selectedDate ?? now) }
        return DayLog(
            // The id settles entries of the same minute, so rows never swap places.
            entries: all.filter(filter.includes).sorted { ($0.time, $0.id.uuidString) > ($1.time, $1.id.uuidString) },
            totals: totals(all)
        )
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

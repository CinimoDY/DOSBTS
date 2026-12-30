//
//  DailyDigest.swift
//  DOSBTS
//

import Foundation

// MARK: - DailyDigest

struct DailyDigest: Codable, Identifiable {
    // MARK: Lifecycle

    init(date: Date, tir: Double, tbr: Double, tar: Double, avg: Double, stdev: Double, readings: Int, lowCount: Int, highCount: Int, totalCarbsGrams: Double, totalInsulinUnits: Double, totalExerciseMinutes: Double, mealCount: Int, insulinCount: Int, aiInsight: String? = nil, generatedAt: Date? = nil) {
        self.id = UUID()
        self.date = date
        self.tir = tir
        self.tbr = tbr
        self.tar = tar
        self.avg = avg
        self.stdev = stdev
        self.readings = readings
        self.lowCount = lowCount
        self.highCount = highCount
        self.totalCarbsGrams = totalCarbsGrams
        self.totalInsulinUnits = totalInsulinUnits
        self.totalExerciseMinutes = totalExerciseMinutes
        self.mealCount = mealCount
        self.insulinCount = insulinCount
        self.aiInsight = aiInsight
        self.generatedAt = generatedAt
    }

    // MARK: Internal

    let id: UUID
    let date: Date
    let tir: Double
    let tbr: Double
    let tar: Double
    let avg: Double
    let stdev: Double
    let readings: Int
    let lowCount: Int
    let highCount: Int
    let totalCarbsGrams: Double
    let totalInsulinUnits: Double
    let totalExerciseMinutes: Double
    let mealCount: Int
    let insulinCount: Int
    var aiInsight: String?
    var generatedAt: Date?
}

extension DailyDigest {
    func isFor(_ day: Date) -> Bool {
        Calendar.current.isDate(date, inSameDayAs: day)
    }

    /// Insights cost money, and paging through old days must not add up: only today's is
    /// asked for without a tap.
    func getsInsightByItself(now: Date = Date()) -> Bool {
        aiInsight == nil && isFor(now)
    }

    /// How long today's insight stands before the day has moved on too far.
    static let insightLifetime: TimeInterval = 4 * 3600

    /// `fresh` was just counted from the readings, `stored` is what the database holds for
    /// the day. A past day keeps its stored row, which was judged by the alarm limits of its
    /// time, unless readings or entries came in after it was counted. Today is always counted again and
    /// keeps its paid insight for a few hours.
    static func current(fresh: DailyDigest, stored: DailyDigest?, now: Date = Date()) -> DailyDigest {
        guard let stored else { return fresh }

        if !fresh.isFor(now) {
            let isOutdated = fresh.readings > stored.readings
                || (fresh.readings == stored.readings && !fresh.hasSameEntries(as: stored))
            return isOutdated ? fresh : stored
        }

        var current = fresh
        if let generatedAt = stored.generatedAt, now.timeIntervalSince(generatedAt) < insightLifetime {
            current.aiInsight = stored.aiInsight
            current.generatedAt = generatedAt
        }
        return current
    }

    private func hasSameEntries(as other: DailyDigest) -> Bool {
        mealCount == other.mealCount
            && insulinCount == other.insulinCount
            && abs(totalCarbsGrams - other.totalCarbsGrams) < 0.01
            && abs(totalInsulinUnits - other.totalInsulinUnits) < 0.01
            && abs(totalExerciseMinutes - other.totalExerciseMinutes) < 0.01
    }
}

// MARK: Equatable

extension DailyDigest: Equatable {
    static func == (lhs: DailyDigest, rhs: DailyDigest) -> Bool {
        lhs.id == rhs.id
    }
}

// MARK: - DailyDigestEvents

struct DailyDigestEvents {
    let meals: [MealEntry]
    let insulin: [InsulinDelivery]
    let exercise: [ExerciseEntry]
    /// `var` with a default rather than `let` so it lands in the memberwise
    /// initializer as an optional argument — the empty-events construction
    /// sites keep compiling unchanged.
    var notes: [JournalNote] = []
}

//
//  CarbAbsorption.swift
//  DOSBTS
//
//  How much of the logged food is still being absorbed (DMNC-1888). An assumed curve,
//  not a measurement: every screen that shows it must call it an estimate.
//

import Foundation

/// Carbs eaten at one moment.
struct CarbPortion: Equatable {
    let time: Date
    let grams: Double
    var duration: TimeInterval = AbsorptionSpeed.normal.duration
}

/// How fast a food is absorbed, judged by what is known about it. The three classes are those
/// of the Loop app (30 min, 3 h, 5 h); the limits between them are our own rough choice. A
/// value that is missing never moves a food out of `normal`.
enum AbsorptionSpeed {
    case fast, normal, slow

    var duration: TimeInterval {
        switch self {
        // Longer than Loop's, which is meant for glucose taken for a low.
        case .fast: return 3600
        case .normal: return 3 * 3600
        case .slow: return 5 * 3600
        }
    }

    /// Fat and protein with this much energy make a food slow, like a pizza.
    static let slowKcal: Double = 300
    /// Fast food is nearly all sugar, with at most this much of anything else.
    static let fastSugarShare: Double = 0.8
    static let fastOtherGrams: Double = 3

    init(carbs: Double?, nutrients: FoodNutrients?) {
        // One of them alone can be enough.
        let kcal = (nutrients?.fatG ?? 0) * 9 + (nutrients?.proteinG ?? 0) * 4
        if kcal >= Self.slowKcal {
            self = .slow
        } else if let carbs, carbs > 0, let sugar = nutrients?.sugarG, let fat = nutrients?.fatG, let protein = nutrients?.proteinG,
                  sugar >= carbs * Self.fastSugarShare,
                  max(fat, protein, nutrients?.fiberG ?? 0) <= Self.fastOtherGrams {
            self = .fast
        } else {
            self = .normal
        }
    }

    /// Why a meal is not drawn with the usual 3 hours.
    var explanation: String? {
        switch self {
        case .fast: return "Mostly sugar, absorbed in about 1h"
        case .normal: return nil
        case .slow: return "Much fat and protein, absorbed in about 5h"
        }
    }
}

extension MealEntry {
    var absorptionSpeed: AbsorptionSpeed { AbsorptionSpeed(carbs: carbsGrams, nutrients: nutrients) }
}

enum CarbAbsorption {
    /// Food eaten longer ago than this is gone, whatever it was.
    static let longestDuration = AbsorptionSpeed.slow.duration

    /// 1 when eaten, 0 after `duration`: slow at first, fastest halfway, slow at the end.
    static func remainingFraction(after elapsed: TimeInterval, duration: TimeInterval) -> Double {
        guard elapsed > 0 else { return 1 }
        guard elapsed < duration else { return 0 }
        let t = elapsed / duration
        return t < 0.5 ? 1 - 2 * t * t : 2 * (1 - t) * (1 - t)
    }

    /// Food not eaten yet doesn't count.
    static func remaining(of portions: [CarbPortion], at date: Date) -> Double {
        portions.reduce(0) { sum, portion in
            let elapsed = date.timeIntervalSince(portion.time)
            return elapsed < 0 ? sum : sum + portion.grams * remainingFraction(after: elapsed, duration: portion.duration)
        }
    }
}

extension [MealEntry] {
    /// Meals without carbs have no shape: unknown is not zero.
    var carbPortions: [CarbPortion] {
        compactMap { meal in
            guard let grams = meal.carbsGrams, grams > 0 else { return nil }
            return CarbPortion(time: meal.timestamp, grams: grams, duration: meal.absorptionSpeed.duration)
        }
    }

    /// `~35g`, `~35g+?` with a recent meal of unknown carbs, or nil when nothing is left.
    func foodLeftLabel(at date: Date) -> String? {
        let recent = filter { (0..<$0.absorptionSpeed.duration).contains(date.timeIntervalSince($0.timestamp)) }
        let hasUnknown = recent.contains { $0.carbsGrams == nil }
        let grams = Int(CarbAbsorption.remaining(of: recent.carbPortions, at: date).rounded())
        if grams == 0 { return hasUnknown ? "?g" : nil }
        return "~\(grams)g" + (hasUnknown ? "+?" : "")
    }
}

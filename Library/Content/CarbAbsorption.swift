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
}

enum CarbAbsorption {
    /// The same for every meal for now. By type of food comes later (DMNC-1888, phase 4).
    static let duration: TimeInterval = 3 * 60 * 60

    /// 1 when eaten, 0 after `duration`: slow at first, fastest halfway, slow at the end.
    static func remainingFraction(after elapsed: TimeInterval, duration: TimeInterval = duration) -> Double {
        guard elapsed > 0 else { return 1 }
        guard elapsed < duration else { return 0 }
        let t = elapsed / duration
        return t < 0.5 ? 1 - 2 * t * t : 2 * (1 - t) * (1 - t)
    }

    /// Food not eaten yet doesn't count.
    static func remaining(of portions: [CarbPortion], at date: Date) -> Double {
        portions.reduce(0) { sum, portion in
            let elapsed = date.timeIntervalSince(portion.time)
            return elapsed < 0 ? sum : sum + portion.grams * remainingFraction(after: elapsed)
        }
    }
}

extension [MealEntry] {
    /// Meals without carbs have no shape: unknown is not zero.
    var carbPortions: [CarbPortion] {
        compactMap { meal in
            guard let grams = meal.carbsGrams, grams > 0 else { return nil }
            return CarbPortion(time: meal.timestamp, grams: grams)
        }
    }

    /// `~35g`, `~35g+?` with a recent meal of unknown carbs, or nil when nothing is left.
    func foodLeftLabel(at date: Date) -> String? {
        let recent = filter { (0..<CarbAbsorption.duration).contains(date.timeIntervalSince($0.timestamp)) }
        let hasUnknown = recent.contains { $0.carbsGrams == nil }
        let grams = Int(CarbAbsorption.remaining(of: recent.carbPortions, at: date).rounded())
        if grams == 0 { return hasUnknown ? "?g" : nil }
        return "~\(grams)g" + (hasUnknown ? "+?" : "")
    }
}

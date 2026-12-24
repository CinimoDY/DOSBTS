//
//  MissedBolusDetector.swift
//  DOSBTS
//

import Foundation

// MARK: - MissedBolusDetector

/// Pure logic for deciding whether to schedule a missed-bolus nudge.
/// Extracted so the decision can be unit-tested independently of UNUserNotificationCenter.
enum MissedBolusDetector {
    static let carbsThresholdGrams: Double = 15
    /// ±15 min pairing window — identical to Ratio Lab's definition.
    static let pairingWindowSeconds: Double = 15 * 60
    /// Minimum summed bolus (mealBolus + snackBolus) that counts as "bolused" — identical to Ratio Lab.
    static let minPairedBolusUnits: Double = 0.5

    /// Meals whose nudge decision `action` can change. An edit counts because the
    /// count stepper logs one serving, then rewrites it as N× (DMNC-1566); only
    /// around mealtime, so correcting an old entry never nudges.
    static func mealsToCheck(for action: DirectAction, now: Date) -> [MealEntry] {
        switch action {
        case .addMealEntry(mealEntryValues: let meals):
            return meals
        case .updateMealEntry(mealEntry: let meal) where abs(now.timeIntervalSince(meal.timestamp)) <= pairingWindowSeconds:
            return [meal]
        // An import can bring meals from two days ago, whose doses are not loaded.
        case .mealsSyncedFromHealth(added: let added, updated: let updated, removed: _):
            return (added + updated).filter { abs(now.timeIntervalSince($0.timestamp)) <= pairingWindowSeconds }
        default:
            return []
        }
    }

    /// Returns true when a missed-bolus nudge should be scheduled for `meal`.
    ///
    /// - Parameters:
    ///   - meal: The newly-logged meal entry.
    ///   - deliveries: All insulin deliveries currently in state (post-reducer).
    ///   - now: Wall-clock time at evaluation (injectable for testing).
    ///   - treatmentCycleActive: Suppress during hypo treatment cycles.
    ///   - isHypoTreatmentMeal: True when the meal description matches a FavoriteFood marked isHypoTreatment.
    ///   - showMissedBolusNudge: Toggle. Returns false immediately when off.
    ///   - nudgedMealIds: In-memory dedup set — at most one nudge per meal.
    static func shouldNudge(
        meal: MealEntry,
        deliveries: [InsulinDelivery],
        now: Date,
        treatmentCycleActive: Bool,
        isHypoTreatmentMeal: Bool,
        showMissedBolusNudge: Bool,
        nudgedMealIds: Set<UUID>
    ) -> Bool {
        guard showMissedBolusNudge else { return false }
        guard !treatmentCycleActive else { return false }
        guard !isHypoTreatmentMeal else { return false }
        guard !nudgedMealIds.contains(meal.id) else { return false }
        return needsBolus(meal: meal, deliveries: deliveries, now: now)
    }

    /// A meal or snack bolus within the pairing window of the meal.
    static func covers(_ delivery: InsulinDelivery, mealAt mealTime: Date) -> Bool {
        (delivery.type == .mealBolus || delivery.type == .snackBolus)
            && abs(delivery.starts.timeIntervalSince(mealTime)) <= pairingWindowSeconds
    }

    /// True when the meal has enough carbs and no bolus logged near it. An edit
    /// that makes this false also cancels a nudge that is already pending.
    static func needsBolus(meal: MealEntry, deliveries: [InsulinDelivery], now: Date) -> Bool {
        guard (meal.carbsGrams ?? 0) >= carbsThresholdGrams else { return false }

        let pairedUnits = deliveries
            .filter {
                covers($0, mealAt: meal.timestamp)
                    // Future-dated deliveries don't cover a meal yet — mirrors the
                    // IOB convention of excluding not-yet-delivered doses.
                    && $0.starts <= now
            }
            .reduce(0.0) { $0 + $1.units }

        return pairedUnits < minPairedBolusUnits
    }
}

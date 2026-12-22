//
//  ChartMoment.swift
//  DOSBTS
//

import Foundation

/// What was logged before a moment on the chart. It says what came before, never that
/// it caused anything.
struct ChartMoment {
    let time: Date
    let lastMeal: MealEntry?
    /// Meal, snack or correction. Basal has its amount in the chart.
    var lastBolus: InsulinDelivery?
    /// Carbs not absorbed yet, an estimate. nil when nothing is left.
    var foodLeft: String?
    /// nil when no doses are loaded: unknown is not zero.
    let iob: IOBResult?

    static func at(
        _ time: Date,
        meals: [MealEntry],
        deliveries: [InsulinDelivery],
        bolusModel: ExponentialInsulinModel,
        basalModel: ExponentialInsulinModel
    ) -> ChartMoment {
        ChartMoment(
            time: time,
            lastMeal: meals.filter { $0.timestamp <= time }.max { $0.timestamp < $1.timestamp },
            lastBolus: deliveries.filter { $0.type != .basal && $0.starts <= time }.max { $0.starts < $1.starts },
            foodLeft: meals.foodLeftLabel(at: time),
            iob: deliveries.isEmpty
                ? nil
                : computeIOB(deliveries: deliveries, bolusModel: bolusModel, basalModel: basalModel, at: time)
        )
    }

    var mealLine: String? {
        lastMeal.map { "\(timeLabel($0.timestamp)) \($0.mealDescription)" }
    }

    var foodLeftLine: String? {
        foodLeft.map { "Food left then \($0) (estimate)" }
    }

    var bolusLine: String? {
        lastBolus.map { "\(timeLabel($0.starts)) \($0.type.localizedDescription)" }
    }

    var unitsLabel: String? {
        lastBolus.map { "\($0.units.asInsulin())U" }
    }

    /// With the date when it was another day: "08:00" alone would look like a later entry.
    private func timeLabel(_ date: Date) -> String {
        Calendar.current.isDate(date, inSameDayAs: time) ? date.toLocalTime() : date.toLocalDateTime()
    }

    /// `48g`, or `?g` when the carbs were not logged.
    var carbsLabel: String? {
        lastMeal.map { $0.carbsGrams.map { "\(Int($0.rounded()))g" } ?? "?g" }
    }

    /// Split like the number in the header, when that is split.
    func iobLine(isSplit: Bool) -> String? {
        iob.map { iob in
            isSplit
                ? String(format: "On board then %.1fU bolus, %.1fU basal", iob.mealSnackIOB, iob.correctionBasalIOB)
                : String(format: "Insulin on board then %.1fU", iob.total)
        }
    }
}

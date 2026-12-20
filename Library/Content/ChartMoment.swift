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
            iob: deliveries.isEmpty
                ? nil
                : computeIOB(deliveries: deliveries, bolusModel: bolusModel, basalModel: basalModel, at: time)
        )
    }

    /// With the date when it was another day: "08:00" alone would look like a later meal.
    var mealLine: String? {
        lastMeal.map { meal in
            let isSameDay = Calendar.current.isDate(meal.timestamp, inSameDayAs: time)
            return "\(isSameDay ? meal.timestamp.toLocalTime() : meal.timestamp.toLocalDateTime()) \(meal.mealDescription)"
        }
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

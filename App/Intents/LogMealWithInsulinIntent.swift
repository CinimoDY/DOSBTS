//
//  LogMealWithInsulinIntent.swift
//  DOSBTSApp
//
//  "Log a meal and insulin": carbs and meal bolus in one go.
//

import AppIntents
import Foundation

struct LogMealWithInsulinIntent: AppIntent {
    static let title: LocalizedStringResource = "Log meal and insulin"
    static let description = IntentDescription("Logs a meal and the meal bolus you took for it.", categoryName: "Logging")
    static let supportedModes: IntentModes = .background

    @Parameter(title: "Food", requestValueDialog: "What did you eat?")
    var food: String

    @Parameter(title: "Carbs (grams)", controlStyle: .field, inclusiveRange: (0, 500), requestValueDialog: "How many grams of carbs?")
    var carbs: Double

    @Parameter(title: "Units", controlStyle: .field, inclusiveRange: (0.05, 50), requestValueDialog: "How many units of insulin?")
    var units: Double

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$carbs)g of \(\.$food) and \(\.$units) units")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let name = food.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = name.isEmpty ? PastRises.unnamed : name
        let summary = "\(SpokenStatus.grams(carbs)) of carbs for \(label) and \(SpokenStatus.units(units)) of insulin"

        // Two numbers in a row are easily misheard.
        try await requestConfirmation(actionName: .log, dialog: "Log \(summary)?")

        let now = Date()
        // The meal first: if the second one fails, a repeated meal does less harm than a repeated dose.
        try await SiriLogging.log(MealEntry(timestamp: now, mealDescription: label, carbsGrams: carbs))
        do {
            try await SiriLogging.log(InsulinDelivery(starts: now, ends: now, units: units, type: .mealBolus))
        } catch {
            throw SiriError.insulinNotLogged
        }

        return .result(dialog: "Logged \(summary).")
    }
}

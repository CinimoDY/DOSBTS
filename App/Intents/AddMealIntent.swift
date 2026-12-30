//
//  AddMealIntent.swift
//  DOSBTSApp
//
//  "Hey Siri, log 30 grams of toast" / "log a snack" — quick carb-anchored
//  meal entries from voice without opening the app.
//

import AppIntents
import Foundation

struct AddMealIntent: AppIntent {
    static let title: LocalizedStringResource = "Log meal"

    static let description = IntentDescription(
        "Log a meal into DOSBTS with carbs in grams and an optional description.",
        categoryName: "Logging"
    )

    @Parameter(title: "Carbs (grams)", controlStyle: .field, inclusiveRange: (0, 500))
    var carbs: Double

    @Parameter(
        title: "Description",
        description: "Short label such as 'toast' or 'apple'. Defaults to 'meal'.",
        default: "meal"
    )
    var mealDescription: String

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$carbs)g of \(\.$mealDescription)")
    }

    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let trimmed = mealDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = trimmed.isEmpty ? PastRises.unnamed : trimmed
        let entry = MealEntry(timestamp: Date(), mealDescription: label, carbsGrams: carbs)

        try await SiriLogging.log(entry)
        return .result(dialog: "Logged \(SpokenStatus.grams(carbs)): \(label).")
    }
}

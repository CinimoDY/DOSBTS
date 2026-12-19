//
//  FoodEntryIntents.swift
//  DOSBTSApp
//
//  These open Log Meal at the camera, the scanner or an estimate. Nothing is logged
//  until you confirm it there.
//

import AppIntents
import Foundation

struct PhotographMealIntent: AppIntent {
    static let title: LocalizedStringResource = "Take a photo of a meal"
    static let description = IntentDescription("Opens the camera, then estimates the carbs in the photo.", categoryName: "Food")
    static let supportedModes: IntentModes = .foreground

    @MainActor
    func perform() async throws -> some IntentResult {
        try FoodEntryRequest.send(.photo)
        return .result()
    }
}

struct ScanFoodIntent: AppIntent {
    static let title: LocalizedStringResource = "Scan food"
    static let description = IntentDescription("Opens the barcode scanner.", categoryName: "Food")
    static let supportedModes: IntentModes = .foreground

    @MainActor
    func perform() async throws -> some IntentResult {
        try FoodEntryRequest.send(.barcode)
        return .result()
    }
}

struct EstimateMealIntent: AppIntent {
    static let title: LocalizedStringResource = "Estimate a meal"
    static let description = IntentDescription("Estimates the carbs of a meal you describe. Uses paid AI.", categoryName: "Food")
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "Meal", requestValueDialog: "What did you eat?")
    var meal: String

    static var parameterSummary: some ParameterSummary {
        Summary("Estimate \(\.$meal)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        try FoodEntryRequest.send(.estimate(meal))
        return .result()
    }
}

private extension FoodEntryRequest {
    @MainActor
    static func send(_ kind: Kind) throws {
        guard let store = AppStore.current else { throw SiriError.notReady }
        store.dispatch(.setFoodEntryRequest(request: FoodEntryRequest(kind: kind)))
    }
}

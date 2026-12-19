//
//  SiriLogging.swift
//  DOSBTSApp
//
//  Siri intents write to the database themselves, so Siri only confirms what is really
//  stored. The store then exports it, and the widgets reload.
//

import Foundation
import WidgetKit

enum SiriLogging {
    static func log(_ entry: MealEntry) async throws {
        try await DataStore.shared.insertMealEntry([entry]).value

        await MainActor.run {
            WidgetCenter.shared.reloadAllTimelines()
            AppStore.current?.dispatch(.exportMealStoredOutsideStore(mealEntry: entry))
        }
    }

    static func log(_ delivery: InsulinDelivery) async throws {
        try await DataStore.shared.insertInsulinDelivery([delivery]).value

        // The export action doesn't reach the IOB, so add the dose to the shared IOB directly.
        await MainActor.run {
            UserDefaults.shared.shareDoseStoredOutsideStore(delivery)
            WidgetCenter.shared.reloadAllTimelines()
            AppStore.current?.dispatch(.exportInsulinStoredOutsideStore(insulinDelivery: delivery))
        }
        await refreshLiveActivityIOB()
        await cancelMissedBolusNudges(coveredBy: delivery)
    }
}

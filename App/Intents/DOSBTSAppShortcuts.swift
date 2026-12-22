//
//  DOSBTSAppShortcuts.swift
//  DOSBTSApp
//
//  What Siri, Spotlight and Shortcuts offer without any setup. iOS allows 10 of these
//  per app, and every phrase must contain the app's name (or an INAlternativeAppNames
//  entry from Info.plist).
//

import AppIntents

struct DOSBTSAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        // Phrases can hold an AppEnum or AppEntity, not a number or free text.
        // Siri asks for those in a second step ("How many units?").
        AppShortcut(
            intent: CheckGlucoseIntent(),
            phrases: [
                "What's my glucose in \(.applicationName)",
                "What's my blood sugar in \(.applicationName)",
                "Check my glucose in \(.applicationName)",
                "Check my blood sugar with \(.applicationName)",
                "\(.applicationName) glucose"
            ],
            shortTitle: "Glucose",
            systemImageName: "drop.fill"
        )

        AppShortcut(
            intent: CheckInsulinOnBoardIntent(),
            phrases: [
                "How much insulin is active in \(.applicationName)",
                "How much insulin do I have on board in \(.applicationName)",
                "What's my insulin in \(.applicationName)",
                "Check my insulin in \(.applicationName)",
                "\(.applicationName) insulin"
            ],
            shortTitle: "Insulin on board",
            systemImageName: "hourglass"
        )

        AppShortcut(
            intent: LogMealWithInsulinIntent(),
            phrases: [
                "Log a meal and insulin in \(.applicationName)",
                "Log food and insulin in \(.applicationName)",
                "Log a meal with insulin in \(.applicationName)"
            ],
            shortTitle: "Log meal + insulin",
            systemImageName: "fork.knife"
        )

        AppShortcut(
            intent: LogUsualFoodIntent(),
            phrases: [
                "Log \(\.$food) in \(.applicationName)",
                "I ate \(\.$food) in \(.applicationName)",
                "Log a usual food in \(.applicationName)"
            ],
            shortTitle: "Log a usual food",
            systemImageName: "star.fill"
        )

        AppShortcut(
            intent: PhotographMealIntent(),
            phrases: [
                "Take a photo of my meal in \(.applicationName)",
                "Take a picture of my meal in \(.applicationName)",
                "Log a photo in \(.applicationName)"
            ],
            shortTitle: "Photo of a meal",
            systemImageName: "camera.fill"
        )

        AppShortcut(
            intent: ScanFoodIntent(),
            phrases: [
                "Scan food in \(.applicationName)",
                "Scan a barcode in \(.applicationName)"
            ],
            shortTitle: "Scan food",
            systemImageName: "barcode.viewfinder"
        )

        AppShortcut(
            intent: EstimateMealIntent(),
            phrases: [
                "Estimate a meal in \(.applicationName)",
                "Estimate my meal in \(.applicationName)",
                "Estimate carbs in \(.applicationName)"
            ],
            shortTitle: "Estimate a meal",
            systemImageName: "sparkles"
        )

        AppShortcut(
            intent: AddInsulinIntent(),
            phrases: [
                "Log insulin in \(.applicationName)",
                "Log a dose in \(.applicationName)",
                "Log a \(\.$type) in \(.applicationName)",
                "Add insulin to \(.applicationName)"
            ],
            shortTitle: "Log insulin",
            systemImageName: "syringe.fill"
        )

        AppShortcut(
            intent: LogLateInsulinIntent(),
            phrases: [
                "Log a late dose in \(.applicationName)",
                "Log late insulin in \(.applicationName)",
                "Log an earlier dose in \(.applicationName)",
                "I forgot to log insulin in \(.applicationName)"
            ],
            shortTitle: "Log a late dose",
            systemImageName: "clock.arrow.circlepath"
        )

        AppShortcut(
            intent: AddMealIntent(),
            phrases: [
                "Log a meal in \(.applicationName)",
                "Log food in \(.applicationName)",
                "Log carbs in \(.applicationName)",
                "Add a meal to \(.applicationName)"
            ],
            shortTitle: "Log meal",
            systemImageName: "fork.knife"
        )
    }
}

//
//  SheetCoordinatorTests.swift
//  DOSBTSTests
//
//  Pins the single-presentation-root semantics (R8a, AE2a, KTD-1):
//  safety presents preempt and are never queued behind user sheets;
//  ordinary presents pend; duplicates no-op; the stillLow double-flag
//  yields exactly one present.
//

import Foundation
import SwiftUI
import Testing
import UIKit
@testable import DOSBTSApp

@Suite("SheetCoordinator")
struct SheetCoordinatorTests {
    @Test("present sets activeSheet when idle")
    func presentWhenIdle() {
        let c = SheetCoordinator()
        c.present(.meal)
        #expect(c.activeSheet?.id == "meal")
        #expect(c.pendingSheet == nil)
    }

    @Test("ordinary present while a sheet is up pends")
    func ordinaryPends() {
        let c = SheetCoordinator()
        c.present(.meal)
        c.present(.insulin)
        #expect(c.activeSheet?.id == "meal")
        #expect(c.pendingSheet?.id == "insulin")
    }

    @Test("dismissThenPresent stages and promotes on dismiss")
    func dismissThenPresentPromotes() {
        let c = SheetCoordinator()
        c.present(.treatmentModal(alarmFiredAt: Date()))
        c.dismissThenPresent(.filteredFoodEntry(takenAt: nil))
        #expect(c.activeSheet == nil)
        #expect(c.pendingSheet?.id == "filteredFoodEntry")

        c.sheetDidDismiss()
        #expect(c.activeSheet?.id == "filteredFoodEntry")
        #expect(c.pendingSheet == nil)
    }

    @Test("the + menu gives way to what was picked, and to a low prompt")
    func logOtherGivesWay() {
        let c = SheetCoordinator()
        c.present(.logOther)
        c.dismissThenPresent(.bloodGlucose)
        c.sheetDidDismiss()
        #expect(c.activeSheet?.id == "bloodGlucose")

        c.dismiss()
        c.present(.logOther)
        c.presentSafety(.treatmentModal(alarmFiredAt: Date()))
        #expect(c.activeSheet?.id == "treatmentModal")
        #expect(c.pendingSheet == nil)
    }

    @Test("safety present while an ordinary sheet is up preempts immediately (AE2a)")
    func safetyPreempts() {
        let c = SheetCoordinator()
        c.present(.meal)
        c.presentSafety(.treatmentModal(alarmFiredAt: Date()))
        // Never queued behind a user sheet — a queued safety prompt a hypo
        // user never sees is the failure mode.
        #expect(c.activeSheet?.id == "treatmentModal")
        #expect(c.pendingSheet == nil)
    }

    @Test("the open or opening hypo food list counts as choosing a treatment")
    func choosingTreatment() {
        let c = SheetCoordinator()
        c.present(.treatmentModal(alarmFiredAt: Date()))
        #expect(!c.isChoosingTreatment)
        c.dismissThenPresent(.filteredFoodEntry(takenAt: nil))
        #expect(c.isChoosingTreatment)
        c.sheetDidDismiss()
        #expect(c.isChoosingTreatment)
    }

    @Test("a treatment logged elsewhere closes the prompt but not the food list")
    func treatmentLoggedElsewhere() {
        let c = SheetCoordinator()
        c.present(.treatmentModal(alarmFiredAt: Date()))
        c.treatmentLogged()
        #expect(c.activeSheet == nil)
        c.present(.filteredFoodEntry(takenAt: nil))
        c.treatmentLogged()
        #expect(c.activeSheet?.id == "filteredFoodEntry")
    }

    @Test("pending collision: ordinary staged, safety requested → ordinary dropped, never the safety")
    func pendingCollisionDropsOrdinary() {
        let c = SheetCoordinator()
        c.present(.meal)
        c.present(.insulin) // staged
        c.presentSafety(.treatmentRecheck(glucoseValue: 62))
        #expect(c.activeSheet?.id == "treatmentRecheck")
        #expect(c.pendingSheet == nil)
    }

    @Test("duplicate present (same id as active) is a no-op")
    func duplicateActiveNoOp() {
        let c = SheetCoordinator()
        c.present(.meal)
        c.present(.meal)
        #expect(c.activeSheet?.id == "meal")
        #expect(c.pendingSheet == nil)
    }

    @Test("duplicate present (same id as pending) is a no-op")
    func duplicatePendingNoOp() {
        let c = SheetCoordinator()
        c.present(.meal)
        c.present(.insulin)
        c.present(.insulin)
        #expect(c.pendingSheet?.id == "insulin")
    }

    @Test("duplicate safety present is a no-op (observer double-fire)")
    func duplicateSafetyNoOp() {
        let c = SheetCoordinator()
        c.presentSafety(.treatmentRecheck(glucoseValue: 60))
        c.presentSafety(.treatmentRecheck(glucoseValue: 60))
        #expect(c.activeSheet?.id == "treatmentRecheck")
        #expect(c.pendingSheet == nil)
    }
}

// MARK: - Unsaved input

@Suite("Entry kept through a low prompt")
@MainActor
struct KeptEntryTests {
    private static let time = Date(timeIntervalSince1970: 1_800_000_000)
    private let prompt = ActiveSheet.treatmentModal(alarmFiredAt: time)
    private let dose = InsulinDraft(units: 4, type: .mealBolus, starts: time, ends: time, staged: [])

    @Test("a replaced entry comes back with its input after the prompt and the food list")
    func comesBack() {
        let c = SheetCoordinator()
        c.present(.insulin)
        c.keep(\.insulin, dose)
        c.presentSafety(prompt)
        // The replaced view tears down late; it must not wipe what was kept.
        c.keep(\.insulin, nil)
        c.dismissThenPresent(.filteredFoodEntry(takenAt: nil))
        c.sheetDidDismiss()
        #expect(c.activeSheet?.id == "filteredFoodEntry")
        #expect(c.restoredDraft == nil)

        c.dismiss()
        c.sheetDidDismiss()
        #expect(c.activeSheet?.id == "insulin")
        #expect(c.restoredDraft?.insulin == dose)

        c.dismiss()
        c.sheetDidDismiss()
        #expect(c.activeSheet == nil)
        #expect(c.restoredDraft == nil)
    }

    @Test("a second prompt right after the entry came back keeps it again")
    func survivesSecondPrompt() {
        let c = SheetCoordinator()
        c.present(.insulin)
        c.keep(\.insulin, dose)
        c.presentSafety(prompt)
        c.dismiss()
        c.sheetDidDismiss()
        c.presentSafety(.treatmentRecheck(glucoseValue: 60))
        c.dismiss()
        c.sheetDidDismiss()
        #expect(c.restoredDraft?.insulin == dose)
    }

    @Test("a recheck replacing the prompt doesn't lose the entry")
    func recheckOverPrompt() {
        let c = SheetCoordinator()
        c.present(.insulin)
        c.keep(\.insulin, dose)
        c.presentSafety(prompt)
        c.presentSafety(.treatmentRecheck(glucoseValue: 60))
        c.dismiss()
        c.sheetDidDismiss()
        #expect(c.restoredDraft?.insulin == dose)
    }

    @Test("a logged dose never comes back, even when its closing sheet reports again")
    func loggedDoseStaysGone() {
        let c = SheetCoordinator()
        c.present(.insulin)
        c.keep(\.insulin, dose)
        c.entryLogged(in: "insulin")
        c.keep(\.insulin, dose)
        c.presentSafety(prompt)
        c.dismiss()
        c.sheetDidDismiss()
        #expect(c.activeSheet == nil)
    }

    @Test("a dose confirmed while the prompt takes over doesn't come back; food from the hypo list doesn't drop it")
    func loggedDuringTakeover() {
        for (loggedIn, comesBack) in [("insulin", false), ("filteredFoodEntry", true)] {
            let c = SheetCoordinator()
            c.present(.insulin)
            c.keep(\.insulin, dose)
            c.presentSafety(prompt)
            c.entryLogged(in: loggedIn)
            c.dismiss()
            c.sheetDidDismiss()
            #expect((c.activeSheet?.id == "insulin") == comesBack)
        }
    }

    @Test("something logged from a sheet that stays open clears its input and the notice")
    func loggedInPlace() {
        let c = SheetCoordinator()
        c.present(.meal)
        c.keep(\.foodSearch, "apple")
        c.presentSafety(prompt)
        c.dismiss()
        c.sheetDidDismiss()
        #expect(c.restoredDraft != nil)
        c.entryLogged(in: "meal", sheetStaysOpen: true)
        #expect(c.restoredDraft == nil)
        #expect(c.liveDraft.isEmpty)
        c.keep(\.foodSearch, "rice")
        #expect(c.liveDraft.foodSearch == "rice")
    }

    @Test("opening the same form while the prompt closes brings the kept one, once")
    func presentDuringDismissal() {
        let c = SheetCoordinator()
        c.present(.insulin)
        c.keep(\.insulin, dose)
        c.presentSafety(prompt)
        c.dismiss()
        c.present(.insulin)
        #expect(c.restoredDraft?.insulin == dose)
        c.sheetDidDismiss()
        c.dismiss()
        c.sheetDidDismiss()
        #expect(c.activeSheet == nil)
    }

    @Test("the notice never calls a logged entry unlogged")
    func noticeText() {
        let edit = EditDraft(items: [], carbsEdited: false, description: "", mealTime: Self.time, insulinTime: Self.time, ends: Self.time, insulinType: .mealBolus, units: 3)
        #expect(KeptEntryNotice.text(for: EntryDraft(edit: edit))?.contains("still logged") == true)
        #expect(KeptEntryNotice.text(for: EntryDraft(insulin: dose))?.contains("only if you took") == true)
        #expect(KeptEntryNotice.text(for: EntryDraft(foodSearch: "apple")) == nil)
    }

    @Test("an untouched sheet doesn't come back, and a new one starts empty")
    func nothingTyped() {
        let c = SheetCoordinator()
        c.present(.insulin)
        c.keep(\.insulin, dose)
        c.dismiss()
        c.sheetDidDismiss()
        c.present(.insulin)
        c.presentSafety(prompt)
        c.dismiss()
        c.sheetDidDismiss()
        #expect(c.activeSheet == nil)
    }

    // MARK: Through the real views

    /// Shows `sheet` as it reopens after a prompt and returns what its views then report.
    private func reopened(_ sheet: ActiveSheet, _ draft: EntryDraft, state: AppState) async throws -> EntryDraft {
        let c = SheetCoordinator()
        c.present(sheet)
        c.keep(\.self, draft)
        c.presentSafety(prompt)
        c.dismiss()
        c.sheetDidDismiss()
        c.keep(\.self, EntryDraft()) // from here on, only the views can fill it

        let store = DirectStore(initialState: state, reducer: directReducer, middlewares: [])
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: RootSheetContent(sheet: sheet)
            .environmentObject(store)
            .environmentObject(c)
            .environmentObject(AddedEntryHighlighter())
            .environmentObject(LoggedEntryToastController()))
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        for _ in 0 ..< 200 where c.liveDraft != draft {
            try await Task.sleep(for: .milliseconds(50))
        }
        try await Task.sleep(for: .milliseconds(300)) // and it must stay that way
        return c.liveDraft
    }

    @Test("a plate the user emptied stays empty")
    func emptiedPlate() async throws {
        let draft = EntryDraft(plate: PlateDraft(
            result: NutritionEstimate(description: "Rice", items: [NutritionItem(name: "Rice", carbsG: 50)], totalCarbsG: 50, confidence: .medium),
            relogMeal: nil, items: [], description: "Rice", timestamp: Self.time, portionMultiplier: 1, customPortionText: "",
            followUpHistory: [], followUpText: "", followUpRoundsUsed: 0
        ))
        var state = AppState(defaults: makeTestDefaults())
        state.aiConsentFoodPhoto = true
        #expect(try await reopened(.meal, draft, state: state) == draft)
    }

    @Test("an untouched blood glucose form has nothing to keep")
    func untouchedGlucose() async throws {
        let c = SheetCoordinator()
        c.present(.bloodGlucose)
        let store = DirectStore(initialState: AppState(defaults: makeTestDefaults()), reducer: directReducer, middlewares: [])
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: RootSheetContent(sheet: .bloodGlucose)
            .environmentObject(store).environmentObject(c)
            .environmentObject(AddedEntryHighlighter()).environmentObject(LoggedEntryToastController()))
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await Task.sleep(for: .milliseconds(800))
        #expect(c.liveDraft.isEmpty)
    }

    @Test("insulin, blood glucose and note forms reopen filled in")
    func formsRefill() async throws {
        var staged = dose
        staged.type = .basal
        staged.ends = Self.time.addingTimeInterval(3600) // not reset to 24 h
        staged.staged = [InsulinDelivery(id: UUID(), starts: Self.time, ends: Self.time, units: 2, type: .correctionBolus)]
        let insulin = EntryDraft(insulin: staged)
        #expect(try await reopened(.insulin, insulin, state: AppState(defaults: makeTestDefaults())) == insulin)

        let glucose = EntryDraft(bloodGlucose: BloodGlucoseDraft(time: Self.time, displayValue: 63))
        #expect(try await reopened(.bloodGlucose, glucose, state: AppState(defaults: makeTestDefaults())) == glucose)

        let note = EntryDraft(note: NoteDraft(timestamp: Self.time, text: "bad sleep", tag: .stressed))
        #expect(try await reopened(.journalNote, note, state: AppState(defaults: makeTestDefaults())) == note)
    }

    @Test("Log Meal reopens on the typed meal")
    func manualMealRefills() async throws {
        let draft = EntryDraft(foodSearch: "rice", manualMeal: ManualMealDraft(timestamp: Self.time, description: "Rice", carbsGrams: 40))
        #expect(try await reopened(.meal, draft, state: AppState(defaults: makeTestDefaults())) == draft)
    }

    @Test("Log Meal reopens on the edited plate, also when repeating a meal", arguments: [false, true])
    func plateRefills(isRelog: Bool) async throws {
        let estimate = NutritionEstimate(
            description: "Rice", items: [NutritionItem(name: "Rice", carbsG: 50)],
            totalCarbsG: 50, confidence: .medium
        )
        let plate = PlateDraft(
            result: estimate,
            relogMeal: isRelog ? MealEntry(timestamp: Self.time, mealDescription: "Rice", carbsGrams: 50) : nil,
            items: [EditableFoodItem(name: "Rice", carbsG: 35), EditableFoodItem(name: "Beans", carbsG: 12)],
            description: "Rice and beans", timestamp: Self.time, portionMultiplier: 1.5, customPortionText: "",
            followUpHistory: [], followUpText: "", followUpRoundsUsed: 1
        )
        var state = AppState(defaults: makeTestDefaults())
        state.aiConsentFoodPhoto = true
        let draft = EntryDraft(plate: plate)
        #expect(try await reopened(.meal, draft, state: state) == draft)
    }

    @Test("editing a dose reopens with the changes")
    func editRefills() async throws {
        // Recent: a dose older than 48 hours is locked.
        let time = Date().addingTimeInterval(-3600).toRounded(on: 1, .minute)
        let original = InsulinDelivery(id: UUID(), starts: time, ends: time, units: 4, type: .mealBolus)
        var state = AppState(defaults: makeTestDefaults())
        state.insulinDeliveryValues = [original]
        let group = ConsolidatedMarkerGroup(id: "g", time: time, markers: [
            EventMarker(id: "m", time: time, type: .bolus, label: "4U", rawValue: 4, sourceID: original.id),
        ])
        let draft = EntryDraft(edit: EditDraft(
            items: [], carbsEdited: false, description: "",
            mealTime: time, insulinTime: time.addingTimeInterval(-600), ends: time, insulinType: .snackBolus, units: 3
        ))
        #expect(try await reopened(.combinedEntryEdit(group), draft, state: state) == draft)
    }
}

// MARK: - Treatment decision matrix

/// Fixed clock on a minute boundary — SensorGlucose rounds its timestamp to
/// the minute, so an off-boundary `now` would skew reading ages.
private let fixtureNow = Date(timeIntervalSince1970: 1_800_000_000)

/// A sensor reading `ageMinutes` old relative to `fixtureNow`.
private func reading(_ value: Int, ageMinutes: Int = 0, minuteChange: Double? = nil) -> SensorGlucose {
    SensorGlucose(
        timestamp: fixtureNow.addingTimeInterval(TimeInterval(-ageMinutes * 60)),
        rawGlucoseValue: value,
        intGlucoseValue: value,
        minuteChange: minuteChange
    )
}

@Suite("SheetCoordinator treatment decision")
struct TreatmentPresentDecisionTests {
    @Test("stillLow double-flag fixture yields one present — the recheck — and an empty pending")
    func stillLowDoubleFlagYieldsOneRecheck() {
        // Defensive: .treatmentCycleStillLow no longer sets
        // showTreatmentPrompt (DMNC-1560), but if both flags are ever set
        // together the decision must still resolve to the recheck.
        let decision = SheetCoordinator.treatmentPresent(
            showTreatmentPrompt: true,
            alarmFiredAt: Date(),
            recheckDispatched: true,
            treatmentCycleActive: true,
            latestGlucose: reading(62),
            alarmLow: 80,
            predictive: false,
            now: fixtureNow
        )
        #expect(decision?.id == "treatmentRecheck")

        // Both observers presenting the decision results in ONE sheet:
        let c = SheetCoordinator()
        if let decision { c.presentSafety(decision) }
        if let decision { c.presentSafety(decision) } // second observer
        #expect(c.activeSheet?.id == "treatmentRecheck")
        #expect(c.pendingSheet == nil)
    }

    @Test("plain treatment prompt presents the modal")
    func plainPromptPresentsModal() {
        let decision = SheetCoordinator.treatmentPresent(
            showTreatmentPrompt: true,
            alarmFiredAt: Date(),
            recheckDispatched: false,
            treatmentCycleActive: false,
            latestGlucose: reading(65),
            alarmLow: 80,
            predictive: false,
            now: fixtureNow
        )
        #expect(decision?.id == "treatmentModal")
    }

    @Test("recheck with recovered glucose presents nothing (banner handles STABILISED)")
    func recoveredRecheckPresentsNothing() {
        let decision = SheetCoordinator.treatmentPresent(
            showTreatmentPrompt: false,
            alarmFiredAt: nil,
            recheckDispatched: true,
            treatmentCycleActive: true,
            latestGlucose: reading(95),
            alarmLow: 80,
            predictive: false,
            now: fixtureNow
        )
        #expect(decision == nil)
    }

    @Test("genuine prompt with stale recheck flag from a resolved cycle still presents the modal")
    func stalePromptStillPresents() {
        let decision = SheetCoordinator.treatmentPresent(
            showTreatmentPrompt: true,
            alarmFiredAt: Date(),
            recheckDispatched: true,
            treatmentCycleActive: false, // cycle over — recheck branch can't fire
            latestGlucose: reading(64),
            alarmLow: 80,
            predictive: false,
            now: fixtureNow
        )
        #expect(decision?.id == "treatmentModal")
    }

    @Test("no flags presents nothing")
    func noFlagsNothing() {
        let decision = SheetCoordinator.treatmentPresent(
            showTreatmentPrompt: false,
            alarmFiredAt: nil,
            recheckDispatched: false,
            treatmentCycleActive: false,
            latestGlucose: nil,
            alarmLow: 80,
            predictive: false,
            now: fixtureNow
        )
        #expect(decision == nil)
    }
}

// MARK: - Dismissal-interleaving rows (review follow-up)

@Suite("SheetCoordinator dismissal interleavings")
struct SheetCoordinatorDismissalTests {
    @Test("sheetDidDismiss with nothing staged is a no-op")
    func dismissWithNoPending() {
        let c = SheetCoordinator()
        c.present(.meal)
        c.dismiss()
        c.sheetDidDismiss()
        #expect(c.activeSheet == nil)
        #expect(c.pendingSheet == nil)
    }

    @Test("dismiss() clears the active sheet without touching pending")
    func dismissLeavesPending() {
        let c = SheetCoordinator()
        c.present(.meal)
        c.present(.insulin) // staged
        c.dismiss()
        #expect(c.activeSheet == nil)
        #expect(c.pendingSheet?.id == "insulin")
    }

    @Test("dismissThenPresent overwrites an already-staged sheet — most recent intent wins")
    func dismissThenPresentOverwritesPending() {
        let c = SheetCoordinator()
        c.present(.meal)
        c.present(.insulin) // staged
        c.dismissThenPresent(.filteredFoodEntry(takenAt: nil))
        #expect(c.activeSheet == nil)
        #expect(c.pendingSheet?.id == "filteredFoodEntry")

        c.sheetDidDismiss()
        #expect(c.activeSheet?.id == "filteredFoodEntry")
        #expect(c.pendingSheet == nil)
    }

    @Test("a present that lands during the dismissal animation wins over the staged sheet")
    func presentDuringDismissalWins() {
        let c = SheetCoordinator()
        c.present(.meal)
        c.dismissThenPresent(.filteredFoodEntry(takenAt: nil)) // staged, dismissal in flight
        c.present(.bloodGlucose) // user acts before onDismiss fires
        #expect(c.activeSheet?.id == "bloodGlucose")

        // onDismiss for the original sheet fires after the new present:
        // the newer present keeps the screen; the staged sheet stays staged.
        c.sheetDidDismiss()
        #expect(c.activeSheet?.id == "bloodGlucose")
        #expect(c.pendingSheet?.id == "filteredFoodEntry")
    }
}

// MARK: - Treatment decision: nil-glucose rows (review follow-up)

extension TreatmentPresentDecisionTests {
    @Test("recheck flags set but no glucose reading presents nothing")
    func recheckWithoutReadingPresentsNothing() {
        let decision = SheetCoordinator.treatmentPresent(
            showTreatmentPrompt: false,
            alarmFiredAt: nil,
            recheckDispatched: true,
            treatmentCycleActive: true,
            latestGlucose: nil,
            alarmLow: 80,
            predictive: false,
            now: fixtureNow
        )
        #expect(decision == nil)
    }

    @Test("recheck flags set, no glucose, prompt flag set presents nothing — no evidence of a low (DMNC-1560)")
    func recheckWithoutReadingPromptPresentsNothing() {
        let decision = SheetCoordinator.treatmentPresent(
            showTreatmentPrompt: true,
            alarmFiredAt: Date(),
            recheckDispatched: true,
            treatmentCycleActive: true,
            latestGlucose: nil,
            alarmLow: 80,
            predictive: false,
            now: fixtureNow
        )
        #expect(decision == nil)
    }
}

// MARK: - Treatment decision: prompt currency (DMNC-1560)

/// A prompt set by an alarm that is over (recovered, very stale, no reading)
/// must never present; a genuine low always does.
@Suite("SheetCoordinator treatment decision — prompt currency")
struct TreatmentPromptCurrencyTests {
    private func prompt(
        _ glucose: SensorGlucose?,
        predictive: Bool = false,
        recheckDispatched: Bool = false,
        treatmentCycleActive: Bool = false
    ) -> ActiveSheet? {
        SheetCoordinator.treatmentPresent(
            showTreatmentPrompt: true,
            alarmFiredAt: fixtureNow.addingTimeInterval(-3600),
            recheckDispatched: recheckDispatched,
            treatmentCycleActive: treatmentCycleActive,
            latestGlucose: glucose,
            alarmLow: 80,
            predictive: predictive,
            now: fixtureNow
        )
    }

    @Test("recovered (110) — stale prompt presents nothing")
    func recoveredPresentsNothing() {
        #expect(prompt(reading(110)) == nil)
    }

    @Test("exactly at alarmLow (80) presents nothing")
    func atAlarmLowPresentsNothing() {
        #expect(prompt(reading(80)) == nil)
    }

    @Test("low 62 but 20 min old (very stale) presents nothing")
    func veryStaleLowPresentsNothing() {
        #expect(prompt(reading(62, ageMinutes: 20)) == nil)
    }

    @Test("low 62, 10 min old (amber stale tier) still presents — a BLE gap must not hide a low")
    func staleTierLowPresents() {
        #expect(prompt(reading(62, ageMinutes: 10))?.id == "treatmentModal")
    }

    @Test("fresh low 62 presents the modal")
    func freshLowPresents() {
        #expect(prompt(reading(62))?.id == "treatmentModal")
    }

    @Test("predictive 86 falling 1.0/min (projects to 66) presents the modal")
    func predictiveStillFallingPresents() {
        #expect(prompt(reading(86, minuteChange: -1.0), predictive: true)?.id == "treatmentModal")
    }

    @Test("predictive 86 falling 0.2/min (projects to 82) presents nothing")
    func predictiveFlatteningPresentsNothing() {
        #expect(prompt(reading(86, minuteChange: -0.2), predictive: true) == nil)
    }

    @Test("predictive 91 (outside the alarmLow + 10 zone) presents nothing")
    func predictiveAboveClearZonePresentsNothing() {
        #expect(prompt(reading(91, minuteChange: -3.0), predictive: true) == nil)
    }

    @Test("predictive 86 with no slope presents nothing")
    func predictiveNoSlopePresentsNothing() {
        #expect(prompt(reading(86), predictive: true) == nil)
    }

    @Test("predictive flag but reading 70 (actual low) presents the modal")
    func predictiveFlagActualLowPresents() {
        #expect(prompt(reading(70), predictive: true)?.id == "treatmentModal")
    }

    @Test("stillLow then recovered (all flags set, 110) presents nothing")
    func stillLowThenRecoveredPresentsNothing() {
        #expect(prompt(reading(110), predictive: true, recheckDispatched: true, treatmentCycleActive: true) == nil)
    }

    @Test("recheck branch is not staleness-gated: active cycle + 62 aged 20 presents the recheck")
    func recheckNotStalenessGated() {
        #expect(prompt(reading(62, ageMinutes: 20), recheckDispatched: true, treatmentCycleActive: true)?.id == "treatmentRecheck")
    }
    @Test("predictive 86 falling 1.0/min but 7 min old (not fresh) presents nothing")
    func predictiveStaleReadingPresentsNothing() {
        #expect(prompt(reading(86, ageMinutes: 7, minuteChange: -1.0), predictive: true) == nil)
    }

    @Test("source clear: prompt cleared at/above alarmLow + 10 with no active cycle only")
    func sourceClearRule() {
        #expect(shouldClearTreatmentPromptAtSource(glucoseValue: 90, alarmLow: 80, showTreatmentPrompt: true, treatmentCycleActive: false))
        #expect(shouldClearTreatmentPromptAtSource(glucoseValue: 160, alarmLow: 80, showTreatmentPrompt: true, treatmentCycleActive: false))
        #expect(!shouldClearTreatmentPromptAtSource(glucoseValue: 89, alarmLow: 80, showTreatmentPrompt: true, treatmentCycleActive: false))
        #expect(!shouldClearTreatmentPromptAtSource(glucoseValue: 120, alarmLow: 80, showTreatmentPrompt: true, treatmentCycleActive: true))
        #expect(!shouldClearTreatmentPromptAtSource(glucoseValue: 120, alarmLow: 80, showTreatmentPrompt: false, treatmentCycleActive: false))
    }

    @Test("DirectState.isTreatmentPromptCurrent reads latest reading, alarmLow and smoothed slope from state")
    func stateExtensionSingleSource() {
        var state: DirectState = AppState(defaults: makeTestDefaults())
        let now = Date()
        // No reading → not current. Set explicitly: init reads the shared App Group.
        state.latestSensorGlucose = nil
        #expect(!state.isTreatmentPromptCurrent(predictive: false, now: now))
        state.latestSensorGlucose = SensorGlucose(timestamp: now, rawGlucoseValue: 60, intGlucoseValue: 60)
        #expect(state.isTreatmentPromptCurrent(predictive: false, now: now))
        state.latestSensorGlucose = SensorGlucose(timestamp: now, rawGlucoseValue: 150, intGlucoseValue: 150)
        #expect(!state.isTreatmentPromptCurrent(predictive: true, now: now))
    }

    @Test("predictive prompt uses the smoothed slope when supplied: flat latest reading, falling average still presents")
    func predictiveSmoothedSlopeOverridesLatest() {
        let sheet = SheetCoordinator.treatmentPresent(
            showTreatmentPrompt: true,
            alarmFiredAt: fixtureNow,
            recheckDispatched: false,
            treatmentCycleActive: false,
            latestGlucose: reading(86, minuteChange: -0.1),
            alarmLow: 80,
            predictive: true,
            smoothedMinuteChange: -1.0,
            now: fixtureNow
        )
        #expect(sheet?.id == "treatmentModal")
    }

    @Test("smoothedMinuteChange averages the last three known slopes and needs two samples")
    func smoothedSlopeHelper() {
        let readings = [
            reading(100, ageMinutes: 4, minuteChange: -2.0),
            reading(98, ageMinutes: 3, minuteChange: nil),
            reading(96, ageMinutes: 2, minuteChange: -1.0),
            reading(95, ageMinutes: 1, minuteChange: -0.5),
            reading(94, minuteChange: -1.5),
        ]
        #expect(smoothedMinuteChange(of: readings) == -1.0)
        #expect(smoothedMinuteChange(of: [reading(94, minuteChange: -1.5)]) == nil)
    }
}

// MARK: - Overdue recheck after the low prompt

/// Runs the real ContentView: its sheet handling is what is under test.
@Suite("Overdue recheck presentation")
@MainActor
struct OverdueRecheckPresentationTests {
    private func wait(_ what: Comment, until condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(10)
        while !condition(), Date() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        try #require(condition(), what)
    }

    @Test("still low after an overdue treatment: the recheck sheet waits until the prompt has closed, then shows")
    func recheckAfterPromptCloses() async throws {
        func reading(_ value: Int) -> SensorGlucose {
            SensorGlucose(glucoseValue: value)
        }
        var state = AppState(defaults: makeTestDefaults())
        state.hypoTreatmentWaitMinutes = 15
        state.latestSensorGlucose = reading(60)
        let store = DirectStore(initialState: state, reducer: directReducer, middlewares: [treatmentCycleMiddleware(notifications: RecheckNotifications(schedule: { _ in }, cancelPending: {}))])

        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let root = UIHostingController(rootView: ContentView().environmentObject(store))
        window.rootViewController = root
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await wait("active") { store.state.appState == .active }

        store.dispatch(.showTreatmentPrompt(alarmFiredAt: Date()))
        try await wait("prompt") { root.presentedViewController != nil }
        let prompt = root.presentedViewController

        let juice = FavoriteFood(
            mealDescription: "Juice", carbsGrams: 15, proteinGrams: nil, fatGrams: nil,
            calories: nil, fiberGrams: nil, sortOrder: 0, isHypoTreatment: true
        )
        store.dispatch(.logHypoTreatment(favorite: juice, alarmFiredAt: Date(), overrideTimestamp: Date().addingTimeInterval(-20 * 60)))
        // Logging closes the prompt, and only that judges the treatment.
        #expect(store.state.recheckDispatched == false)
        try await wait("verdict") { store.state.recheckDispatched }
        try await wait("recheck sheet") { root.presentedViewController.map { $0 !== prompt } ?? false }
    }

    @Test("with an entry kept, the recheck still takes over, and the entry comes back after it")
    func recheckOverReopenedEntry() async throws {
        var state = AppState(defaults: makeTestDefaults())
        state.hypoTreatmentWaitMinutes = 15
        state.latestSensorGlucose = SensorGlucose(glucoseValue: 60)
        let store = DirectStore(initialState: state, reducer: directReducer, middlewares: [treatmentCycleMiddleware(notifications: RecheckNotifications(schedule: { _ in }, cancelPending: {}))])
        let sheets = SheetCoordinator()

        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let root = UIHostingController(rootView: ContentView(sheets: sheets).environmentObject(store))
        window.rootViewController = root
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await wait("active") { store.state.appState == .active }

        let dose = InsulinDraft(units: 4, type: .mealBolus, starts: Date(), ends: Date(), staged: [])
        sheets.present(.insulin)
        try await wait("insulin") { root.presentedViewController != nil }
        try await Task.sleep(for: .milliseconds(700))
        sheets.keep(\.insulin, dose)

        store.dispatch(.showTreatmentPrompt(alarmFiredAt: Date()))
        try await wait("prompt") { sheets.activeSheet?.id == "treatmentModal" }
        try await Task.sleep(for: .milliseconds(1500))
        let prompt = root.presentedViewController

        let juice = FavoriteFood(
            mealDescription: "Juice", carbsGrams: 15, proteinGrams: nil, fatGrams: nil,
            calories: nil, fiberGrams: nil, sortOrder: 0, isHypoTreatment: true
        )
        store.dispatch(.logHypoTreatment(favorite: juice, alarmFiredAt: Date(), overrideTimestamp: Date().addingTimeInterval(-20 * 60)))
        try await wait("recheck") { sheets.activeSheet?.id == "treatmentRecheck" }
        try await Task.sleep(for: .milliseconds(1500))
        let recheck = try #require(root.presentedViewController, "the recheck must be on screen")
        #expect(recheck !== prompt)
        #expect(!recheck.isBeingDismissed)

        sheets.dismiss()
        try await wait("entry back") { sheets.activeSheet?.id == "insulin" }
        try await Task.sleep(for: .milliseconds(1500))
        #expect(root.presentedViewController != nil)
        #expect(sheets.liveDraft.insulin == dose)
    }
}

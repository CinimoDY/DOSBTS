//
//  RootSheetContent.swift
//  DOSBTS
//
//  Sheet content for the app's single presentation root (R8a). Hosted by
//  ContentView's `.sheet(item:)`; routes nested dismiss-then-present flows
//  back through the SheetCoordinator.
//

import SwiftUI

struct RootSheetContent: View {
    @EnvironmentObject var store: DirectStore
    @EnvironmentObject var sheets: SheetCoordinator
    @EnvironmentObject var addedHighlighter: AddedEntryHighlighter
    @EnvironmentObject var loggedEntryToast: LoggedEntryToastController

    let sheet: ActiveSheet

    var body: some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let draft = sheets.restoredDraft {
                    KeptEntryNotice(draft: draft)
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch sheet {
        case .insulin:
            // currentIOB is a live computed property inside AddInsulinView
            // (reads from the same store via @EnvironmentObject), so the
            // stacking warning stays accurate if the user adjusts basal DIA
            // or a new delivery lands while this sheet is open.
            //
            // Batch staging (DMNC-1413): CONFIRM commits every staged entry
            // plus the current form in one dispatch, not one-at-a-time.
            AddInsulinView(
                kept: sheets.restoredDraft?.insulin,
                addCallback: { deliveries in
                    sheets.entryLogged(in: sheet.id)
                    store.dispatch(.addInsulinDelivery(insulinDeliveryValues: deliveries))
                    for delivery in deliveries {
                        addedHighlighter.flash(delivery.id)
                    }
                    DirectNotifications.shared.hapticNotification(.success)
                    if deliveries.count == 1, let only = deliveries.first {
                        loggedEntryToast.stage(.insulin(only))
                    } else {
                        loggedEntryToast.stage(.insulinBatch(deliveries))
                    }
                }
            )
            .environmentObject(store)

        case .meal:
            UnifiedFoodEntryView(kept: sheets.restoredDraft)
                .environmentObject(store)

        case .bloodGlucose:
            AddBloodGlucoseView(kept: sheets.restoredDraft?.bloodGlucose, glucoseUnit: store.state.glucoseUnit) { time, value in
                sheets.entryLogged(in: sheet.id)
                let glucose = BloodGlucose(id: UUID(), timestamp: time, glucoseValue: value)
                store.dispatch(.addBloodGlucose(glucoseValues: [glucose]))
                addedHighlighter.flash(glucose.id)
                DirectNotifications.shared.hapticNotification(.success)
                loggedEntryToast.stage(.bloodGlucose(glucose))
            }

        case .journalNote:
            // No loggedEntryToast stage: notes have no undo case (deliberately
            // out of scope for V1 — see docs/plans/2026-08-09-journal-notes-v1-plan.md).
            AddJournalNoteView(kept: sheets.restoredDraft?.note) { timestamp, text, tag in
                sheets.entryLogged(in: sheet.id)
                let note = JournalNote(id: UUID(), timestamp: timestamp, text: text, tag: tag)
                store.dispatch(.addJournalNote(journalNoteValues: [note]))
                addedHighlighter.flash(note.id)
                DirectNotifications.shared.hapticNotification(.success)
            }

        case .logOther:
            LogOtherView()

        case .treatmentModal(let alarmFiredAt):
            TreatmentModalView(
                alarmFiredAt: alarmFiredAt,
                onMoreTapped: { takenAt in
                    // Stage the filtered entry sheet — presented via
                    // onDismiss after this modal closes.
                    sheets.dismissThenPresent(.filteredFoodEntry(takenAt: takenAt))
                }
            )
            .environmentObject(store)

        case .filteredFoodEntry(let takenAt):
            UnifiedFoodEntryView(filterToHypoTreatments: true, treatmentTakenAt: takenAt)
                .environmentObject(store)

        case .treatmentRecheck(let glucoseValue):
            TreatmentModalView(
                alarmFiredAt: store.state.alarmFiredAt ?? Date(),
                onMoreTapped: { takenAt in
                    sheets.dismissThenPresent(.filteredFoodEntry(takenAt: takenAt))
                },
                isRecheckMode: true,
                recheckGlucoseValue: glucoseValue
            )
            .environmentObject(store)
            .onChange(of: store.state.treatmentCycleActive) { _, isActive in
                // Glucose is back up and the cycle has ended: "STILL LOW" is no longer true.
                // Checked by id, so it never closes a sheet that has taken this one's place.
                if !isActive, sheets.activeSheet?.id == sheet.id { sheets.dismiss() }
            }

        case .entryGroupReadOverlay(let group):
            EntryGroupListOverlay(
                group: group,
                mealEntries: store.state.mealEntryValues,
                insulinDeliveries: store.state.insulinDeliveryValues,
                exerciseEntries: store.state.exerciseEntryValues,
                mealImpacts: computeMealImpactsDict(for: group),
                personalFoodAvgs: computePersonalFoodAvgsDict(for: group),
                card: store.state.mealCard,
                newestReadingID: store.state.sensorGlucoseValues.last?.id,
                glucoseUnit: store.state.glucoseUnit,
                iobAtTime: { date in
                    let bolusModel = store.state.bolusInsulinPreset.model
                    let basalModel = ExponentialInsulinModel.basal(diaMinutes: store.state.basalDIAMinutes)
                    let result = computeIOB(
                        deliveries: store.state.iobDeliveries,
                        bolusModel: bolusModel,
                        basalModel: basalModel,
                        at: date
                    )
                    return result.total > 0.05 ? result.total : nil
                },
                confoundersFor: { meal in
                    detectMealConfounders(
                        meal: meal,
                        insulinDeliveryValues: store.state.insulinDeliveryValues,
                        exerciseEntryValues: store.state.exerciseEntryValues,
                        // The meals just before the shown time count too.
                        mealEntryValues: store.state.mealLeadIn + store.state.mealEntryValues
                    )
                },
                onEditEntry: { marker in
                    // Edit just this one entry: synthesize a single-marker group
                    // and route through the coordinator's dismiss-then-present
                    // (never a nested sheet). With one marker CombinedEntryEditView's
                    // delete label resolves to "Delete Meal"/"Delete Insulin" —
                    // "Delete Both" is unreachable from this flow.
                    let single = ConsolidatedMarkerGroup(
                        id: "edit-\(marker.id)",
                        time: marker.time,
                        markers: [marker]
                    )
                    sheets.dismissThenPresent(.combinedEntryEdit(single))
                },
                onDeleteEntry: { marker in
                    // Resolve the entity by sourceID and dispatch the mapped
                    // whole-record delete. Insulin stages an UNDO toast (the only
                    // type with a LoggedEntry undo case); it's staged rather than
                    // shown because the toast overlay is occluded by this sheet —
                    // ContentView's sheet onDismiss drains it via showStagedIfAny().
                    switch EntryGroupListOverlay.deleteKind(for: marker.type) {
                    case .meal:
                        if let meal = store.state.mealEntryValues.first(where: { $0.id == marker.sourceID }) {
                            store.dispatch(.deleteMealEntry(mealEntry: meal))
                        }
                    case .insulin:
                        if let delivery = store.state.insulinDeliveryValues.first(where: { $0.id == marker.sourceID }) {
                            store.dispatch(.deleteInsulinDelivery(insulinDelivery: delivery))
                            // Single staged-toast slot, last-wins BY DESIGN: a
                            // second insulin swipe-delete in the same overlay
                            // session replaces the first staged UNDO (the slot
                            // drains on sheet dismiss, not per delete). The
                            // earlier delete is then un-undoable from the toast
                            // — an accepted trade-off of the single-slot
                            // LoggedEntryToastController.
                            loggedEntryToast.stage(.deletedInsulin(delivery))
                        }
                    case .exercise:
                        if let exercise = store.state.exerciseEntryValues.first(where: { $0.id == marker.sourceID }) {
                            store.dispatch(.deleteExerciseEntry(exerciseEntry: exercise))
                        }
                    }
                },
                onLoadCard: { store.dispatch(.loadMealCard(meal: $0, isRefresh: $1)) },
                onDismiss: { sheets.dismiss() }
            )
            // The card of a meal needs the height: its result is at the bottom.
            .presentationDetents(group.markers.filter { $0.type == .meal }.count == 1 ? [.large] : [.medium, .large])
            .presentationDragIndicator(.visible)

        case .combinedEntryEdit(let group):
            CombinedEntryEditView(originalGroup: group, kept: sheets.restoredDraft?.edit)
                .environmentObject(store)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)

        case let .whatsNew(builds, allBuilds):
            // Own NavigationStack so the title bar + Done button render in the
            // sheet. Linked entries dismiss-then-navigate (KTD6): no nested
            // sheet — the destination just switches tab / pushes a Settings
            // category. lastSeenBuild already advanced at present time (KTD5),
            // so the dismiss path needs no special handling.
            NavigationStack {
                WhatsNewView(
                    builds: builds,
                    allBuilds: allBuilds,
                    linksActive: true,
                    onSelectDestination: { destination in
                        sheets.dismiss()
                        for action in destination.actions() {
                            store.dispatch(action)
                        }
                    }
                )
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Done") { sheets.dismiss() }
                            .foregroundStyle(AmberTheme.amberLight)
                    }
                }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    // MARK: - Helpers

    private func computeMealImpactsDict(for group: ConsolidatedMarkerGroup) -> [UUID: MealImpact] {
        var dict: [UUID: MealImpact] = [:]
        for marker in group.markers where marker.type == .meal {
            guard let meal = store.state.mealEntryValues.first(where: { $0.id == marker.sourceID }) else { continue }
            let isInProgress = Date().timeIntervalSince(meal.timestamp) < 2 * 60 * 60
            let delta = computeMealOverlayDelta(
                meal: meal,
                isInProgress: isInProgress,
                sensorGlucoseValues: store.state.sensorGlucoseValues
            )
            if let d = delta.delta {
                dict[meal.id] = MealImpact(
                    mealEntryId: meal.id,
                    baselineGlucose: nil,
                    peakGlucose: 0,
                    deltaMgDL: d,
                    timeToPeakMinutes: 0,
                    isClean: true,
                    timestamp: meal.timestamp
                )
            }
        }
        return dict
    }

    private func computePersonalFoodAvgsDict(for group: ConsolidatedMarkerGroup) -> [UUID: PersonalFoodGlycemic] {
        var dict: [UUID: PersonalFoodGlycemic] = [:]
        for marker in group.markers where marker.type == .meal {
            guard let meal = store.state.mealEntryValues.first(where: { $0.id == marker.sourceID }),
                  let sessionId = meal.analysisSessionId,
                  let food = store.state.personalFoodValues.first(where: { $0.analysisSessionId == sessionId }),
                  food.observationCount >= 2,
                  let avg = food.avgDeltaMgDL
            else { continue }
            dict[meal.id] = PersonalFoodGlycemic(
                avgDelta: Int(avg),
                observationCount: food.observationCount
            )
        }
        return dict
    }
}

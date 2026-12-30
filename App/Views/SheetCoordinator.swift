//
//  SheetCoordinator.swift
//  DOSBTS
//
//  Single app-level presentation root (R8a). The ActiveSheet enum,
//  pendingSheet sequencing, and treatment-prompt/recheck observers moved
//  here from OverviewView so any surface (chart taps, quick actions, the
//  persistent status bar, treatment observers) presents through ONE root —
//  a second root recreates the sibling-sheet collision class
//  (docs/solutions/ui-bugs/swiftui-nested-sheets-present-wrong-view-20260316.md).
//

import Combine
import Foundation

// MARK: - Active Sheet Enum

enum ActiveSheet: Identifiable {
    case insulin
    case meal
    case bloodGlucose
    case journalNote
    /// What the + beside INSULIN and MEAL offers.
    case logOther
    case treatmentModal(alarmFiredAt: Date)
    /// `takenAt` is the time picked in the low prompt; not part of the id.
    case filteredFoodEntry(takenAt: Date?)
    case treatmentRecheck(glucoseValue: Int)
    case entryGroupReadOverlay(ConsolidatedMarkerGroup)
    case combinedEntryEdit(ConsolidatedMarkerGroup)
    // What's New auto-sheet (DMNC-1147). Builds are captured at decision time
    // (before lastSeenBuild advances, KTD5); the id is constant so a second
    // present is a no-op.
    case whatsNew(builds: [ChangelogBuild], allBuilds: [ChangelogBuild])

    var id: String {
        switch self {
        case .insulin: return "insulin"
        case .meal: return "meal"
        case .bloodGlucose: return "bloodGlucose"
        // Constant id: Insights and the + menu both present this
        // case, so a second request while it is up is a no-op rather than a
        // duplicate sheet.
        case .journalNote: return "journalNote"
        case .logOther: return "logOther"
        case .treatmentModal: return "treatmentModal"
        case .filteredFoodEntry: return "filteredFoodEntry"
        case .treatmentRecheck: return "treatmentRecheck"
        case .entryGroupReadOverlay(let g): return "entryGroupReadOverlay-\(g.id)"
        case .combinedEntryEdit(let g): return "combinedEntryEdit-\(g.id)"
        case .whatsNew: return "whatsNew"
        }
    }

    /// Entry sheets whose unsaved input survives a low prompt.
    var keepsInput: Bool {
        switch self {
        case .insulin, .meal, .bloodGlucose, .journalNote, .combinedEntryEdit: return true
        case .logOther, .treatmentModal, .filteredFoodEntry, .treatmentRecheck, .entryGroupReadOverlay, .whatsNew: return false
        }
    }
}

// MARK: - SheetCoordinator

/// Present semantics (KTD-1):
/// - *Safety presents* (`treatmentModal`, `treatmentRecheck`) **preempt** —
///   they replace the active sheet immediately, matching the pre-lift
///   observer behavior where the treatment modal swapped in over anything.
///   A queued safety prompt a hypo user never sees is the failure mode.
/// - *Ordinary presents* follow the pendingSheet path: present directly when
///   nothing is up, otherwise stage behind the active sheet.
/// - Contention: at most one pending sheet; safety always survives a
///   collision (a staged ordinary is dropped when safety preempts).
/// - Duplicate present requests (same case id as active or pending) are
///   ignored — this is also what collapses the stillLow double-flag into
///   exactly one visible present.
final class SheetCoordinator: ObservableObject {
    @Published var activeSheet: ActiveSheet? {
        didSet {
            guard activeSheet?.id != oldValue?.id else { return }
            restoredDraft = nil
            liveDraft = EntryDraft()
            isDraftClosed = false
        }
    }
    @Published private(set) var pendingSheet: ActiveSheet?

    /// Set while the open sheet is one that a low prompt had replaced.
    @Published private(set) var restoredDraft: EntryDraft?

    /// Not published: it changes with every keystroke and nothing renders it.
    private(set) var liveDraft = EntryDraft()
    private var isDraftClosed = false
    private var interrupted: (sheet: ActiveSheet, draft: EntryDraft)?

    // MARK: Present

    /// Ordinary present: direct when idle, staged when a sheet is up.
    func present(_ sheet: ActiveSheet) {
        guard !isDuplicate(sheet) else { return }

        if activeSheet == nil {
            // Tapped while the prompt is still closing: one sheet with the kept input,
            // not an empty one now and the kept one after it.
            if let kept = interrupted, kept.sheet.id == sheet.id {
                reopen(kept)
            } else {
                activeSheet = sheet
            }
        } else {
            // Most-recent intent wins the single pending slot.
            pendingSheet = sheet
        }
    }

    /// Safety present: preempts immediately. Never queued — a staged
    /// ordinary sheet is dropped, never the safety.
    func presentSafety(_ sheet: ActiveSheet) {
        guard !isDuplicate(sheet) else { return }

        if let activeSheet, activeSheet.keepsInput, !liveDraft.isEmpty {
            interrupted = (activeSheet, liveDraft)
        }
        pendingSheet = nil
        activeSheet = sheet
    }

    // MARK: Unsaved input

    /// Ignored once the sheet is replaced or its entry is logged: a view that is
    /// going away must neither wipe the kept input nor bring a logged dose back.
    func keep<Value>(_ keyPath: WritableKeyPath<EntryDraft, Value>, _ value: Value) {
        guard let activeSheet, activeSheet.keepsInput, !isDraftClosed else { return }
        liveDraft[keyPath: keyPath] = value
    }

    /// Call when an entry is logged (or deleted) in that sheet. The sheet is named because
    /// the tap can land while a prompt is already replacing it, and because food logged
    /// from the hypo list must not drop a kept dose.
    func entryLogged(in sheetID: String, sheetStaysOpen: Bool = false) {
        if interrupted?.sheet.id == sheetID {
            interrupted = nil
        }
        guard activeSheet?.id == sheetID else { return }
        restoredDraft = nil
        liveDraft = EntryDraft()
        isDraftClosed = !sheetStaysOpen
    }

    /// The reopened form was left without logging it, but its sheet is still open.
    func restoredFormClosed() {
        restoredDraft = nil
    }

    private func reopen(_ kept: (sheet: ActiveSheet, draft: EntryDraft)) {
        interrupted = nil
        activeSheet = kept.sheet
        restoredDraft = kept.draft
        liveDraft = kept.draft // kept again if another prompt comes before the view reports
    }

    /// The hypo food list is open or about to open, so a prompt would only take it away.
    var isChoosingTreatment: Bool {
        [activeSheet, pendingSheet].contains { $0?.id == "filteredFoodEntry" }
    }

    /// A treatment was logged elsewhere (notification button): nothing left to ask.
    func treatmentLogged() {
        if activeSheet?.id == "treatmentModal" || activeSheet?.id == "treatmentRecheck" {
            dismiss()
        }
    }

    /// Dismiss-then-present sequencing (e.g. treatment modal → filtered
    /// food entry): stages the next sheet and closes the current one; the
    /// onDismiss hook promotes it once the dismissal animation completes.
    func dismissThenPresent(_ sheet: ActiveSheet) {
        pendingSheet = sheet
        activeSheet = nil
    }

    func dismiss() {
        activeSheet = nil
    }

    /// Wire to `.sheet(item:onDismiss:)` — promotes a staged sheet, or else
    /// reopens the one a low prompt replaced.
    func sheetDidDismiss() {
        // A present that landed during the dismissal animation wins; the
        // staged sheet stays staged and promotes when that one dismisses.
        guard activeSheet == nil else { return }

        if let pending = pendingSheet {
            pendingSheet = nil
            activeSheet = pending
        } else if let kept = interrupted {
            reopen(kept)
        }
    }

    // MARK: Treatment decision

    /// One derived decision for the treatment observers (and cold launch /
    /// foreground). Pure so the matrix is unit-testable.
    ///
    /// - Recheck: a dispatched still-low recheck of an active cycle with a
    ///   reading below `alarmLow` presents the recheck sheet. Deliberately NOT
    ///   staleness-gated — the cycle owns its own stale-data handling.
    /// - Prompt: `showTreatmentPrompt` + `alarmFiredAt` present the treatment
    ///   modal only while the alarm is still current
    ///   (`isTreatmentPromptCurrent`, DMNC-1560): a fresh-enough reading below
    ///   `alarmLow`, or — for a predictive prompt — one still projected to
    ///   cross it. A prompt surviving recovery, a very stale reading or no
    ///   reading yields nil; the caller clears the flag.
    static func treatmentPresent(
        showTreatmentPrompt: Bool,
        alarmFiredAt: Date?,
        recheckDispatched: Bool,
        treatmentCycleActive: Bool,
        latestGlucose: SensorGlucose?,
        alarmLow: Int,
        predictive: Bool,
        smoothedMinuteChange: Double? = nil,
        now: Date = Date()
    ) -> ActiveSheet? {
        decide(
            showTreatmentPrompt: showTreatmentPrompt,
            alarmFiredAt: alarmFiredAt,
            recheckDispatched: recheckDispatched,
            treatmentCycleActive: treatmentCycleActive,
            latestGlucoseValue: latestGlucose?.glucoseValue,
            alarmLow: alarmLow,
            isPromptCurrent: {
                isTreatmentPromptCurrent(latestGlucose: latestGlucose, alarmLow: alarmLow, predictive: predictive, smoothedMinuteChange: smoothedMinuteChange, now: now)
            }
        )
    }

    /// The same decision read straight from app state; prompt currency goes
    /// through the single `DirectState.isTreatmentPromptCurrent` source.
    static func treatmentPresent(state: DirectState, now: Date = Date()) -> ActiveSheet? {
        decide(
            showTreatmentPrompt: state.showTreatmentPrompt,
            alarmFiredAt: state.alarmFiredAt,
            recheckDispatched: state.recheckDispatched,
            treatmentCycleActive: state.treatmentCycleActive,
            latestGlucoseValue: state.latestSensorGlucose?.glucoseValue,
            alarmLow: state.alarmLow,
            isPromptCurrent: { state.isTreatmentPromptCurrent(predictive: state.predictiveLowAlarmFired, now: now) }
        )
    }

    private static func decide(
        showTreatmentPrompt: Bool,
        alarmFiredAt: Date?,
        recheckDispatched: Bool,
        treatmentCycleActive: Bool,
        latestGlucoseValue: Int?,
        alarmLow: Int,
        isPromptCurrent: () -> Bool
    ) -> ActiveSheet? {
        if recheckDispatched, treatmentCycleActive,
           let glucose = latestGlucoseValue, glucose < alarmLow {
            return .treatmentRecheck(glucoseValue: glucose)
        }

        // A stale recheckDispatched left over from an earlier, resolved
        // recheck must not block a genuine prompt.
        if showTreatmentPrompt, let alarmFiredAt, isPromptCurrent() {
            return .treatmentModal(alarmFiredAt: alarmFiredAt)
        }

        return nil
    }

    // MARK: Private

    private func isDuplicate(_ sheet: ActiveSheet) -> Bool {
        sheet.id == activeSheet?.id || sheet.id == pendingSheet?.id
    }
}

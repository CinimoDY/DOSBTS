//
//  LoggedEntryToast.swift
//  DOSBTS
//
//  Generalised log-confirmation toast (DMNC-1294). Covers manual meal,
//  insulin, and blood glucose paths where the entry sheet closes on log.
//  Quick-log paths (favorites/recents) keep their in-sheet LoggedMealToast.
//
//  Usage pattern:
//    1. In the log callback (before dismiss): loggedEntryToast.stage(.insulin(d))
//    2. In ContentView's sheet onDismiss: loggedEntryToast.showStagedIfAny()
//    3. ContentView overlay renders LoggedEntryToastView and dispatches UNDO.
//

import SwiftUI

// MARK: - LoggedEntry

enum LoggedEntry: Equatable {
    // Log actions — undo = delete the just-logged entry
    case meal(MealEntry)
    case insulin(InsulinDelivery)
    // Batch insulin log (DMNC-1413) — RootSheetContent stages `.insulin(d)`
    // when the batch has exactly one element, `.insulinBatch(ds)` otherwise,
    // so this case is only ever constructed with 2+ deliveries.
    case insulinBatch([InsulinDelivery])
    case bloodGlucose(BloodGlucose)
    // Swipe-delete actions — undo = restore the deleted entry
    case deletedBloodGlucose(BloodGlucose)
    case deletedInsulin(InsulinDelivery)
    case deletedSensorGlucose(SensorGlucose)

    /// Swipe-delete entries: the toast shows a delete icon and UNDO restores.
    var isDeletion: Bool {
        switch self {
        case .deletedBloodGlucose, .deletedInsulin, .deletedSensorGlucose: return true
        case .meal, .insulin, .insulinBatch, .bloodGlucose: return false
        }
    }

    func label(glucoseUnit: GlucoseUnit) -> String {
        switch self {
        case .meal(let m):
            return "Logged: \(m.mealDescription)"
        case .insulin(let i):
            return "Logged: \(i.units.asInsulinUnits()) \(i.type.localizedDescription)"
        case .insulinBatch(let deliveries):
            return "Logged: \(deliveries.count) insulin entries"
        case .bloodGlucose(let g):
            return "Logged: BG \(g.glucoseValue.asGlucose(glucoseUnit: glucoseUnit, withUnit: true))"
        case .deletedBloodGlucose(let g):
            return "Deleted: BG \(g.glucoseValue.asGlucose(glucoseUnit: glucoseUnit, withUnit: true))"
        case .deletedInsulin(let i):
            return "Deleted: \(i.units.asInsulinUnits()) \(i.type.localizedDescription)"
        case .deletedSensorGlucose:
            return "Deleted CGM reading"
        }
    }
}

// MARK: - LoggedToastRow

/// The one look for every confirmation toast: a large status icon, a label that
/// may wrap to two lines, and a UNDO button with a full-height tap target.
/// Shared by `LoggedEntryToastView` and `LoggedMealToast` so they never diverge.
struct LoggedToastRow: View {
    let icon: String
    let iconTint: Color
    let label: String
    let onUndo: () -> Void

    var body: some View {
        HStack(spacing: DOSSpacing.sm) {
            Image(systemName: icon)
                .font(DOSTypography.displayMedium)
                .foregroundStyle(iconTint)
                .accessibilityHidden(true)

            Text(label)
                .font(DOSTypography.bodyLarge)
                .foregroundStyle(AmberTheme.amber)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button("UNDO", action: onUndo)
                .font(DOSTypography.button)
                .foregroundStyle(AmberTheme.cgaGreen)
                .frame(minHeight: 44)
        }
        .dosCard(.toast, stroke: AmberTheme.amber, padding: DOSSpacing.md)
        .padding(.horizontal, DOSSpacing.md)
        .padding(.bottom, DOSSpacing.md)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

// MARK: - LoggedEntryToastView

struct LoggedEntryToastView: View {
    let entry: LoggedEntry
    let label: String
    let onUndo: () -> Void

    var body: some View {
        LoggedToastRow(
            icon: entry.isDeletion ? "trash.circle.fill" : "checkmark.circle.fill",
            iconTint: entry.isDeletion ? AmberTheme.cgaRed : AmberTheme.cgaGreen,
            label: label,
            onUndo: onUndo
        )
    }
}

// MARK: - LoggedEntryToastController

/// Show/dismiss lifecycle for the post-dismiss confirmation toast.
///
/// Stage an entry during the log callback (before the sheet dismisses), then
/// call `showStagedIfAny()` from the sheet's `onDismiss` to surface it once
/// the sheet is fully gone. Re-staging before `showStagedIfAny()` replaces
/// the pending entry; re-showing while active resets the auto-dismiss timer.
@MainActor
final class LoggedEntryToastController: ObservableObject {
    static let autoDismissDelay: TimeInterval = 3.0

    @Published private(set) var active: LoggedEntry?

    private var staged: LoggedEntry?
    private var queued: [LoggedEntry] = []
    private var workItem: DispatchWorkItem?

    func stage(_ entry: LoggedEntry) {
        staged = entry
    }

    /// Another entry sheet follows straight away and may stage its own toast:
    /// keep this one, so its UNDO isn't lost.
    func holdStaged() {
        if let staged { queued.append(staged) }
        staged = nil
    }

    func showStagedIfAny() {
        holdStaged()
        guard !queued.isEmpty else { return }
        show(queued.removeFirst())
    }

    func show(_ entry: LoggedEntry) {
        active = entry
        workItem?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.dismiss() }
        workItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.autoDismissDelay, execute: item)
    }

    func dismiss() {
        workItem?.cancel()
        workItem = nil
        active = nil
        showStagedIfAny()
    }
}

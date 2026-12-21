//
//  LoggedMealToast.swift
//  DOSBTS
//
//  Confirmation toast for quick-logged meals (DMNC-796). Extracted from
//  UnifiedFoodEntryView; shape and timing preserved (bottom overlay, 3s
//  auto-dismiss, UNDO). The caller owns the logged MealEntry and the undo
//  side effect — the toast never dispatches deletes itself, so the UNDO
//  reference always carries the UUID the caller persisted.
//

import SwiftUI

// MARK: - LoggedMealToast

struct LoggedMealToast: View {
    let meal: MealEntry
    let onUndo: () -> Void

    var body: some View {
        LoggedToastRow(
            icon: "checkmark.circle.fill",
            iconTint: AmberTheme.cgaGreen,
            label: "Logged: \(meal.mealDescription)",
            onUndo: onUndo
        )
    }
}

// MARK: - LoggedMealToastController

/// Show/dismiss lifecycle for the toast: 3s auto-dismiss, re-show replaces
/// content and resets the timer. Publishes state only — the presenting view
/// owns the animation (`.animation(_:value:)` on the overlay).
@MainActor
final class LoggedMealToastController: ObservableObject {
    static let autoDismissDelay: TimeInterval = 3.0

    @Published private(set) var meal: MealEntry?

    /// Custom UNDO side effect for this toast; nil = the caller's default
    /// (delete the logged entry). Count-mode ADD uses it to restore the base entry.
    private(set) var undoAction: (() -> Void)?

    private var workItem: DispatchWorkItem?

    func show(_ meal: MealEntry, undo: (() -> Void)? = nil) {
        self.meal = meal
        self.undoAction = undo
        workItem?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.dismiss() }
        workItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.autoDismissDelay, execute: item)
    }

    func dismiss() {
        workItem?.cancel()
        workItem = nil
        undoAction = nil
        meal = nil
    }
}

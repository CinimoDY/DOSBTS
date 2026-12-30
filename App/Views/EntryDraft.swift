//
//  EntryDraft.swift
//  DOSBTS
//
//  Unsaved input of the open entry sheet. A low prompt replaces that sheet, which
//  destroys its state, so the views report their input to `SheetCoordinator` as it
//  changes and get it back when the sheet reopens.
//

import SwiftUI

// MARK: - EntryDraft

struct EntryDraft: Equatable {
    var insulin: InsulinDraft?
    var bloodGlucose: BloodGlucoseDraft?
    var note: NoteDraft?
    var edit: EditDraft?
    // The Log Meal sheet: its search field and whichever form is pushed on top.
    var foodSearch = ""
    var manualMeal: ManualMealDraft?
    var plate: PlateDraft?

    var isEmpty: Bool { self == EntryDraft() }
}

struct InsulinDraft: Equatable {
    var units: Double?
    var type: InsulinType
    var starts: Date
    var ends: Date
    var staged: [InsulinDelivery]
}

struct BloodGlucoseDraft: Equatable {
    var time: Date
    var displayValue: Double?
}

struct NoteDraft: Equatable {
    var timestamp: Date
    var text: String
    var tag: JournalNoteTag?
}

struct EditDraft: Equatable {
    var items: [EditableFoodItem]
    var carbsEdited: Bool
    var description: String
    var mealTime: Date
    var insulinTime: Date
    var ends: Date
    var insulinType: InsulinType
    var units: Double?
}

struct ManualMealDraft: Equatable {
    var timestamp: Date
    var description: String
    var carbsGrams: Double?
}

struct PlateDraft: Equatable {
    var result: NutritionEstimate
    var relogMeal: MealEntry?
    var items: [EditableFoodItem]
    var description: String
    var timestamp: Date
    var portionMultiplier: Double
    var customPortionText: String
    var followUpHistory: [ConversationTurn]
    var followUpText: String
    var followUpRoundsUsed: Int
    var photo: Data?
}

// MARK: - Reporting

extension View {
    /// Reports unsaved input to the sheet root. Pass nil when there is nothing to lose.
    func keepsDraft<Value: Equatable>(_ keyPath: WritableKeyPath<EntryDraft, Value>, _ value: Value) -> some View {
        modifier(KeepsDraft(keyPath: keyPath, value: value))
    }
}

private struct KeepsDraft<Value: Equatable>: ViewModifier {
    @EnvironmentObject var sheets: SheetCoordinator

    let keyPath: WritableKeyPath<EntryDraft, Value>
    let value: Value

    func body(content: Content) -> some View {
        content.onChange(of: value, initial: true) { _, newValue in
            sheets.keep(keyPath, newValue)
        }
    }
}

// MARK: - KeptEntryNotice

/// Says why a sheet is back with its input filled in, and what is and isn't logged.
struct KeptEntryNotice: View {
    let draft: EntryDraft

    /// Nil for search text alone: there is no entry in it.
    static func text(for draft: EntryDraft) -> String? {
        if draft.edit != nil { return "Your changes are not saved yet. The original entry is still logged." }
        if draft.insulin != nil { return "Not logged yet. Log it only if you took this dose." }
        var withoutSearch = draft
        withoutSearch.foodSearch = ""
        return withoutSearch.isEmpty ? nil : "Not logged yet."
    }

    var body: some View {
        if let text = Self.text(for: draft) {
            notice(text)
        }
    }

    private func notice(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: DOSSpacing.xxs) {
            Text("KEPT FROM BEFORE THE LOW ALERT")
                .dosHeader(AmberTheme.amber)
            Text(text)
                .font(DOSTypography.caption)
                .foregroundStyle(AmberTheme.amber)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .dosCard(.toast, padding: DOSSpacing.sm)
        .padding(.horizontal, DOSSpacing.md)
        .padding(.vertical, DOSSpacing.xs)
        .background(AmberTheme.dosBlack)
        .accessibilityElement(children: .combine)
    }
}

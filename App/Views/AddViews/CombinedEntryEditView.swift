//
//  CombinedEntryEditView.swift
//  DOSBTS
//

import SwiftUI

struct CombinedEntryEditView: View {
    @EnvironmentObject var store: DirectStore
    @EnvironmentObject var sheets: SheetCoordinator
    @Environment(\.dismiss) private var dismiss

    let originalGroup: ConsolidatedMarkerGroup
    var kept: EditDraft?

    // Hydrated originals (id-preserved on save)
    @State private var originalMealEntry: MealEntry?
    @State private var originalInsulinDelivery: InsulinDelivery?

    // Editable shadow state
    @State private var stagedItems: [EditableFoodItem] = []
    @State private var carbsEdited: Bool = false
    @State private var description: String = ""
    @State private var time: Date = Date()
    @State private var endsTime: Date = Date()
    @State private var insulinType: InsulinType = .mealBolus
    @State private var units: Double? = nil
    @State private var expandedItemID: UUID? = nil
    @State private var showDiscardConfirm: Bool = false
    @State private var showDeleteConfirm: Bool = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    foodSection
                    Divider().background(AmberTheme.borderSubtle)
                    insulinSection
                    Divider().background(AmberTheme.borderSubtle)
                    timeSection
                    if originalMealEntry != nil || originalInsulinDelivery != nil {
                        Divider().background(AmberTheme.borderSubtle)
                        deleteSection
                    }
                }
            }
            .dosNavigationTitle(navTitle)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { cancel() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(!isSaveEnabled)
                }
            }
        }
        .onAppear {
            hydrateFromGroup()
            applyKept()
        }
        .keepsDraft(\.edit, isDirty ? draft : nil)
        .onChange(of: totalCarbs) { carbsEdited = true }
        .confirmationDialog(
            "Discard changes?",
            isPresented: $showDiscardConfirm,
            titleVisibility: .visible
        ) {
            Button("Discard", role: .destructive) { dismiss() }
            Button("Keep editing", role: .cancel) { }
        }
        .confirmationDialog(
            deleteConfirmTitle,
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button(deleteButtonLabel, role: .destructive) { performDelete() }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This cannot be undone.")
        }
    }

    private var navTitle: String {
        if originalMealEntry != nil && originalInsulinDelivery != nil { return "Meal + Insulin" }
        if originalMealEntry != nil { return "Meal" }
        if originalInsulinDelivery != nil { return "Insulin" }
        return "Edit"
    }

    // MARK: - Hydration

    private func hydrateFromGroup() {
        for marker in originalGroup.markers {
            switch marker.type {
            case .meal:
                if let m = store.state.mealEntryValues.first(where: { $0.id == marker.sourceID }) {
                    originalMealEntry = m
                    description = m.mealDescription
                    time = m.timestamp
                    // V1: single editable summary item. Multi-item hydration via analysisSessionId
                    // is a future enhancement (v2 plan flags this; banner shows count if >1 item).
                    stagedItems = [
                        EditableFoodItem(
                            id: UUID(),
                            name: m.mealDescription,
                            carbsG: m.carbsGrams ?? 0,
                            isExpanded: false,
                            baseServingG: nil,
                            currentAmountG: nil,
                            carbsPerG: nil
                        )
                    ]
                }
            case .bolus, .correction, .basal:
                if let i = store.state.insulinDeliveryValues.first(where: { $0.id == marker.sourceID }) {
                    originalInsulinDelivery = i
                    insulinType = i.type
                    units = i.units
                    if originalMealEntry == nil {
                        // No meal anchor: use insulin's start as the shared time
                        time = i.starts
                    }
                    endsTime = i.ends
                }
            case .exercise:
                break  // not editable here
            }
        }
    }

    private var draft: EditDraft {
        EditDraft(
            items: stagedItems, carbsEdited: carbsEdited, description: description,
            time: time, ends: endsTime, insulinType: insulinType, units: units
        )
    }

    private func applyKept() {
        guard let kept else { return }
        stagedItems = kept.items
        carbsEdited = kept.carbsEdited
        description = kept.description
        time = kept.time
        endsTime = kept.ends
        insulinType = kept.insulinType
        units = kept.units
    }

    // MARK: - Carbs

    private var totalCarbs: Double {
        stagedItems.reduce(0) { $0 + $1.carbsG }
    }

    /// The editor shows carbs that were never logged as 0. Unless the carbs were
    /// changed, that 0 is not an answer and must not be saved as one.
    static func savedCarbs(original: Double?, total: Double, edited: Bool) -> Double? {
        original == nil && total == 0 && !edited ? nil : total
    }

    /// Emptying a meal deletes it. One that had no name and no carbs to begin with
    /// was not emptied: the user changed something else, like its time.
    static func isCleared(_ original: MealEntry, description: String, total: Double) -> Bool {
        let hadContent = !original.mealDescription.isEmpty || (original.carbsGrams ?? 0) > 0
        return hadContent && description.isEmpty && total == 0
    }

    // MARK: - isDirty / isSaveEnabled

    private var isDirty: Bool {
        var dirty = false
        if let m = originalMealEntry {
            if m.mealDescription != description { dirty = true }
            if abs(m.timestamp.timeIntervalSince(time)) > 1 { dirty = true }
            if m.carbsGrams != Self.savedCarbs(original: m.carbsGrams, total: totalCarbs, edited: carbsEdited) { dirty = true }
        }
        if let i = originalInsulinDelivery {
            if i.units != (units ?? 0) { dirty = true }
            if i.type != insulinType { dirty = true }
            if abs(i.starts.timeIntervalSince(time)) > 1 { dirty = true }
            if insulinType == .basal, abs(i.ends.timeIntervalSince(savedEnd)) > 1 { dirty = true }
        }
        return dirty
    }

    /// Save is enabled when dirty AND the resulting state isn't a half-cleared
    /// meal (empty description with carbs still set). Empty-description plus
    /// zero-carbs is the delete-via-empty path and is allowed.
    private var isSaveEnabled: Bool {
        guard isDirty else { return false }
        if originalMealEntry != nil {
            if description.isEmpty && totalCarbs > 0 { return false }
        }
        return true
    }

    // MARK: - Cancel/Save

    private func cancel() {
        if isDirty {
            showDiscardConfirm = true
        } else {
            dismiss()
        }
    }

    private func save() {
        sheets.entryLogged(in: ActiveSheet.combinedEntryEdit(originalGroup).id)
        // MEAL update — id-preserving constructor (no `let` mutation)
        if let original = originalMealEntry {
            // Delete-via-empty: cleared description AND all carbs zero/empty
            if Self.isCleared(original, description: description, total: totalCarbs) {
                store.dispatch(.deleteMealEntry(mealEntry: original))
            } else {
                // Persist `description` as-typed. Empty strings trim to empty in the
                // constructor; the Save button is gated by `isSaveEnabled` so users
                // can't reach this path with an empty description and non-zero carbs.
                let updated = MealEntry(
                    id: original.id,
                    timestamp: time,
                    mealDescription: description,
                    carbsGrams: Self.savedCarbs(original: original.carbsGrams, total: totalCarbs, edited: carbsEdited),
                    proteinGrams: original.proteinGrams,
                    fatGrams: original.fatGrams,
                    calories: original.calories,
                    fiberGrams: original.fiberGrams,
                    analysisSessionId: original.analysisSessionId,
                    isImported: original.isImported
                )
                store.dispatch(.updateMealEntry(mealEntry: updated))
            }
        }

        // INSULIN update — id-preserving constructor
        if let original = originalInsulinDelivery {
            // Delete-via-empty: nil or zero units
            if (units ?? 0) == 0 {
                store.dispatch(.deleteInsulinDelivery(insulinDelivery: original))
            } else if let u = units {
                let updated = InsulinDelivery(
                    id: original.id,
                    starts: time,
                    ends: insulinType == .basal ? savedEnd : time,
                    units: u,
                    type: insulinType
                )
                store.dispatch(.updateInsulinDelivery(insulinDelivery: updated))
            }
        }

        // No auto-create (v2): empty companion section is a no-op for that section.
        dismiss()
    }

    // MARK: - Sections

    @ViewBuilder
    private var foodSection: some View {
        if originalMealEntry != nil {
            VStack(alignment: .leading, spacing: DOSSpacing.sm) {
                HStack {
                    AppleIcon()
                        .frame(width: 16, height: 16)
                        .foregroundStyle(EventMarkerType.meal.color)
                    Text("FOOD").font(DOSTypography.caption).foregroundStyle(EventMarkerType.meal.color)
                    Spacer()
                    Text("\(stagedItems.count) item\(stagedItems.count == 1 ? "" : "s") · \(Int(totalCarbs.rounded()))g")
                        .font(DOSTypography.caption)
                        .foregroundStyle(AmberTheme.amber)
                }
                TextField("Description", text: $description)
                    .font(DOSTypography.body)
                    .padding(.horizontal, DOSSpacing.sm)
                    .padding(.vertical, 4)
                    .overlay(
                        Rectangle()
                            .stroke(AmberTheme.amberDark, lineWidth: 1)
                    )
                ForEach($stagedItems) { $item in
                    StagingPlateRowView(
                        item: $item,
                        onBarcodeRescan: { _ in },  // disabled in combined modal v1
                        isExpanded: expandedItemID == item.id,
                        onToggleExpand: {
                            withAnimation(AnimationTokens.easeStandard) {
                                expandedItemID = (expandedItemID == item.id) ? nil : item.id
                            }
                        }
                    )
                    .padding(.vertical, 2)
                }
                // Multi-item banner intentionally omitted in v1: the original
                // analysis item count isn't available from the aggregated
                // MealEntry alone, so we can't reliably distinguish single-item
                // from multi-item AI meals. Add this back when multi-item
                // hydration via analysisSessionId is implemented.
            }
            .padding(DOSSpacing.md)
        }
    }

    @ViewBuilder
    private var insulinSection: some View {
        if originalInsulinDelivery != nil {
            VStack(alignment: .leading, spacing: DOSSpacing.sm) {
                HStack {
                    Image(systemName: insulinType.markerType.icon).foregroundStyle(insulinType.markerType.color)
                    Text("INSULIN").font(DOSTypography.caption).foregroundStyle(insulinType.markerType.color)
                    Spacer()
                    if let u = units {
                        Text("\(insulinType.shortLabel) · \(String(format: "%.1f", u))U")
                            .font(DOSTypography.caption)
                            .foregroundStyle(AmberTheme.amber)
                    }
                }
                HStack(spacing: 4) {
                    ForEach(InsulinType.allCases, id: \.self) { t in
                        AmberChip(
                            label: t.shortLabel,
                            variant: .type,
                            tint: AmberTheme.amberLight,
                            isSelected: t == insulinType,
                            action: { insulinType = t }
                        )
                    }
                }
                StepperField(
                    title: "Units",
                    value: $units,
                    step: 0.5,
                    range: 0...50
                )
            }
            .padding(DOSSpacing.md)
        }
    }

    /// A basal dose keeps its length when its start moves.
    private var movingTime: Binding<Date> {
        Binding(get: { time }, set: { newTime in
            endsTime.addTimeInterval(newTime.timeIntervalSince(time))
            time = newTime
        })
    }

    private var savedEnd: Date { max(endsTime, time) }

    private var timeSection: some View {
        VStack(alignment: .leading, spacing: DOSSpacing.sm) {
            HStack {
                Image(systemName: "clock").foregroundStyle(AmberTheme.amber)
                Text("TIME (shared)")
                    .font(DOSTypography.caption)
                    .foregroundStyle(AmberTheme.amber)
                Spacer()
                DatePicker("", selection: movingTime, displayedComponents: [.date, .hourAndMinute])
                    .labelsHidden()
            }
            if originalInsulinDelivery != nil, insulinType == .basal {
                HStack {
                    Image(systemName: "clock.badge.checkmark").foregroundStyle(AmberTheme.amberDark)
                    Text("ENDS").font(DOSTypography.caption).foregroundStyle(AmberTheme.amber)
                    Spacer()
                    DatePicker("", selection: $endsTime, in: time..., displayedComponents: [.date, .hourAndMinute])
                        .labelsHidden()
                }
            }
        }
        .padding(DOSSpacing.md)
    }

    private var deleteSection: some View {
        Button(role: .destructive) {
            showDeleteConfirm = true
        } label: {
            HStack(spacing: DOSSpacing.sm) {
                Image(systemName: "trash")
                Text(deleteButtonLabel)
                    .font(DOSTypography.body)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, DOSSpacing.sm)
            .foregroundStyle(AmberTheme.cgaRed)
        }
        .padding(DOSSpacing.md)
        .accessibilityLabel(deleteButtonLabel)
    }

    private var deleteButtonLabel: String {
        if originalMealEntry != nil && originalInsulinDelivery != nil {
            return "Delete Both"
        } else if originalMealEntry != nil {
            return "Delete Meal"
        } else {
            return "Delete Insulin"
        }
    }

    private var deleteConfirmTitle: String {
        "\(deleteButtonLabel)?"
    }

    private func performDelete() {
        sheets.entryLogged(in: ActiveSheet.combinedEntryEdit(originalGroup).id)
        if let m = originalMealEntry {
            store.dispatch(.deleteMealEntry(mealEntry: m))
        }
        if let i = originalInsulinDelivery {
            store.dispatch(.deleteInsulinDelivery(insulinDelivery: i))
        }
        dismiss()
    }
}

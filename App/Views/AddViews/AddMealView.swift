//
//  AddMealView.swift
//  DOSBTSApp
//

import SwiftUI

struct AddMealView: View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var sheets: SheetCoordinator

    @FocusState private var descriptionFocus: Bool

    @State var timestamp: Date = .init()
    @State var mealDescription: String = ""
    @State var carbsGrams: Double?

    var addCallback: (_ timestamp: Date, _ mealDescription: String, _ carbsGrams: Double?) -> Void
    var deleteCallback: (() -> Void)? = nil

    private var draft: ManualMealDraft? {
        guard !mealDescription.isEmpty || carbsGrams != nil else { return nil }
        return ManualMealDraft(timestamp: timestamp, description: mealDescription, carbsGrams: carbsGrams)
    }

    var body: some View {
        // No inner navigation container: this view is pushed onto the caller's
        // NavigationStack (UnifiedFoodEntryView). A nested NavigationView or
        // NavigationStack fails to render its bar there, dropping the Add/Cancel
        // toolbar items. Attach title + toolbar to the Form so the parent stack
        // hosts them — mirrors BarcodeScannerView.
        Form {
            Section(content: {
                    HStack {
                        Text("Description")

                        TextField("", text: $mealDescription)
                            .textFieldStyle(.automatic)
                            .focused($descriptionFocus)
                            .multilineTextAlignment(.trailing)
                    }

                    HStack {
                        Text("Carbs (g)")

                        DecimalField(value: $carbsGrams)
                            .textFieldStyle(.automatic)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }

                    HStack {
                        DatePicker(
                            "Time",
                            selection: $timestamp,
                            displayedComponents: [.date, .hourAndMinute]
                        )
                    }
            }, footer: {
                Text("Log meals to see them as markers on your glucose chart.")
                    .font(DOSTypography.caption)
                    .foregroundStyle(AmberTheme.amber)
            })
            .listRowBackground(AmberTheme.dosBlack)
            .listRowSeparatorTint(AmberTheme.borderFaint)

            if let deleteCallback = deleteCallback {
                Section {
                    Button("Delete Meal", role: .destructive) {
                        deleteCallback()
                        dismiss()
                    }
                    .foregroundStyle(AmberTheme.cgaRed)
                    .frame(maxWidth: .infinity, alignment: .center)
                }
                .listRowBackground(AmberTheme.dosBlack)
                .listRowSeparatorTint(AmberTheme.borderFaint)
            }
        }
        .scrollContentBackground(.hidden)
        .background(AmberTheme.dosBlack.ignoresSafeArea())
        .dosNavigationTitle("Meal")
        // Pushed onto the caller's NavigationStack: suppress the system back
        // button so the explicit Cancel is the sole leading control (Cancel | Meal | Add).
        // interactiveDismissDisabled blocks the Log Meal sheet's swipe-down so a
        // half-typed meal isn't silently discarded — Cancel/Add are the way out.
        .navigationBarBackButtonHidden(true)
        .interactiveDismissDisabled()
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("Add") {
                    let trimmed = mealDescription.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return }
                    let clampedDescription = String(trimmed.prefix(200))
                    let clampedCarbs = carbsGrams.flatMap { $0 >= 0 && $0 <= 1000 ? $0 : nil }
                    addCallback(timestamp, clampedDescription, clampedCarbs)
                    dismiss()
                }
            }
            ToolbarItem(placement: .navigationBarLeading) {
                Button("Cancel", role: .cancel) {
                    dismiss()
                }
            }
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now()) {
                self.descriptionFocus = true
            }
        }
        .keepsDraft(\.manualMeal, draft)
        .onDisappear { sheets.keep(\.manualMeal, nil) }
    }
}

struct AddMealView_Previews: PreviewProvider {
    static var previews: some View {
        Button("Modal always shown") {}
            .sheet(isPresented: .constant(true)) {
                NavigationStack {
                    AddMealView { _, _, _ in
                    }
                    .environmentObject(SheetCoordinator())
                }
            }
    }
}

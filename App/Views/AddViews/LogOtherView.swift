//
//  LogOtherView.swift
//  DOSBTS
//

import SwiftUI

/// What the + beside INSULIN and MEAL offers.
struct LogOtherView: View {
    @EnvironmentObject var store: DirectStore
    @EnvironmentObject var sheets: SheetCoordinator

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Log something else")
                    .dosHeader(AmberTheme.amber)
                    .padding(DOSSpacing.md)

                // While a low is treated, food goes through MEAL, which counts it as treatment.
                row("Meal from a photo", store.state.treatmentCycleActive ? "Not while treating a low: use MEAL" : "Straight to the camera", symbol: "camera") {
                    // ContentView answers the request with Log Meal, as it does for Siri.
                    store.dispatch(.setFoodEntryRequest(request: FoodEntryRequest(kind: .photo)))
                }
                .disabled(store.state.treatmentCycleActive)
                .opacity(store.state.treatmentCycleActive ? 0.5 : 1)
                if DirectConfig.bloodGlucoseInput, store.state.showBloodGlucoseInput {
                    row("Blood glucose", "From a finger-prick", symbol: "drop") {
                        sheets.dismissThenPresent(.bloodGlucose)
                    }
                }
                row("Note", "Sick, stressed, sluggish, other", symbol: "square.and.pencil") {
                    sheets.dismissThenPresent(.journalNote)
                }
            }
            .padding(.top, DOSSpacing.sm)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(AmberTheme.dosBlack)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    private func row(_ title: String, _ detail: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: DOSSpacing.md) {
                Image(systemName: symbol)
                    .font(DOSTypography.bodyLarge)
                    .frame(width: 32)
                    .accessibilityHidden(true)
                DOSSettingLabel(title: title, detail: detail)
                Spacer(minLength: 0)
            }
            .foregroundStyle(AmberTheme.amber)
            .padding(.horizontal, DOSSpacing.md)
            .frame(minHeight: 64)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) {
            Rectangle().fill(AmberTheme.borderFaint).frame(height: 1)
        }
    }
}

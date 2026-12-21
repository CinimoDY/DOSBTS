//
//  InsulinSettingsView.swift
//  DOSBTS
//

import SwiftUI

// MARK: - InsulinSettingsView

struct InsulinSettingsView: View {
    // MARK: Internal

    @EnvironmentObject var store: DirectStore

    /// When the chosen insulin works hardest and how long it lasts, as the IOB model counts it.
    private func peakSummary(_ preset: InsulinPreset) -> String {
        let peak = Int(preset.model.peakActivityTime / 60)
        return "Works hardest after \(peak) min, gone after \(preset.diaMinutes / 60) h."
    }

    var body: some View {
        Section(
            content: {
                DOSMenuRow(title: "Insulin type", selection: selectedBolusInsulinPreset, valueText: store.state.bolusInsulinPreset.description, detail: peakSummary(store.state.bolusInsulinPreset)) {
                    ForEach(InsulinPreset.allCases, id: \.rawValue) { preset in
                        Text(preset.description)
                    }
                }
            },
            header: {
                Label("Bolus insulin", systemImage: "syringe").dosHeader()
            },
            footer: {
                Text("Duration of Insulin Action — how long insulin remains active after injection. Changes apply to all active insulin.")
                    .font(DOSTypography.caption)
            }
        )

        Section(
            content: {
                DOSStepper(
                    title: "Lasts",
                    valueText: formatDuration(store.state.basalDIAMinutes),
                    onDecrement: { selectedBasalDIAMinutes.wrappedValue = max(120, store.state.basalDIAMinutes - 30) },
                    onIncrement: { selectedBasalDIAMinutes.wrappedValue = min(1440, store.state.basalDIAMinutes + 30) }
                )
            },
            header: {
                Label("Basal duration", systemImage: "clock").dosHeader()
            },
            footer: {
                Text("For long-acting basal (Lantus/Tresiba), set to the manufacturer-specified duration.")
                    .font(DOSTypography.caption)
            }
        )

        Section(
            content: {
                Toggle("Split bolus and basal IOB", isOn: selectedShowSplitIOB)
                    .toggleStyle(.dos)
            },
            header: {
                Label("Display", systemImage: "eye").dosHeader()
            }
        )

        Section(
            content: {
                NavigationLink {
                    RatioLabView()
                } label: {
                    Text("Ratio Lab")
                        .font(DOSTypography.body)
                }
                if let icr = store.state.confirmedICR {
                    Text("REF \(RatioEstimator.icrLabel(icr))")
                        .font(DOSTypography.caption)
                        .foregroundStyle(AmberTheme.amberSoft)
                }
            },
            header: {
                Label("Ratios", systemImage: "function").dosHeader()
            },
            footer: {
                Text("Estimate your insulin-to-carb ratio and correction factor from your own logged data. Reference only.")
                    .font(DOSTypography.caption)
            }
        )
    }

    // MARK: Private

    private var selectedBolusInsulinPreset: Binding<String> {
        Binding(
            get: { store.state.bolusInsulinPreset.rawValue },
            set: {
                if let preset = InsulinPreset(rawValue: $0) {
                    store.dispatch(.setBolusInsulinPreset(preset: preset))
                }
            }
        )
    }

    private var selectedBasalDIAMinutes: Binding<Int> {
        Binding(
            get: { store.state.basalDIAMinutes },
            set: { store.dispatch(.setBasalDIAMinutes(minutes: $0)) }
        )
    }

    private var selectedShowSplitIOB: Binding<Bool> {
        Binding(
            get: { store.state.showSplitIOB },
            set: { store.dispatch(.setShowSplitIOB(enabled: $0)) }
        )
    }

    private func formatDuration(_ minutes: Int) -> String {
        let hours = minutes / 60
        let mins = minutes % 60
        return "\(hours)h \(String(format: "%02d", mins))m"
    }
}

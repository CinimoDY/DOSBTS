//
//  GlucoseDisplayCategoryView.swift
//  DOSBTS
//

import SwiftUI

// MARK: - GlucoseDisplayCategoryView

/// Settings hub category: glucose unit and output options, chart/screen
/// display preferences, and sensor calibration.
struct GlucoseDisplayCategoryView: View {
    var body: some View {
        List {
            Group {
                GlucoseSettingsView()
                DisplaySettingsSection()
                ClinicReportSection()
                CalibrationSettingsView()
            }
            .listRowBackground(AmberTheme.dosBlack)
            .listRowSeparatorTint(AmberTheme.borderFaint)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(AmberTheme.dosBlack)
        .dosNavigationTitle("Glucose & Display")
        .toolbarBackground(AmberTheme.dosBlack, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
    }
}

// MARK: - ClinicReportSection

/// Entry point to the clinic-visit report export (DMNC-1304).
private struct ClinicReportSection: View {
    var body: some View {
        Section(
            content: {
                NavigationLink {
                    ClinicReportView()
                } label: {
                    Text("Clinic Report")
                        .font(DOSTypography.body)
                }
            },
            header: {
                Label("Reports", systemImage: "doc.text").dosHeader()
            },
            footer: {
                Text("Generate a clinician-ready PDF or CSV summary over 14 / 30 / 90 days. Reference only.")
                    .font(DOSTypography.caption)
            }
        )
    }
}

// MARK: - DisplaySettingsSection

/// Display preferences migrated from the dissolved AdditionalSettingsView.
private struct DisplaySettingsSection: View {
    @EnvironmentObject var store: DirectStore

    var body: some View {
        Section(
            content: {
                if DirectConfig.showSmoothedGlucose {
                    Toggle("Show smoothed glucose", isOn: showSmoothedGlucose).toggleStyle(.dos)
                }

                VStack(alignment: .leading, spacing: DOSSpacing.xxs) {
                    Toggle("CRT monitor effect", isOn: showScanlines).toggleStyle(.dos)
                    Text("Scanlines and a soft edge vignette, tuned for long reading.")
                        .font(DOSTypography.caption)
                        .foregroundStyle(AmberTheme.amber)
                }
                .padding(.vertical, 4)

                VStack(alignment: .leading, spacing: DOSSpacing.xxs) {
                    Toggle("Keep screen awake", isOn: preventScreenLock).toggleStyle(.dos)
                    Text("Prevents the device from auto-locking while monitoring. Resets automatically when the app is backgrounded.")
                        .font(DOSTypography.caption)
                        .foregroundStyle(AmberTheme.amber)
                }
                .padding(.vertical, 4)

                VStack(alignment: .leading, spacing: DOSSpacing.xxs) {
                    Text("Insulin markers")
                    HStack(spacing: DOSSpacing.xxs) {
                        ForEach(MarkerLanePosition.allCases) { position in
                            AmberChip(
                                label: position.displayLabel.uppercased(),
                                variant: .type,
                                isSelected: markerLanePosition.wrappedValue == position,
                                action: { markerLanePosition.wrappedValue = position }
                            )
                            .accessibilityAddTraits(markerLanePosition.wrappedValue == position ? .isSelected : [])
                        }
                    }
                    .buttonStyle(.plain)
                    Text("Where the insulin boxes sit. Meals are always under the chart.")
                        .font(DOSTypography.caption)
                        .foregroundStyle(AmberTheme.amber)
                }
                .padding(.vertical, 4)

                VStack(alignment: .leading, spacing: DOSSpacing.xxs) {
                    Toggle("Show usual range", isOn: showUsualRange).toggleStyle(.dos)
                    Text("Shades where your glucose usually sits at that time of day on the Overview chart: the middle half of your readings from the last \(UsualRangeEvidence.lookbackDays) days. Hours with fewer than \(UsualRangeEvidence.minDays) days of readings stay unshaded. It looks back. It is not a forecast or dosing advice.")
                        .font(DOSTypography.caption)
                        .foregroundStyle(AmberTheme.amber)
                    if store.state.usualRange?.usableHours.isEmpty == true {
                        Text("Not enough readings yet, so nothing is shaded.")
                            .font(DOSTypography.caption)
                            .foregroundStyle(AmberTheme.amberSoft)
                    }
                }
                .padding(.vertical, 4)

                VStack(alignment: .leading, spacing: DOSSpacing.xxs) {
                    Toggle("Chart Lab", isOn: showChartLab).toggleStyle(.dos)
                    Text("Adds a LAB: NIGHT tab on the Overview: one night from 20:00 to 10:00, with sleep, heart rate and insulin. Experimental. Not dosing advice.")
                        .font(DOSTypography.caption)
                        .foregroundStyle(AmberTheme.amber)
                }
                .padding(.vertical, 4)
            },
            header: {
                Label("Display", systemImage: "display").dosHeader()
            }
        )
    }

    private var showSmoothedGlucose: Binding<Bool> {
        Binding(
            get: { store.state.showSmoothedGlucose },
            set: { store.dispatch(.setShowSmoothedGlucose(enabled: $0)) }
        )
    }

    private var showScanlines: Binding<Bool> {
        Binding(
            get: { store.state.showScanlines },
            set: { store.dispatch(.setShowScanlines(enabled: $0)) }
        )
    }

    private var preventScreenLock: Binding<Bool> {
        Binding(
            get: { store.state.preventScreenLock },
            set: { store.dispatch(.setPreventScreenLock(enabled: $0)) }
        )
    }

    private var markerLanePosition: Binding<MarkerLanePosition> {
        Binding(
            get: { store.state.markerLanePosition },
            set: { store.dispatch(.setMarkerLanePosition(position: $0)) }
        )
    }

    private var showUsualRange: Binding<Bool> {
        Binding(
            get: { store.state.showUsualRange },
            set: { store.dispatch(.setShowUsualRange(enabled: $0)) }
        )
    }

    private var showChartLab: Binding<Bool> {
        Binding(
            get: { store.state.showChartLab },
            set: { store.dispatch(.setShowChartLab(enabled: $0)) }
        )
    }
}

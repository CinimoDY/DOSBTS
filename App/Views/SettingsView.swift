//
//  SettingsView.swift
//  DOSBTS
//

import SwiftUI

/// Top-level settings hub: the sensor, and five category rows, each pushing a
/// focused sub-screen. Alarms have their own tab. Section views live in the category containers under
/// App/Views/Settings/.
struct SettingsView: View {
    @EnvironmentObject var store: DirectStore

    var body: some View {
        // GlucoseFramedTab owns the NavigationStack; passing the root view
        // directly lets the bottom-bar safeAreaInset propagate to pushed
        // category screens as well as this root.
        GlucoseFramedTab {
            // The rows share the height there is, so the hub fills the screen on every
            // iPhone. Where even that is too little, it scrolls.
            GeometryReader { geometry in
            ScrollView {
            VStack(spacing: 0) {
                NavigationLink {
                    categoryView(for: .sensor)
                } label: {
                    SensorCard()
                }
                .buttonStyle(.plain)
                .padding(DOSSpacing.md)

                // Destinations route through categoryView(for:) — the single
                // source of truth shared with the deep-link navigationDestination
                // below, so the two paths can never drift (DMNC-1147 review).
                Group {
                    NavigationLink {
                        categoryView(for: .glucose)
                    } label: {
                        SettingsHubRow(
                            icon: "cross.case",
                            title: "Glucose & Display",
                            subtitle: "Unit, read aloud, chart and screen options, calibration"
                        )
                    }

                    NavigationLink {
                        categoryView(for: .insulin)
                    } label: {
                        SettingsHubRow(
                            icon: "syringe",
                            title: "Insulin",
                            subtitle: "Bolus preset, basal duration, IOB display"
                        )
                    }

                    NavigationLink {
                        categoryView(for: .sensor)
                    } label: {
                        SettingsHubRow(
                            icon: "sensor.tag.radiowaves.forward.fill",
                            title: "Sensor & Connection",
                            subtitle: "Sensor details, transmitter, retrieval interval"
                        )
                    }

                    NavigationLink {
                        categoryView(for: .integrations)
                    } label: {
                        SettingsHubRow(
                            icon: "antenna.radiowaves.left.and.right",
                            title: "Integrations",
                            subtitle: "Nightscout, Apple Health & Calendar, AI features"
                        )
                    }

                    NavigationLink {
                        categoryView(for: .about)
                    } label: {
                        SettingsHubRow(
                            icon: "info.circle",
                            title: "System & About",
                            subtitle: "Digest reminder, data export, version, debug"
                        )
                    }
                }
                .buttonStyle(.plain)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(AmberTheme.borderFaint)
                        .frame(height: 1)
                        .padding(.leading, DOSSpacing.md)
                }
            }
            .frame(minHeight: geometry.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            }
            .background(AmberTheme.dosBlack)
            .dosNavigationTitle("Settings")
            .toolbarBackground(AmberTheme.dosBlack, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            // Programmatic push for changelog deep links (DMNC-1147, KTD6).
            // Coexists with the closure NavigationLinks above (which handle
            // ordinary user taps); this only fires when a deep link sets the
            // category. SwiftUI nils the binding on back-nav, clearing the
            // transient state so a relaunch never re-pushes (KTD6).
            .navigationDestination(item: settingsCategoryBinding) { category in
                categoryView(for: category)
            }
        }
    }

    private var settingsCategoryBinding: Binding<SettingsCategory?> {
        Binding(
            get: { store.state.selectedSettingsCategory },
            set: { store.dispatch(.setSettingsCategory(category: $0)) }
        )
    }

    @ViewBuilder
    private func categoryView(for category: SettingsCategory) -> some View {
        switch category {
        case .glucose: GlucoseDisplayCategoryView()
        case .insulin: InsulinCategoryView()
        case .sensor: SensorConnectionCategoryView()
        case .integrations: SettingsConnectionsView()
        case .about: SystemAboutCategoryView()
        }
    }
}

// MARK: - SensorCard

/// How long the sensor still lasts, one block per day.
private struct SensorCard: View {
    @EnvironmentObject var store: DirectStore

    var body: some View {
        VStack(alignment: .leading, spacing: DOSSpacing.sm) {
            HStack {
                Text("Sensor").dosHeader()
                Spacer()
                Text(verbatim: store.state.connectionState.localizedDescription)
                    .font(DOSTypography.caption)
                    .foregroundStyle(store.state.connectionState == .connected ? AmberTheme.cgaGreen : AmberTheme.amberSoft)
            }
            if let sensor = store.state.sensor {
                Text(verbatim: "\(sensor.remainingLifetime.inTimeCompact) left")
                    .font(DOSTypography.bodyLarge)
                    .foregroundStyle(AmberTheme.amber)
                let days = SensorDays(sensor)
                HStack(spacing: 3) {
                    ForEach(0 ..< days.total, id: \.self) { day in
                        Rectangle()
                            .fill(day < days.used ? AmberTheme.borderFaint : AmberTheme.amber)
                            .frame(height: 10)
                    }
                }
                .accessibilityHidden(true)
            } else {
                Text("No sensor")
                    .font(DOSTypography.bodyLarge)
                    .foregroundStyle(AmberTheme.amber)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .dosCard(.panel)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Whole days of a sensor's life; a day counts as used once it is over.
struct SensorDays: Equatable {
    let total: Int
    let used: Int

    init(_ sensor: Sensor) {
        let day = 24 * 60
        total = max(1, (sensor.lifetime + day - 1) / day)
        used = min(total, total - (sensor.remainingLifetime + day - 1) / day)
    }
}

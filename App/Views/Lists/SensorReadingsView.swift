//
//  SensorReadingsView.swift
//  DOSBTS
//

import SwiftUI

/// Every single sensor reading of the day shown in the Log.
struct SensorReadingsView: View {
    @EnvironmentObject var store: DirectStore
    @EnvironmentObject var loggedEntryToast: LoggedEntryToastController

    /// Swiped away, but still in the store until the next load.
    @State private var deletedIDs: Set<UUID> = []

    var body: some View {
        List {
            Section {
                LogDayPager()
                    .listRowBackground(AmberTheme.dosBlack)

                if readings.isEmpty {
                    Text("No readings")
                        .font(DOSTypography.bodySmall)
                        .foregroundStyle(AmberTheme.amberSoft)
                        .listRowBackground(AmberTheme.dosBlack)
                }

                ForEach(readings) { reading in
                    row(reading)
                        .listRowBackground(AmberTheme.dosBlack)
                }
            }
            .listRowSeparatorTint(AmberTheme.borderFaint)

            if DirectConfig.glucoseErrors {
                sensorErrors
            }
        }
        .dosLogList()
        .dosNavigationTitle("Sensor readings")
        .onAppear { deletedIDs = [] }
        .onChange(of: store.state.selectedDate) { deletedIDs = [] }
        .onChange(of: store.state.sensorGlucoseValues) { _, values in
            deletedIDs.formIntersection(values.map(\.id))
        }
    }

    private var readings: [SensorGlucose] {
        store.state.sensorGlucoseValues.reversed().filter { !deletedIDs.contains($0.id) }
    }

    private func row(_ reading: SensorGlucose) -> some View {
        let value = shownValue(reading)
        return HStack {
            Text(verbatim: reading.timestamp.toLocalDateTime())
                .foregroundStyle(AmberTheme.amberSoft)
            Spacer()
            Text(verbatim: value.asGlucose(glucoseUnit: store.state.glucoseUnit, withUnit: true))
                .foregroundStyle(AmberTheme.glucoseColor(forValue: value, low: store.state.alarmLow, high: store.state.alarmHigh))
        }
        .font(DOSTypography.bodySmall)
        .monospacedDigit()
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                deletedIDs.insert(reading.id)
                store.dispatch(.deleteSensorGlucose(glucose: reading))
                loggedEntryToast.show(.deletedSensorGlucose(reading))
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    private func shownValue(_ reading: SensorGlucose) -> Int {
        guard DirectConfig.showSmoothedGlucose, reading.timestamp < store.state.smoothThreshold,
              let smooth = reading.smoothGlucoseValue?.toInteger()
        else { return reading.glucoseValue }
        return smooth
    }

    private var sensorErrors: some View {
        Section {
            ForEach(store.state.sensorErrorValues.reversed()) { sensorError in
                HStack(alignment: .top) {
                    Text(verbatim: sensorError.timestamp.toLocalDateTime())
                    Spacer()
                    Text(verbatim: sensorError.error.description)
                        .multilineTextAlignment(.trailing)
                }
                .font(DOSTypography.bodySmall)
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) {
                        store.dispatch(.deleteSensorError(error: sensorError))
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }
        } header: {
            Text("Sensor error values").dosHeader()
        }
        .listRowBackground(AmberTheme.dosBlack)
    }
}

//
//  SensorConnectorSettings.swift
//  DOSBTS
//

import SwiftUI

// MARK: - SensorConnectorSettings

struct SensorConnectorSettingsView: View {
    // MARK: Internal

    @EnvironmentObject var store: DirectStore

    var body: some View {
        if store.state.connectionInfos.count > 1 {
            Section(
                content: {
                    DOSMenuRow(title: "Transmitter", selection: selectedConnectionID, valueText: store.state.connectionInfos.first { $0.id == store.state.selectedConnectionID }?.name ?? "") {
                        ForEach(store.state.connectionInfos, id: \.id) { info in
                            Text(info.name)
                                .lineLimit(1)
                        }
                    }

                    DOSMenuRow(title: "Retrieval interval", selection: selectedSensorInterval, valueText: store.state.sensorInterval == 1 ? "every minute" : "every \(store.state.sensorInterval) min", detail: "How often a new reading is kept. Alarms check each one.") {
                        ForEach(intervals, id: \.self) { interval in
                            if interval == 1 {
                                Text("every minute")
                                    .lineLimit(1)
                            } else {
                                Text("every \(interval.description) minutes")
                                    .lineLimit(1)
                            }
                        }
                    }
                },
                header: {
                    Label("Sensor connection", systemImage: "rectangle.connected.to.line.below").dosHeader()
                }
            )
        }
    }

    // MARK: Private

    private let intervals: [Int] = [1, 2, 5, 15]

    private var selectedConnectionID: Binding<String> {
        Binding(
            get: { store.state.selectedConnectionID ?? "" },
            set: { store.dispatch(.selectConnectionID(id: $0)) }
        )
    }

    private var selectedSensorInterval: Binding<Int> {
        Binding(
            get: { store.state.sensorInterval },
            set: { store.dispatch(.setSensorInterval(interval: $0)) }
        )
    }
}

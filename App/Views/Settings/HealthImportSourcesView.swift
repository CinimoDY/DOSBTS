//
//  HealthImportSourcesView.swift
//  DOSBTS
//

import HealthKit
import SwiftUI

struct HealthImportSourcesView: View {
    @EnvironmentObject var store: DirectStore
    @State private var availableSources: [String] = []
    @State private var isLoading = true

    var body: some View {
        List {
            if isLoading {
                HStack {
                    FiguresLoadingView.inline
                    Text("Loading sources...")
                        .foregroundStyle(AmberTheme.amber)
                }
            } else if availableSources.isEmpty {
                Text("No source apps found in Apple Health.")
                    .foregroundStyle(AmberTheme.amber)
            } else {
                Section(
                    content: {
                        ForEach(availableSources, id: \.self) { source in
                            Toggle(source, isOn: sourceBinding(for: source))
                                .toggleStyle(SwitchToggleStyle(tint: AmberTheme.amber))
                        }
                    },
                    header: {
                        Text("Toggle which apps to import from").dosHeader()
                    }
                )
            }
        }
        .dosNavigationTitle("Source Apps")
        .onAppear {
            loadSources()
        }
    }

    private func sourceBinding(for source: String) -> Binding<Bool> {
        Binding(
            get: {
                !store.state.healthImportExcludedSources.contains(source)
            },
            set: { enabled in
                var excluded = store.state.healthImportExcludedSources
                if enabled {
                    excluded.removeAll { $0 == source }
                } else {
                    excluded.append(source)
                }
                store.dispatch(.setHealthImportExcludedSources(excludedSources: excluded))
            }
        )
    }

    private func loadSources() {
        guard HKHealthStore.isHealthDataAvailable() else {
            isLoading = false
            return
        }

        let ownBundleID = Bundle.main.bundleIdentifier ?? ""
        // Workouts are imported and excluded by source too.
        let types: [HKSampleType] = [HKQuantityType(.dietaryCarbohydrates), HKObjectType.workoutType()]

        Task {
            // An app already turned off stays listed, so it can be turned on again.
            var names = Set(store.state.healthImportExcludedSources)
            for type in types {
                names.formUnion(await Self.sourceNames(for: type, excluding: ownBundleID))
            }
            availableSources = names.sorted()
            isLoading = false
        }
    }

    private static func sourceNames(for type: HKSampleType, excluding ownBundleID: String) async -> [String] {
        await withCheckedContinuation { continuation in
            let query = HKSourceQuery(sampleType: type, samplePredicate: nil) { _, sources, _ in
                continuation.resume(returning: (sources ?? []).filter { $0.bundleIdentifier != ownBundleID }.map(\.name))
            }
            HKHealthStore().execute(query)
        }
    }
}

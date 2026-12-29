//
//  ListView.swift
//  DOSBTS
//

import SwiftUI

// MARK: - ListsView

/// The Log: everything logged, one list per day, newest first.
struct ListsView: View {
    @EnvironmentObject var store: DirectStore
    @EnvironmentObject var sheets: SheetCoordinator
    @EnvironmentObject var addedHighlighter: AddedEntryHighlighter
    @EnvironmentObject var loggedEntryToast: LoggedEntryToastController

    @State private var showingMigrationHint: Bool = false
    @State private var filter: DayLogFilter = .all
    /// Swiped away, but still in the store until the next load.
    @State private var deletedIDs: Set<UUID> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // GlucoseFramedTab owns the NavigationStack; passing the root List
        // directly lets the bottom-bar safeAreaInset propagate to pushed
        // detail screens as well as this root.
        GlucoseFramedTab {
            List {
                Section {
                    LogDayPager()
                    filterRow
                }
                .listRowBackground(AmberTheme.dosBlack)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 0, leading: DOSSpacing.md, bottom: 0, trailing: DOSSpacing.md))

                ForEach(days) { day in
                    section(day)
                }

                reportsSection
            }
            .dosLogList()
            // A newly logged entry slides into its place instead of popping in.
            .animation(
                AnimationTokens.adapted(animation: AnimationTokens.easeReveal, reduceMotion: reduceMotion),
                value: days.flatMap { $0.entries.map(\.id) }
            )
            .dosNavigationTitle("Log")
            .toolbar {
                if showsBloodGlucose {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button {
                            // Routes through the app's single presentation
                            // root — a local .sheet here was a second root
                            // (sibling-sheet collision class, R8a).
                            sheets.present(.bloodGlucose)
                        } label: {
                            Image(systemName: "plus")
                                .accessibilityLabel("Add blood glucose")
                        }
                    }
                    .sharedBackgroundVisibility(.hidden)
                }

                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        sheets.present(.journalNote)
                    } label: {
                        Image(systemName: "square.and.pencil")
                            .accessibilityLabel("Add note")
                    }
                }
                .sharedBackgroundVisibility(.hidden)
            }
            .alert("Blood glucose moved", isPresented: $showingMigrationHint) {
                Button("Got it") {
                    store.dispatch(.setHasSeenBGRelocationHint(seen: true))
                }
            } message: {
                Text("BG entry is now in the Log tab. Tap the + button above to log a new reading.")
            }
            .onChange(of: store.state.selectedDate) { deletedIDs = [] }
            .onChange(of: showsInsulin) { _, showsInsulin in
                if !showsInsulin, filter == .insulin { filter = .all }
            }
            .onAppear {
                // A delete that failed must not hide its entry for good.
                deletedIDs = []
                if !store.state.hasSeenBGRelocationHint && showsBloodGlucose {
                    showingMigrationHint = true
                }
            }
            // Once the reload has dropped a deleted entry, forget its id: UNDO brings the
            // entry back with the same one.
            .onChange(of: entries.map(\.id)) { _, ids in
                deletedIDs.formIntersection(ids)
            }
        }
    }

    // MARK: - Entries

    private var showsInsulin: Bool {
        DirectConfig.showInsulinInput && store.state.showInsulinInput
    }

    private var showsBloodGlucose: Bool {
        DirectConfig.bloodGlucoseInput && store.state.showBloodGlucoseInput
    }

    private var entries: [DayLogEntry] {
        var entries = store.state.mealEntryValues.map(DayLogEntry.meal)
            + store.state.journalNoteValues.map(DayLogEntry.note)
            + store.state.exerciseEntryValues.map(DayLogEntry.exercise)
        if showsInsulin { entries += store.state.insulinDeliveryValues.map(DayLogEntry.insulin) }
        if showsBloodGlucose { entries += store.state.bloodGlucoseValues.map(DayLogEntry.bloodGlucose) }
        return entries
    }

    private var days: [DayLog] {
        DayLog.build(
            entries.filter { !deletedIDs.contains($0.id) },
            filter: filter,
            selectedDate: store.state.selectedDate
        )
    }

    private var filterRow: some View {
        // Text only, like the chart's labels: the list starts higher.
        HStack(spacing: DOSSpacing.md) {
            ForEach(DayLogFilter.allCases.filter { $0 != .insulin || showsInsulin }, id: \.self) { option in
                let isSelected = filter == option
                Button { filter = option } label: {
                    Text(verbatim: option.label)
                        .font(DOSTypography.mono(size: 13, weight: isSelected ? .bold : .medium))
                        .foregroundStyle(isSelected ? AmberTheme.amber : AmberTheme.amberSoft)
                        .padding(.bottom, 3)
                        .overlay(alignment: .bottom) {
                            Rectangle()
                                .fill(isSelected ? AmberTheme.amber : .clear)
                                .frame(height: 2)
                        }
                        .frame(minHeight: 36)
                        .contentShape(Rectangle())
                }
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Day

    private func section(_ day: DayLog) -> some View {
        Section {
            if day.entries.isEmpty {
                Text(verbatim: filter.emptyText)
                    .font(DOSTypography.bodySmall)
                    .foregroundStyle(AmberTheme.amberSoft)
                    .listRowBackground(AmberTheme.dosBlack)
            }
            ForEach(day.entries) { entry in
                row(entry)
                    .dosAddedHighlight(addedHighlighter.highlightedID == entry.id)
                    .listRowSeparatorTint(AmberTheme.borderFaint)
                    .listRowInsets(EdgeInsets(top: 0, leading: DOSSpacing.md, bottom: 0, trailing: DOSSpacing.md))
            }
        } header: {
            HStack {
                Text(verbatim: title(day)).dosHeader(AmberTheme.amber)
                Spacer()
                if let totals = day.totals {
                    // Not through dosHeader: it would turn "148g" into "148G".
                    Text(verbatim: totals)
                        .font(DOSTypography.caption)
                        .textCase(nil)
                        .foregroundStyle(AmberTheme.amber)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func title(_ day: DayLog) -> String {
        let calendar = Calendar.current
        let name = calendar.isDateInToday(day.date) ? "Today"
            : calendar.isDateInYesterday(day.date) ? "Yesterday"
            : day.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        return day.since.map { "\(name) · since \($0.toLocalTime())" } ?? name
    }

    @ViewBuilder
    private func row(_ entry: DayLogEntry) -> some View {
        switch entry {
        case .meal(let meal):
            MealItemRow(
                meal: meal,
                variant: .list,
                onLogAgain: { logAgain(meal) },
                onAddToFavorite: {
                    store.dispatch(.addFavoriteFoodValues(favoriteFoodValues: [FavoriteFood.from(mealEntry: meal)]))
                },
                onDelete: {
                    deletedIDs.insert(meal.id)
                    store.dispatch(.deleteMealEntry(mealEntry: meal))
                }
            )

        case .insulin(let delivery):
            let type = delivery.type.markerType
            Button {
                sheets.present(.combinedEntryEdit(markerGroup(for: delivery)))
            } label: {
                DayLogRow(
                    time: delivery.starts,
                    title: delivery.type.localizedDescription,
                    detail: delivery.type == .basal ? "until \(delivery.ends.toLocalDateTime())" : nil,
                    value: "\(delivery.units.asInsulin())U"
                ) {
                    EventIcon(type, size: 13).foregroundStyle(type.color)
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint("Edit")
            .modifier(SwipeToDelete {
                deletedIDs.insert(delivery.id)
                store.dispatch(.deleteInsulinDelivery(insulinDelivery: delivery))
                loggedEntryToast.show(.deletedInsulin(delivery))
            })

        case .note(let note):
            DayLogRow(
                time: note.timestamp,
                title: note.text,
                titleLines: 2,
                value: note.tag?.localizedDescription ?? "",
                valueColor: AmberTheme.amberSoft,
                symbol: "square.and.pencil",
                symbolColor: AmberTheme.amberSoft
            )
            .modifier(SwipeToDelete {
                deletedIDs.insert(note.id)
                store.dispatch(.deleteJournalNote(journalNote: note))
            })

        case .bloodGlucose(let glucose):
            DayLogRow(
                time: glucose.timestamp,
                title: "Blood glucose",
                value: glucose.glucoseValue.asGlucose(glucoseUnit: store.state.glucoseUnit, withUnit: true),
                valueColor: store.state.isAlarm(glucoseValue: glucose.glucoseValue) == .none ? AmberTheme.amber : AmberTheme.cgaRed,
                symbol: "drop",
                symbolColor: AmberTheme.cgaRed
            )
            .modifier(SwipeToDelete {
                deletedIDs.insert(glucose.id)
                store.dispatch(.deleteBloodGlucose(glucose: glucose))
                loggedEntryToast.show(.deletedBloodGlucose(glucose))
            })

        case .exercise(let exercise):
            // From Apple Health, so it is only shown here.
            DayLogRow(
                time: exercise.startTime,
                title: exercise.activityType,
                value: "\(Int(exercise.durationMinutes)) min",
                symbol: EventMarkerType.exercise.icon,
                symbolColor: EventMarkerType.exercise.color
            )
        }
    }

    private func logAgain(_ meal: MealEntry) {
        let newEntry = FavoriteFood.from(mealEntry: meal).toMealEntry()
        store.dispatch(.addMealEntry(mealEntryValues: [newEntry]))
        addedHighlighter.flash(newEntry.id)
    }

    /// Wraps an insulin delivery in a single-marker ConsolidatedMarkerGroup
    /// so it can be opened in CombinedEntryEditView.
    private func markerGroup(for delivery: InsulinDelivery) -> ConsolidatedMarkerGroup {
        let id = "insulin-\(delivery.id.uuidString)"
        let marker = EventMarker(
            id: id,
            time: delivery.starts,
            type: delivery.type.markerType,
            label: delivery.units.asInsulin(),
            rawValue: delivery.units,
            sourceID: delivery.id
        )
        return ConsolidatedMarkerGroup(id: id, time: delivery.starts, markers: [marker])
    }

    // MARK: - Reports

    private var reportsSection: some View {
        Section {
            reportLink("Food Impact", icon: "chart.bar.doc.horizontal") { FoodImpactView() }
            reportLink("Hypo Recap", icon: "cross.case") { HypoRecapView() }
            if DirectConfig.glucoseStatistics {
                reportLink("Statistics", icon: "lightbulb") {
                    List {
                        StatisticsView()
                            .listRowBackground(AmberTheme.dosBlack)
                    }
                    .dosLogList()
                    .dosNavigationTitle("Statistics")
                }
            }
            reportLink("Sensor readings", icon: "sensor.tag.radiowaves.forward") { SensorReadingsView() }
        } header: {
            Text("Reports").dosHeader()
        }
        .listRowBackground(AmberTheme.dosBlack)
        .listRowSeparatorTint(AmberTheme.borderFaint)
    }

    private func reportLink(_ title: LocalizedStringKey, icon: String, @ViewBuilder destination: () -> some View) -> some View {
        NavigationLink(destination: destination) {
            Label(title, systemImage: icon)
                .font(DOSTypography.body)
        }
    }
}

// MARK: - Day pager

/// The day shown in the Log and on the chart.
struct LogDayPager: View {
    @EnvironmentObject var store: DirectStore

    var body: some View {
        HStack(spacing: 0) {
            DayStepButton(direction: .back)
            Button {
                store.dispatch(.setSelectedDate(selectedDate: nil))
            } label: {
                HStack(spacing: DOSSpacing.sm) {
                    if let selectedDate = store.state.selectedDate {
                        Text(verbatim: selectedDate.toLocalDate())
                            .foregroundStyle(AmberTheme.amber)
                        Text("SHOW TODAY")
                            .foregroundStyle(AmberTheme.amberSoft)
                    } else {
                        Text("LAST \(DirectConfig.lastChartHours) HOURS")
                            .foregroundStyle(AmberTheme.amber)
                    }
                }
                .font(DOSTypography.caption)
                .frame(maxWidth: .infinity, minHeight: 36)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(store.state.selectedDate == nil)
            DayStepButton(direction: .forward)
        }
    }
}

// MARK: - Helpers

private struct SwipeToDelete: ViewModifier {
    let delete: () -> Void

    func body(content: Content) -> some View {
        content.swipeActions(edge: .trailing) {
            Button(role: .destructive, action: delete) {
                Label("Delete", systemImage: "trash")
            }
        }
    }
}

extension View {
    /// Black, without the grey bands of a system list.
    func dosLogList() -> some View {
        listStyle(.grouped)
            .listSectionSpacing(.compact)
            .contentMargins(.top, 0, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .background(AmberTheme.dosBlack)
    }
}

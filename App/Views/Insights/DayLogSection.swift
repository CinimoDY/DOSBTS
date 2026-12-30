//
//  DayLogSection.swift
//  DOSBTS
//

import SwiftUI

// MARK: - DayLogSection

/// Everything logged on one day, newest first. Belongs in a `List`, whose owner keeps
/// the filter and the swiped rows: rows scrolled away lose their own state.
struct DayLogSection: View {
    @EnvironmentObject var store: DirectStore
    @EnvironmentObject var sheets: SheetCoordinator
    @EnvironmentObject var addedHighlighter: AddedEntryHighlighter
    @EnvironmentObject var loggedEntryToast: LoggedEntryToastController

    @Binding var filter: DayLogFilter
    /// Swiped away, but still in the store until the next load.
    @Binding var deletedIDs: Set<UUID>

    // MARK: - Entries

    static func entries(in state: DirectState) -> [DayLogEntry] {
        var entries = state.mealEntryValues.map(DayLogEntry.meal)
            + state.journalNoteValues.map(DayLogEntry.note)
            + state.exerciseEntryValues.map(DayLogEntry.exercise)
        if showsInsulin(in: state) { entries += state.insulinDeliveryValues.map(DayLogEntry.insulin) }
        if DirectConfig.bloodGlucoseInput, state.showBloodGlucoseInput { entries += state.bloodGlucoseValues.map(DayLogEntry.bloodGlucose) }
        return entries
    }

    static func showsInsulin(in state: DirectState) -> Bool {
        DirectConfig.showInsulinInput && state.showInsulinInput
    }

    private var day: DayLog {
        DayLog.build(
            Self.entries(in: store.state).filter { !deletedIDs.contains($0.id) },
            filter: filter,
            selectedDate: store.state.selectedDate
        )
    }

    private var filterRow: some View {
        // Text only, like the chart's labels: the list starts higher.
        HStack(spacing: DOSSpacing.md) {
            ForEach(DayLogFilter.allCases.filter { $0 != .insulin || Self.showsInsulin(in: store.state) }, id: \.self) { option in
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
            Button { sheets.present(.journalNote) } label: {
                Text("+ NOTE")
                    .font(DOSTypography.mono(size: 13, weight: .semibold))
                    .foregroundStyle(AmberTheme.amber)
                    .frame(minHeight: 36)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Add note")
        }
        .buttonStyle(.plain)
    }

    // MARK: - Day

    var body: some View {
        let day = day
        return Section {
            filterRow
                .listRowBackground(AmberTheme.dosBlack)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 0, leading: DOSSpacing.md, bottom: 0, trailing: DOSSpacing.md))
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
                Text("Everything that day").dosHeader(AmberTheme.amber)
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

    @ViewBuilder
    private func row(_ entry: DayLogEntry) -> some View {
        switch entry {
        case .meal(let meal):
            MealItemRow(
                meal: meal,
                variant: .list,
                onOpen: { sheets.present(.entryGroupReadOverlay(markerGroup(for: meal))) },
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
                valueColor: AmberTheme.glucoseColor(forValue: glucose.glucoseValue, low: store.state.alarmLow, high: store.state.alarmHigh),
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

    /// The meal alone, for its card.
    private func markerGroup(for meal: MealEntry) -> ConsolidatedMarkerGroup {
        let id = "meal-\(meal.id.uuidString)"
        let marker = EventMarker(id: id, time: meal.timestamp, type: .meal, label: "", rawValue: meal.carbsGrams ?? 0, sourceID: meal.id)
        return ConsolidatedMarkerGroup(id: id, time: meal.timestamp, markers: [marker])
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
}

// MARK: - Day pager

/// The day shown in Insights and on the chart.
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
                        Text(verbatim: selectedDate.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)).uppercased())
                            .foregroundStyle(AmberTheme.amber)
                        Text("SHOW TODAY")
                            .foregroundStyle(AmberTheme.amberSoft)
                    } else {
                        Text("TODAY")
                            .foregroundStyle(AmberTheme.amber)
                    }
                }
                .font(DOSTypography.caption)
                .frame(maxWidth: .infinity, minHeight: 36)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // Not .disabled: that would dim the day it names.
            .allowsHitTesting(store.state.selectedDate != nil)
            .accessibilityRemoveTraits(store.state.selectedDate == nil ? .isButton : [])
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

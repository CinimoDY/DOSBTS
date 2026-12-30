//
//  AlarmsView.swift
//  DOSBTS
//

import SwiftUI

// MARK: - AlarmsView

/// The limits in force and what wakes you, with the finer settings one tap away.
struct AlarmsView: View {
    var body: some View {
        GlucoseFramedTab {
            List {
                Group {
                    Section {
                        NavigationLink {
                            AlarmSettingsPage(title: "Limits and volume", part: .limits)
                        } label: {
                            AlarmProfileCards()
                        }
                        .accessibilityHint("Opens limits, volume and night times")
                        AlarmSnoozeControl()
                    }
                    .listRowSeparator(.hidden)

                    AlarmSettingsView(part: .wakes)

                    Section {
                        NavigationLink {
                            AlarmSettingsPage(title: "Limits and volume", part: .limits)
                        } label: {
                            DOSSettingLabel(title: "Limits and volume", detail: "For day and night, and when the night starts")
                        }
                        NavigationLink {
                            AlarmSettingsPage(title: "More", part: .more)
                        } label: {
                            DOSSettingLabel(title: "More", detail: "Treatment recheck, missed bolus, celebrations, Bellman")
                        }
                    }
                }
                .listRowBackground(AmberTheme.dosBlack)
                .listRowSeparatorTint(AmberTheme.borderFaint)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(AmberTheme.dosBlack)
            .dosNavigationTitle("Alarms")
            .toolbarBackground(AmberTheme.dosBlack, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
        }
    }
}

// MARK: - AlarmSettingsPage

private struct AlarmSettingsPage: View {
    let title: String
    let part: AlarmSettingsView.Part

    var body: some View {
        List {
            Group {
                AlarmSettingsView(part: part)
                if part == .more {
                    BellmanSettingsView()
                }
            }
            .listRowBackground(AmberTheme.dosBlack)
            .listRowSeparatorTint(AmberTheme.borderFaint)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(AmberTheme.dosBlack)
        .dosNavigationTitle(title)
        .toolbarBackground(AmberTheme.dosBlack, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
    }
}

// MARK: - AlarmProfileCards

private struct AlarmProfileCards: View {
    @EnvironmentObject var store: DirectStore

    var body: some View {
        // The profile switches by the clock, with nothing else changing.
        TimelineView(.periodic(from: .now, by: 60)) { _ in
            let state = store.state
            let nightStart = clock(state.nightStartHour, state.nightStartMinute)
            let nightEnd = clock(state.nightEndHour, state.nightEndMinute)
            let hasNight = nightStart != nightEnd
            HStack(spacing: DOSSpacing.sm) {
                card("Day", hasNight ? "\(nightEnd)–\(nightStart)" : "all day", low: state.dayAlarmLow, high: state.dayAlarmHigh, isActive: state.activeAlarmProfile == .day)
                card("Night", hasNight ? "\(nightStart)–\(nightEnd)" : "off", low: state.nightAlarmLow, high: state.nightAlarmHigh, isActive: state.activeAlarmProfile == .night)
            }
        }
        .padding(.vertical, DOSSpacing.xs)
    }

    private func card(_ name: String, _ hours: String, low: Int, high: Int, isActive: Bool) -> some View {
        VStack(alignment: .leading, spacing: DOSSpacing.xxs) {
            Text(verbatim: isActive ? "\(name) · now" : name)
                .dosHeader(isActive ? AmberTheme.amber : AmberTheme.amberSoft)
            Text(verbatim: hours)
                .font(DOSTypography.caption)
                .foregroundStyle(AmberTheme.amberSoft)
            limit("LOW", low, color: AmberTheme.cgaRed)
            limit("HIGH", high, color: AmberTheme.amber)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .dosCard(.panel, stroke: isActive ? AmberTheme.amber : nil)
        .accessibilityElement(children: .combine)
    }

    private func limit(_ label: String, _ value: Int, color: Color) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(verbatim: label)
                .font(DOSTypography.caption)
                .foregroundStyle(color)
            Spacer(minLength: 0)
            Text(verbatim: value.asGlucose(glucoseUnit: store.state.glucoseUnit))
                .font(DOSTypography.numeral)
                .foregroundStyle(AmberTheme.amber)
        }
    }

    private func clock(_ hour: Int, _ minute: Int) -> String {
        String(format: "%02d:%02d", hour, minute)
    }
}

// MARK: - AlarmSnoozeControl

private struct AlarmSnoozeControl: View {
    @EnvironmentObject var store: DirectStore

    var body: some View {
        // The state drops an ended snooze only with its next action, a reading for example.
        TimelineView(.periodic(from: .now, by: 30)) { _ in
            VStack(alignment: .leading, spacing: DOSSpacing.xs) {
                if let until = store.state.alarmSnoozeUntil, until > Date() {
                    Text(verbatim: "\(snoozed) until \(until.toLocalTime())")
                        .font(DOSTypography.body)
                    HStack(spacing: DOSSpacing.sm) {
                        button("+30 MIN", label: "Snooze 30 minutes longer") { snooze(from: until) }
                        button("END", label: "End snooze") { store.dispatch(.setAlarmSnoozeUntil(untilDate: nil)) }
                    }
                } else {
                    button("SNOOZE 30 MIN", label: "Snooze low and high alarms for 30 minutes") { snooze(from: Date()) }
                }
                Text("Very low, trending low and loss of signal still alarm.")
                    .font(DOSTypography.caption)
                    .foregroundStyle(AmberTheme.amberSoft)
            }
        }
        .padding(.vertical, DOSSpacing.xs)
    }

    /// Snoozing a ringing alarm silences only its kind.
    private var snoozed: String {
        switch store.state.alarmSnoozeKind {
        case .lowAlarm: return "Low snoozed"
        case .highAlarm: return "High snoozed"
        default: return "Low and high snoozed"
        }
    }

    private func snooze(from date: Date) {
        store.dispatch(.setAlarmSnoozeUntil(untilDate: date.toRounded(on: 1, .minute).addingTimeInterval(30 * 60)))
    }

    private func button(_ title: String, label: String, action: @escaping () -> Void) -> some View {
        Button {
            DirectNotifications.shared.hapticFeedback()
            action()
        } label: {
            Text(verbatim: title)
                .frame(maxWidth: .infinity, minHeight: 28)
        }
        .buttonStyle(DOSButtonStyle(variant: .ghost))
        .accessibilityLabel(label)
    }
}

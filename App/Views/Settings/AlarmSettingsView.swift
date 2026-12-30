//
//  AlarmSettingsView.swift
//  DOSBTS
//

import SwiftUI

// MARK: - AlarmSettingsView

struct AlarmSettingsView: View {
    // MARK: Internal

    enum Part {
        /// Limits, volume and the hours of the night.
        case limits
        /// What sounds, and how.
        case wakes
        case more
    }

    @EnvironmentObject var store: DirectStore
    let part: Part

    var body: some View {
        switch part {
        case .limits:
            daySection
            nightSection
            sleepScheduleSection
        case .wakes:
            wakesSection
        case .more:
            moreSection
        }
    }

    // MARK: Private

    /// The profile whose alarm sound plays as a preview.
    @State private var previewing: AlarmProfile?

    /// Buttons only: a bar here is too easy to move by accident while scrolling.
    private func limitStepper(_ title: String, value: Int, range: ClosedRange<Int>, onChange: @escaping (Int) -> Void) -> some View {
        DOSStepper(
            title: LocalizedString(title),
            valueText: value.asGlucose(glucoseUnit: store.state.glucoseUnit, withUnit: true),
            onDecrement: { if value > range.lowerBound { onChange(max(value - 5, range.lowerBound)) } },
            onIncrement: { if value < range.upperBound { onChange(min(value + 5, range.upperBound)) } }
        )
    }

    private func previewButton(_ profile: AlarmProfile, volume: Float) -> some View {
        Button {
            if previewing == profile {
                stopPreview()
            } else {
                previewing = profile
                DirectNotifications.shared.testSound(sound: .alarm, volume: volume)
            }
        } label: {
            Label(previewing == profile ? "STOP" : "PLAY ALARM", systemImage: previewing == profile ? "stop.fill" : "play.fill")
                .font(DOSTypography.button)
                .foregroundStyle(AmberTheme.amber)
                .frame(maxWidth: .infinity, minHeight: 44)
                .overlay(Rectangle().stroke(AmberTheme.amberDark, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .task(id: previewing) {
            guard previewing == profile else { return }
            // The sound starts a moment after the tap, once the mute check is done.
            try? await Task.sleep(for: .seconds(1))
            while !Task.isCancelled, DirectNotifications.shared.isPlaying() {
                try? await Task.sleep(for: .milliseconds(250))
            }
            if !Task.isCancelled { previewing = nil }
        }
        .onDisappear {
            if previewing == profile { stopPreview() }
        }
    }

    private func stopPreview() {
        DirectNotifications.shared.stopTestSound()
        previewing = nil
    }

    @ViewBuilder
    private var daySection: some View {
        Section(
            content: {
                limitStepper("Lower limit", value: store.state.dayAlarmLow, range: 40 ... max(40, store.state.dayAlarmHigh)) {
                    store.dispatch(.setDayAlarmLow(value: $0))
                }

                limitStepper("Upper limit", value: store.state.dayAlarmHigh, range: min(store.state.dayAlarmLow, 500) ... 500) {
                    store.dispatch(.setDayAlarmHigh(value: $0))
                }

                VStack(alignment: .leading) {
                    HStack {
                        Text("Volume")
                        Spacer()
                        Text((store.state.dayAlarmVolume * 100).asPercent())
                    }
                    DOSSlider(value: dayAlarmVolume.asDouble, label: "Day volume")
                    previewButton(.day, volume: store.state.dayAlarmVolume)
                }
            },
            header: { Label("Day profile", systemImage: "sun.max").dosHeader() }
        )
    }

    @ViewBuilder
    private var nightSection: some View {
        Section(
            content: {
                limitStepper("Lower limit", value: store.state.nightAlarmLow, range: 40 ... max(40, store.state.nightAlarmHigh)) {
                    store.dispatch(.setNightAlarmLow(value: $0))
                }

                if store.state.nightAlarmLow < store.state.dayAlarmLow {
                    let delta = store.state.dayAlarmLow - store.state.nightAlarmLow
                    Text("Lows will need to drop \(delta.asGlucose(glucoseUnit: store.state.glucoseUnit, withUnit: true)) further before alarming at night. Less margin to react if you're asleep.")
                        .font(DOSTypography.caption)
                        .foregroundStyle(AmberTheme.amber)
                }

                limitStepper("Upper limit", value: store.state.nightAlarmHigh, range: min(store.state.nightAlarmLow, 500) ... 500) {
                    store.dispatch(.setNightAlarmHigh(value: $0))
                }

                if store.state.nightAlarmHigh > store.state.dayAlarmHigh {
                    let delta = store.state.nightAlarmHigh - store.state.dayAlarmHigh
                    Text("Highs will need to rise \(delta.asGlucose(glucoseUnit: store.state.glucoseUnit, withUnit: true)) further before alarming at night.")
                        .font(DOSTypography.caption)
                        .foregroundStyle(AmberTheme.amber)
                }

                // Catch absurdly tight night ranges: night high so close to (or below) the
                // day low that nearly every reading would fire a high alarm at night.
                // Threshold of dayAlarmLow + 30 mg/dL captures the dangerous case while
                // tolerating reasonable conservative ranges (e.g., 100-130 over a 80-180 day).
                if store.state.nightAlarmHigh <= store.state.dayAlarmLow + 30 {
                    Text("Night high is unusually close to your low threshold — most readings will fire a high alarm at night.")
                        .font(DOSTypography.caption)
                        .foregroundStyle(AmberTheme.cgaRed)
                }

                VStack(alignment: .leading) {
                    HStack {
                        Text("Volume")
                        Spacer()
                        Text((store.state.nightAlarmVolume * 100).asPercent())
                    }
                    DOSSlider(value: nightAlarmVolume.asDouble, label: "Night volume")
                    previewButton(.night, volume: store.state.nightAlarmVolume)
                }
            },
            header: { Label("Night profile", systemImage: "moon.fill").dosHeader() }
        )
    }

    @ViewBuilder
    private var sleepScheduleSection: some View {
        Section(
            content: {
                DOSDateField(title: "Start", selection: nightStart, components: .hourAndMinute)
                DOSDateField(title: "End", selection: nightEnd, components: .hourAndMinute)

                if store.state.nightStartHour == store.state.nightEndHour
                    && store.state.nightStartMinute == store.state.nightEndMinute {
                    Text("Night profile inactive — start and end times are equal.")
                        .font(DOSTypography.caption)
                        .foregroundStyle(AmberTheme.amber)
                }
            },
            header: { Label("Sleep schedule", systemImage: "clock").dosHeader() }
        )
    }

    @ViewBuilder
    private var wakesSection: some View {
        Section(
            content: {
                DOSMenuRow(title: "Low", selection: selectedLowGlucoseAlarmSound, valueText: store.state.lowGlucoseAlarmSound.localizedDescription) {
                    ForEach(NotificationSound.allCases, id: \.rawValue) { info in
                        Text(info.localizedDescription)
                    }
                }

                DOSMenuRow(title: "High", selection: selectedHighGlucoseAlarmSound, valueText: store.state.highGlucoseAlarmSound.localizedDescription) {
                    ForEach(NotificationSound.allCases, id: \.rawValue) { info in
                        Text(info.localizedDescription)
                    }
                }

                DOSMenuRow(title: "Loss of signal", selection: selectedConnectionAlarmSound, valueText: store.state.connectionAlarmSound.localizedDescription) {
                    ForEach(NotificationSound.allCases, id: \.rawValue) { info in
                        Text(info.localizedDescription)
                    }
                }

                DOSMenuRow(title: "Sensor ends", selection: selectedExpiringAlarmSound, valueText: store.state.expiringAlarmSound.localizedDescription) {
                    ForEach(NotificationSound.allCases, id: \.rawValue) { info in
                        Text(info.localizedDescription)
                    }
                }

                Text("Previews play at day volume.")
                    .font(DOSTypography.caption)
                    .foregroundStyle(AmberTheme.amber)

                Toggle(isOn: ignoreMute) {
                    DOSSettingLabel(title: "Ignore mute", detail: "Alarms sound even when your iPhone is set to silent. For loss of signal, iOS asks you to allow alarms.")
                }
                .toggleStyle(.dos)

                if LoudSignalLossAlarm.isWanted(store.state), LoudSignalLossAlarmService.isDenied, let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                    Link(destination: settingsURL) {
                        DOSSettingLabel(title: "Loss of signal is silent on mute", detail: "Alarms are not allowed for DOSBTS. Tap to open iPhone Settings and allow them.")
                    }
                }

                Toggle(isOn: showPredictiveLowAlarm) {
                    DOSSettingLabel(title: "Trending low", detail: "Warns before glucose is predicted to drop below your low threshold.")
                }
                .toggleStyle(.dos)
            },
            header: { Label("What wakes you", systemImage: "alarm").dosHeader() },
            footer: {
                let margin = criticalLowBreakthroughMargin.asGlucose(glucoseUnit: store.state.glucoseUnit, withUnit: true)
                Text("Snooze: a reading more than \(margin) below your low threshold still alarms, every 5 minutes.")
                    .font(DOSTypography.caption)
            }
        )
    }

    private var moreSection: some View {
        Section {
            DOSMenuRow(title: "Treatment recheck", selection: selectedHypoTreatmentWaitMinutes, valueText: "\(store.state.hypoTreatmentWaitMinutes) min", detail: "How long after you eat for a low the app checks again.") {
                ForEach([10, 15, 20, 25, 30], id: \.self) { minutes in
                    Text("\(minutes) min")
                }
            }

            Toggle(isOn: showMissedBolusNudge) {
                DOSSettingLabel(title: "Missed bolus nudge", detail: "Reminds you to log a bolus when a meal with carbs has none.")
            }
            .toggleStyle(.dos)

            Toggle(isOn: celebrationsEnabled) {
                DOSSettingLabel(title: "Celebrations", detail: "A toast and a sound after 2 hours with every reading in \(TightControlConfig.default.bandDescription(glucoseUnit: store.state.glucoseUnit)). Silent at night.")
            }
            .toggleStyle(.dos)
        }
    }

    // MARK: Bindings

    private var ignoreMute: Binding<Bool> {
        Binding(
            get: { store.state.ignoreMute },
            set: { store.dispatch(.setIgnoreMute(enabled: $0)) }
        )
    }

    private var dayAlarmVolume: Binding<Float> {
        Binding(
            get: { store.state.dayAlarmVolume },
            set: {
                store.dispatch(.setDayAlarmVolume(value: $0))
                if previewing == .day { DirectNotifications.shared.setVolume(volume: $0) }
            }
        )
    }

    private var nightAlarmVolume: Binding<Float> {
        Binding(
            get: { store.state.nightAlarmVolume },
            set: {
                store.dispatch(.setNightAlarmVolume(value: $0))
                if previewing == .night { DirectNotifications.shared.setVolume(volume: $0) }
            }
        )
    }

    private var nightStart: Binding<Date> {
        Binding(
            get: {
                var components = DateComponents()
                components.hour = store.state.nightStartHour
                components.minute = store.state.nightStartMinute
                return Calendar.current.date(from: components) ?? Date()
            },
            set: {
                let comps = Calendar.current.dateComponents([.hour, .minute], from: $0)
                store.dispatch(.setNightScheduleStart(hour: comps.hour ?? 22, minute: comps.minute ?? 0))
            }
        )
    }

    private var nightEnd: Binding<Date> {
        Binding(
            get: {
                var components = DateComponents()
                components.hour = store.state.nightEndHour
                components.minute = store.state.nightEndMinute
                return Calendar.current.date(from: components) ?? Date()
            },
            set: {
                let comps = Calendar.current.dateComponents([.hour, .minute], from: $0)
                store.dispatch(.setNightScheduleEnd(hour: comps.hour ?? 7, minute: comps.minute ?? 0))
            }
        )
    }

    private var showPredictiveLowAlarm: Binding<Bool> {
        Binding(
            get: { store.state.showPredictiveLowAlarm },
            set: { store.dispatch(.setShowPredictiveLowAlarm(enabled: $0)) }
        )
    }

    private var showMissedBolusNudge: Binding<Bool> {
        Binding(
            get: { store.state.showMissedBolusNudge },
            set: { store.dispatch(.setShowMissedBolusNudge(enabled: $0)) }
        )
    }

    private var celebrationsEnabled: Binding<Bool> {
        Binding(
            get: { store.state.showCelebrations },
            set: { store.dispatch(.setShowCelebrations(enabled: $0)) }
        )
    }

    private var selectedHypoTreatmentWaitMinutes: Binding<Int> {
        Binding(
            get: { store.state.hypoTreatmentWaitMinutes },
            set: { store.dispatch(.setHypoTreatmentWaitMinutes(minutes: $0)) }
        )
    }

    private var selectedLowGlucoseAlarmSound: Binding<String> {
        Binding(
            get: { store.state.lowGlucoseAlarmSound.rawValue },
            set: {
                let sound = NotificationSound(rawValue: $0)!

                store.dispatch(.setLowGlucoseAlarmSound(sound: sound))
                DirectNotifications.shared.testSound(sound: sound, volume: store.state.dayAlarmVolume)
            }
        )
    }

    private var selectedHighGlucoseAlarmSound: Binding<String> {
        Binding(
            get: { store.state.highGlucoseAlarmSound.rawValue },
            set: {
                let sound = NotificationSound(rawValue: $0)!

                store.dispatch(.setHighGlucoseAlarmSound(sound: sound))
                DirectNotifications.shared.testSound(sound: sound, volume: store.state.dayAlarmVolume)
            }
        )
    }

    private var selectedConnectionAlarmSound: Binding<String> {
        Binding(
            get: { store.state.connectionAlarmSound.rawValue },
            set: {
                let sound = NotificationSound(rawValue: $0)!

                store.dispatch(.setConnectionAlarmSound(sound: sound))
                DirectNotifications.shared.testSound(sound: sound, volume: store.state.dayAlarmVolume)
            }
        )
    }

    private var selectedExpiringAlarmSound: Binding<String> {
        Binding(
            get: { store.state.expiringAlarmSound.rawValue },
            set: {
                let sound = NotificationSound(rawValue: $0)!

                store.dispatch(.setExpiringAlarmSound(sound: sound))
                DirectNotifications.shared.testSound(sound: sound, volume: store.state.dayAlarmVolume)
            }
        )
    }
}

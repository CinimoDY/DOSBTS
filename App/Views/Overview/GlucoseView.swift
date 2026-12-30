//
//  GlucoseView.swift
//  DOSBTS
//

import SwiftUI

// MARK: - GlucoseView

struct GlucoseView: View {
    // MARK: Internal

    @EnvironmentObject var store: DirectStore
    @State private var lowPulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var iobResult = IOBResult(total: 0, mealSnackIOB: 0, correctionBasalIOB: 0)
    @State private var iobTimer: Timer?
    /// Moves with the timer, so a reading grows old on screen while nothing else changes.
    @State private var now = Date()
    @State private var showingConnectDialog = false

    var body: some View {
        // Everything in the header hangs off the same two edges: readings and
        // status lines from the left, insulin on board and buttons from the right.
        VStack(alignment: .leading, spacing: DOSSpacing.xs) {
            HStack(alignment: .lastTextBaseline, spacing: DOSSpacing.sm) {
                if let displayed {
                    reading(displayed)
                } else {
                    Text("No Data")
                        .font(DOSTypography.mono(size: 42, weight: .bold))
                        .foregroundStyle(AmberTheme.cgaRed)
                }

                Spacer(minLength: 0)

                if iobResult.total > 0 {
                    iobLabel
                }
            }

            if displayed != nil {
                statusLine
            }

            if store.state.preventScreenLock {
                screenLockRow
            }

            if let alarmSnoozeUntil = store.state.alarmSnoozeUntil {
                snoozeRow(until: alarmSnoozeUntil)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, DOSSpacing.md)
        .onChange(of: store.state.iobDeliveries) { refreshIOB() }
        .onChange(of: store.state.latestSensorGlucose?.timestamp) { refreshIOB() }
        .onChange(of: store.state.bolusInsulinPreset) { refreshIOB() }
        .onChange(of: store.state.basalDIAMinutes) { refreshIOB() }
        .confirmationDialog("Reconnect sensor?", isPresented: $showingConnectDialog, titleVisibility: .visible) {
            Button("Connect (BLE)") {
                DirectNotifications.shared.hapticFeedback()
                store.dispatch(.connectConnection)
            }
            Button("Scan Sensor (NFC)") {
                DirectNotifications.shared.hapticFeedback()
                store.dispatch(.pairConnection)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Connect: fast reconnect to the existing session. Scan: full NFC re-scan for a new or expired sensor.")
        }
        .onAppear {
            refreshIOB()
            iobTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
                now = Date()
                refreshIOB()
            }
        }
        .onDisappear {
            iobTimer?.invalidate()
            iobTimer = nil
        }
    }

    // MARK: Private

    private var displayed: DisplayedGlucose? {
        store.state.displayedGlucose(now: max(now, Date()))
    }

    private var warning: String? {
        if let sensor = store.state.sensor, sensor.state != .ready {
            return sensor.state.localizedDescription
        }

        if store.state.connectionState != .connected {
            return store.state.connectionState.localizedDescription
        }

        return nil
    }

    /// Shared with GlucoseStatusBar (KTD-4) — hero and bar never disagree
    /// on stale salience.
    private var staleness: GlucoseStaleness {
        guard let glucose = displayed else { return .fresh }
        return GlucoseStaleness.of(readingTimestamp: glucose.timestamp, now: max(now, Date()))
    }

    @ViewBuilder
    private func reading(_ glucose: DisplayedGlucose) -> some View {
        let color = AmberTheme.glucoseColor(forValue: glucose.glucoseValue, low: store.state.alarmLow, high: store.state.alarmHigh)

        if !glucose.isAboveRange {
            Text(verbatim: glucose.glucoseValue.asGlucose(glucoseUnit: store.state.glucoseUnit))
                .font(DOSTypography.glucoseHero)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                // A new reading rolls the digits; Reduce Motion just swaps them.
                .contentTransition(reduceMotion ? .identity : .numericText(value: Double(glucose.glucoseValue)))
                .animation(AnimationTokens.adapted(animation: AnimationTokens.snappy, reduceMotion: reduceMotion), value: glucose.glucoseValue)
                .foregroundStyle(color)
                .dosGlowLarge(color: color)
                .opacity(isDangerouslyLow ? (lowPulse ? 0.4 : 1.0) : 1.0)
                .animation(isDangerouslyLow ? AnimationTokens.pulse : .default, value: lowPulse)
                .onChange(of: isDangerouslyLow, initial: true) { _, isLow in lowPulse = isLow }
                .glucoseFlight(.value, at: .overview)

            VStack(alignment: .leading, spacing: 0) {
                if case .sensor(let reading) = glucose {
                    Text(verbatim: reading.trend.description)
                        .foregroundStyle(color)
                        .font(DOSTypography.mono(size: 26, weight: .bold))
                        .glucoseFlight(.trend, at: .overview)
                    Text(verbatim: reading.minuteChange?.asMinuteChange(glucoseUnit: store.state.glucoseUnit) ?? "?")
                        .font(DOSTypography.caption)
                }
                Text(verbatim: store.state.glucoseUnit.localizedDescription)
                    .font(DOSTypography.caption)
                    .foregroundStyle(AmberTheme.amberSoft)
            }
            .fixedSize()
        } else {
            Text("HIGH")
                .font(DOSTypography.glucoseHero)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(AmberTheme.cgaRed)
                .dosGlowLarge(color: AmberTheme.cgaRed)
                .glucoseFlight(.value, at: .overview)
        }
    }

    private var manualTime: Date? {
        guard case .manual(let glucose) = displayed else { return nil }
        return glucose.timestamp
    }

    /// When a finger-prick was measured, reading age and connection problem. Absent
    /// while a sensor reading is fresh and connected.
    @ViewBuilder
    private var statusLine: some View {
        if manualTime != nil || staleness.minutesAgoLabel != nil || warning != nil {
            HStack(spacing: DOSSpacing.sm) {
                if let manualTime {
                    HStack(spacing: DOSSpacing.xs) {
                        Image(systemName: "drop")
                        // Beside its age the time explains itself, and the row stays on one line.
                        Text(verbatim: staleness == .fresh ? "MEASURED \(manualTime.toLocalTime())" : manualTime.toLocalTime())
                    }
                    .fixedSize()
                    .font(DOSTypography.caption)
                    .foregroundStyle(AmberTheme.amber)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Finger-prick, measured at \(manualTime.toLocalTime())")
                }

                if let staleLabel = staleness.minutesAgoLabel {
                    HStack(spacing: DOSSpacing.xs) {
                        Image(systemName: "exclamationmark.triangle.fill")
                        Text(verbatim: staleLabel)
                    }
                    .font(DOSTypography.caption)
                    .foregroundStyle(AmberTheme.stalenessColor(staleness))
                }

                if let warning {
                    Text(verbatim: warning)
                        .font(DOSTypography.bodySmall)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .background(AmberTheme.cgaRed)
                        .foregroundStyle(AmberTheme.dosBlack)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            DirectNotifications.shared.hapticFeedback()
                            showingConnectDialog = true
                        }
                        .accessibilityLabel("\(warning), tap to reconnect")
                        .accessibilityHint("Opens reconnect options")
                }
            }
        }
    }

    private var screenLockRow: some View {
        controlRow(icon: "lock.slash", text: "Screen lock off") {
            controlButton("TURN ON", accessibilityLabel: "Turn screen lock back on") {
                store.dispatch(.setPreventScreenLock(enabled: false))
            }
        }
    }

    private func snoozeRow(until alarmSnoozeUntil: Date) -> some View {
        controlRow(icon: "speaker.slash", text: "Snoozed until \(alarmSnoozeUntil.toLocalTime())") {
            controlButton("+30 MIN", accessibilityLabel: "Snooze 30 minutes longer") {
                let date = alarmSnoozeUntil.toRounded(on: 1, .minute)
                store.dispatch(.setAlarmSnoozeUntil(untilDate: Calendar.current.date(byAdding: .minute, value: 30, to: date)))
            }
            controlButton("END", accessibilityLabel: "End snooze") {
                store.dispatch(.setAlarmSnoozeUntil(untilDate: nil))
            }
        }
    }

    private func controlRow(icon: String, text: String, @ViewBuilder buttons: () -> some View) -> some View {
        HStack(spacing: DOSSpacing.sm) {
            Image(systemName: icon)
            Text(text)
            Spacer(minLength: 0)
            buttons()
        }
        .font(DOSTypography.caption)
        .disabled(store.state.latestSensorGlucose == nil)
    }

    private func controlButton(_ title: String, accessibilityLabel: String, action: @escaping () -> Void) -> some View {
        Button {
            DirectNotifications.shared.hapticFeedback()
            action()
        } label: {
            Text(title)
                .padding(.horizontal, DOSSpacing.xs)
                .frame(minHeight: 28)
                .overlay(Rectangle().stroke(AmberTheme.amberDark, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }

    private var iobLabel: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text("IOB")
                .font(DOSTypography.label)
                .tracking(0.6)
                .foregroundStyle(AmberTheme.amber)

            if store.state.showSplitIOB && (iobResult.mealSnackIOB > 0 || iobResult.correctionBasalIOB > 0) {
                iobValue(iobResult.mealSnackIOB, name: "BOLUS", color: AmberTheme.iobBolus)
                iobValue(iobResult.correctionBasalIOB, name: "BASAL", color: AmberTheme.iobBasal)
            } else {
                iobValue(iobResult.total, name: nil, color: AmberTheme.iobBolus)
            }
        }
        .fixedSize()
    }

    private func iobValue(_ value: Double, name: String?, color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: DOSSpacing.xxs) {
            if let name {
                Text(name)
                    .font(DOSTypography.mono(size: 9, weight: .medium))
                    .tracking(0.4)
                    .foregroundStyle(color.opacity(0.7))
            }
            Text(formatIOB(value))
                .font(DOSTypography.mono(size: 14, weight: .semibold))
                .foregroundStyle(color)
        }
    }

    private func formatIOB(_ value: Double) -> String {
        String(format: "%.1fU", value)
    }

    private func refreshIOB() {
        let bolusModel = store.state.bolusInsulinPreset.model
        let basalModel = ExponentialInsulinModel.basal(diaMinutes: store.state.basalDIAMinutes)
        iobResult = computeIOB(
            deliveries: store.state.iobDeliveries,
            bolusModel: bolusModel,
            basalModel: basalModel
        )
    }

    private var isDangerouslyLow: Bool {
        guard let glucose = displayed else { return false }
        return glucose.glucoseValue < store.state.alarmLow
    }
}

//
//  TreatmentModalView.swift
//  DOSBTS
//

import SwiftUI

struct TreatmentModalView: View {
    @EnvironmentObject var store: DirectStore
    @Environment(\.dismiss) var dismiss

    let alarmFiredAt: Date
    /// Carries the picked "taken at" time, nil when none was picked.
    let onMoreTapped: (Date?) -> Void

    @State private var overrideTimestamp: Date = .init()
    @State private var showTimePicker = false
    /// Stays true after Confirm closes the picker, so the picked time is used.
    @State private var hasPickedTime = false

    private var defaultFavorite: FavoriteFood? {
        store.state.favoriteFoodValues
            .filter(\.isHypoTreatment)
            .sorted(by: { $0.sortOrder < $1.sortOrder })
            .first
    }

    private var timeSinceAlarm: TimeInterval {
        Date().timeIntervalSince(alarmFiredAt)
    }

    private var needsTimestampNudge: Bool {
        timeSinceAlarm > 5 * 60 // >5 minutes
    }

    private var takenAt: Date {
        Self.takenAt(picked: overrideTimestamp, now: Date())
    }

    /// Nil unless the user picked a time in the nudge.
    private var pickedTakenAt: Date? {
        needsTimestampNudge && !isRecheckMode && hasPickedTime ? takenAt : nil
    }

    /// The wheel only sets hours and minutes, and its date can be stale when
    /// the prompt stays open across midnight. So take the latest such time up
    /// to now; yesterday only counts shortly after midnight, otherwise now.
    static func takenAt(picked: Date, now: Date) -> Date {
        let calendar = Calendar.current
        let time = calendar.dateComponents([.hour, .minute], from: picked)
        guard let latest = calendar.nextDate(after: now, matching: time, matchingPolicy: .nextTime, direction: .backward) else {
            return now
        }
        let isRecent = now.timeIntervalSince(latest) <= 2 * 60 * 60
        return calendar.isDate(latest, inSameDayAs: now) || isRecent ? latest : now
    }

    // MARK: - Result mode (still-low recheck)

    var isRecheckMode: Bool = false
    var recheckGlucoseValue: Int = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: DOSSpacing.lg) {
                Spacer()

                // Glucose display
                if let lowSoon {
                    LowSoonView(
                        glucose: lowSoon,
                        readings: store.state.recentSensorGlucose,
                        alarmLow: store.state.alarmLow,
                        alarmHigh: store.state.alarmHigh,
                        glucoseUnit: store.state.glucoseUnit,
                        showsChart: !showTimePicker
                    )
                } else {
                    glucoseHeader
                }

                // Timestamp nudge (if >5 min since alarm)
                if needsTimestampNudge && !isRecheckMode {
                    timestampNudge
                }

                Spacer()

                // Action buttons
                actionButtons

                Spacer()
            }
            .padding(.horizontal, DOSSpacing.lg)
            .background(AmberTheme.dosBlack)
            .dosNavigationTitle(isRecheckMode ? "RECHECK" : lowSoon == nil ? "LOW GLUCOSE" : "LOW SOON")
            .toolbar {
                // Dim on purpose: eating is the action this sheet asks for.
                SheetCloseItem(label: "DISMISS", tint: AmberTheme.amberSoft) {
                    if isRecheckMode {
                        store.dispatch(.endTreatmentCycle)
                    }
                    dismiss()
                }
            }
        }
        .onDisappear {
            // Handle swipe-to-dismiss: clean up cycle state if recheck modal dismissed without treating
            if isRecheckMode, store.state.recheckDispatched, store.state.treatmentCycleActive {
                store.dispatch(.dismissTreatmentCycle)
            }
        }
        .onChange(of: store.state.latestSensorGlucose) { _, newValue in
            // DMNC-1560: an open prompt closes itself once a new reading shows
            // actual recovery — at/above alarmLow for a low, at/above the
            // predictive clear line for a Trending Low. A merely flattened
            // slope does NOT close it (that dismissed mid-interaction while the
            // predictive flag stayed set, so the alarm couldn't re-fire).
            guard let newValue else { return }
            if isRecheckMode {
                // The treatment cycle ends on this reading too: STILL LOW is over.
                if newValue.glucoseValue >= store.state.alarmLow { dismiss() }
                return
            }
            let recoveryLine = store.state.predictiveLowAlarmFired
                ? store.state.alarmLow + predictiveLowClearMargin
                : store.state.alarmLow
            guard newValue.glucoseValue >= recoveryLine else { return }
            store.dispatch(.clearStaleTreatmentPrompt)
            dismiss()
        }
    }

    /// The reading when the prompt came early, for a low that is only predicted.
    /// Becomes nil, and the prompt a real low, as soon as a reading is below the limit.
    private var lowSoon: SensorGlucose? {
        guard !isRecheckMode, let glucose = store.state.latestSensorGlucose, glucose.glucoseValue >= store.state.alarmLow else { return nil }
        return glucose
    }

    // MARK: - Glucose Header

    @ViewBuilder
    private var glucoseHeader: some View {
        VStack(spacing: DOSSpacing.sm) {
            if isRecheckMode {
                Text("STILL LOW")
                    .font(DOSTypography.displayMedium)
                    .foregroundStyle(AmberTheme.cgaRed)

                // The sheet can stay open while glucose keeps falling.
                Text((store.state.latestSensorGlucose?.glucoseValue ?? recheckGlucoseValue).asGlucose(glucoseUnit: store.state.glucoseUnit, withUnit: true))
                    .font(DOSTypography.glucoseHero)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(AmberTheme.cgaRed)

                Text("Treat again?")
                    .font(DOSTypography.body)
                    .foregroundStyle(AmberTheme.amber)
            } else {
                Text("LOW GLUCOSE DETECTED")
                    .font(DOSTypography.displayMedium)
                    .foregroundStyle(AmberTheme.cgaRed)

                if let glucose = store.state.latestSensorGlucose {
                    Text(glucose.glucoseValue.asGlucose(glucoseUnit: store.state.glucoseUnit, withUnit: true))
                        .font(DOSTypography.glucoseHero)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .foregroundStyle(AmberTheme.cgaRed)
                }
            }
        }
    }

    // MARK: - Timestamp Nudge

    @ViewBuilder
    private var timestampNudge: some View {
        VStack(spacing: DOSSpacing.xs) {
            Text(hasPickedTime && !showTimePicker
                ? "Taken at \(takenAt.toLocalTime())"
                : "When did you take this?")
                .font(DOSTypography.caption)
                .foregroundStyle(AmberTheme.amber)

            if showTimePicker {
                DatePicker(
                    "",
                    selection: $overrideTimestamp,
                    displayedComponents: [.hourAndMinute]
                )
                .labelsHidden()
                .datePickerStyle(.wheel)
            }

            Button(showTimePicker ? "Confirm" : "Just now") {
                if showTimePicker {
                    showTimePicker = false
                } else {
                    // "Just now" = use current time, no override
                    overrideTimestamp = Date()
                    hasPickedTime = false
                }
            }
            .font(DOSTypography.caption)
            .foregroundStyle(AmberTheme.cgaCyan)

            if !showTimePicker {
                Button("Pick a time") {
                    if !hasPickedTime { overrideTimestamp = Date() }
                    showTimePicker = true
                    hasPickedTime = true
                }
                .font(DOSTypography.caption)
                .foregroundStyle(AmberTheme.amberSoft)
            }
        }
        .padding(DOSSpacing.sm)
    }

    // MARK: - Action Buttons

    @ViewBuilder
    private var actionButtons: some View {
        VStack(spacing: DOSSpacing.sm) {
            if let favorite = defaultFavorite {
                // Primary: Treat now
                Button(action: {
                    store.dispatch(.logHypoTreatment(
                        favorite: favorite,
                        alarmFiredAt: alarmFiredAt,
                        overrideTimestamp: pickedTakenAt
                    ))
                    dismiss()
                }) {
                    HStack {
                        Image(systemName: "cross.case.fill")
                        Text(isRecheckMode ? "TREAT AGAIN" : "TREAT NOW")
                            .font(DOSTypography.bodyLarge)
                        Text("(\(favorite.mealDescription), \(Int((favorite.carbsGrams ?? 0).rounded()))g)")
                            .font(DOSTypography.caption)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, DOSSpacing.md)
                }
                .buttonStyle(DOSButtonStyle(variant: .primary))
            }

            // Secondary: More options
            Button(action: {
                dismiss()
                onMoreTapped(pickedTakenAt)
            }) {
                HStack {
                    Image(systemName: "list.bullet")
                    Text("CHOOSE FOOD…")
                        .font(DOSTypography.body)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, DOSSpacing.sm)
            }
            .buttonStyle(DOSButtonStyle(variant: .ghost))
        }
    }
}

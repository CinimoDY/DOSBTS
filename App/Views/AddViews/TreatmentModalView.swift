//
//  TreatmentModalView.swift
//  DOSBTS
//

import SwiftUI

struct TreatmentModalView: View {
    @EnvironmentObject var store: DirectStore
    @Environment(\.dismiss) var dismiss

    let alarmFiredAt: Date
    let onMoreTapped: () -> Void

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

    /// The wheel only sets hours and minutes on today's date. Shortly after
    /// midnight "23:50" means yesterday; any other future time means now.
    static func takenAt(picked: Date, now: Date) -> Date {
        guard picked > now else { return picked }
        let dayBefore = Calendar.current.date(byAdding: .day, value: -1, to: picked) ?? now
        return now.timeIntervalSince(dayBefore) <= 2 * 60 * 60 ? dayBefore : now
    }

    // MARK: - Result mode (still-low recheck)

    var isRecheckMode: Bool = false
    var recheckGlucoseValue: Int = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: DOSSpacing.lg) {
                Spacer()

                // Glucose display
                glucoseHeader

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
            .dosNavigationTitle(isRecheckMode ? "RECHECK" : "LOW GLUCOSE")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Dismiss") {
                        if isRecheckMode {
                            store.dispatch(.endTreatmentCycle)
                        }
                        dismiss()
                    }
                    .font(DOSTypography.caption)
                    .foregroundStyle(AmberTheme.amberSoft)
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
            // Recheck mode is owned by the treatment cycle and stays untouched.
            guard !isRecheckMode, let newValue else { return }
            let recoveryLine = store.state.predictiveLowAlarmFired
                ? store.state.alarmLow + predictiveLowClearMargin
                : store.state.alarmLow
            guard newValue.glucoseValue >= recoveryLine else { return }
            store.dispatch(.clearStaleTreatmentPrompt)
            dismiss()
        }
    }

    // MARK: - Glucose Header

    @ViewBuilder
    private var glucoseHeader: some View {
        VStack(spacing: DOSSpacing.sm) {
            if isRecheckMode {
                Text("STILL LOW")
                    .font(DOSTypography.displayMedium)
                    .foregroundStyle(AmberTheme.cgaRed)

                Text(recheckGlucoseValue.asGlucose(glucoseUnit: store.state.glucoseUnit, withUnit: true))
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
                    let timestamp = needsTimestampNudge && hasPickedTime ? takenAt : nil
                    store.dispatch(.logHypoTreatment(
                        favorite: favorite,
                        alarmFiredAt: alarmFiredAt,
                        overrideTimestamp: timestamp
                    ))
                    dismiss()
                }) {
                    HStack {
                        Image(systemName: "cross.case.fill")
                        Text(isRecheckMode ? "TREAT AGAIN" : "TREAT NOW")
                            .font(DOSTypography.bodyLarge)
                        Text("(\(favorite.mealDescription), \(Int(favorite.carbsGrams ?? 0))g)")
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
                onMoreTapped()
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

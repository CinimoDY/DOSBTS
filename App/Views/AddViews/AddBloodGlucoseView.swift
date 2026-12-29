//
//  AddBloodGlucoseView.swift
//  DOSBTSApp
//
//  Created by Reimar Metzen on 07.01.23.
//

import SwiftUI

struct AddBloodGlucoseView: View {
    @Environment(\.dismiss) var dismiss

    @State var time: Date = .init()
    // Bound in display units (DMNC-796 KTD-9): mg/dL for mgdL users,
    // mmol/L for mmolL users; converted back to Int mg/dL on Add.
    @State private var displayValue: Double?
    /// The prefilled form. Nobody entered that, so it is not kept. Nil once reopened.
    @State private var prefilled: BloodGlucoseDraft?
    private let isKept: Bool

    var glucoseUnit: GlucoseUnit
    var addCallback: (_ time: Date, _ value: Int) -> Void

    init(kept: BloodGlucoseDraft? = nil, glucoseUnit: GlucoseUnit, addCallback: @escaping (_ time: Date, _ value: Int) -> Void) {
        self.glucoseUnit = glucoseUnit
        self.addCallback = addCallback
        isKept = kept != nil
        guard let kept else { return }
        _time = State(initialValue: kept.time)
        _displayValue = State(initialValue: kept.displayValue)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DOSSpacing.md) {
                    valueRow

                    if let hint = dictationHint {
                        Text(hint)
                            .font(DOSTypography.bodySmall)
                            .foregroundStyle(AmberTheme.cgaRed)
                    }

                    // Renders only what a tap on MIC leads to. It sets the value; logging
                    // stays with the button below.
                    DictationControl(contextualStrings: [], stopToken: dictationStopToken, micToken: micToken, onTranscript: applyDictation)

                    GlucoseWheel(displayValue: $displayValue, glucoseUnit: glucoseUnit, motion: motion)
                        .frame(maxWidth: .infinity)
                        // It still shows the last value that could be logged.
                        .opacity(enteredMgdL == nil ? 0.3 : 1)

                    DOSDateField(title: "Time", selection: $time)
                }
                .padding(.horizontal, DOSSpacing.md)
                .padding(.vertical, DOSSpacing.sm)
            }
            .background(AmberTheme.dosBlack.ignoresSafeArea())
            .dosNavigationTitle("Blood glucose")
            .navigationBarBackButtonHidden(true)
            .interactiveDismissDisabled()
            .toolbar {
                SheetCloseItem { dismiss() }
            }
            .sheetActionBar(logLabel, missing: enteredMgdL == nil ? "ENTER \(rangeLabel)" : nil) {
                guard let mgdL = enteredMgdL else { return }
                // The label still names the value from before the wheel was turned.
                guard !motion.isMoving else {
                    DirectNotifications.shared.hapticNotification(.warning)
                    return
                }
                addCallback(time, mgdL)
                dismiss()
            }
            .onAppear {
                if displayValue == nil {
                    // Seed at 1 decimal for mmol/L so the stored value matches
                    // the displayed value exactly (5.6, not 5.55).
                    displayValue = glucoseUnit == .mmolL ? (100.toMmolL() * 10).rounded() / 10 : 100
                }
                if !isKept, prefilled == nil {
                    prefilled = input
                }
            }
        }
        .onChange(of: displayValue) { _, _ in dictationHint = nil }
        .keepsDraft(\.bloodGlucose, isKept || (prefilled != nil && prefilled != input) ? input : nil)
    }

    @State private var typed = ""
    @FocusState private var isTyping: Bool
    /// What to go back to when the number pad closes with nothing typed.
    @State private var valueBeforeTyping: Double?
    @State private var micToken = 0
    @State private var dictationStopToken = 0
    @State private var dictationHint: String?
    @State private var motion = WheelMotion()

    // MARK: - Number and mic

    private var valueRow: some View {
        HStack(spacing: DOSSpacing.sm) {
            HStack(alignment: .firstTextBaseline, spacing: DOSSpacing.xs) {
                TextField("Glucose", text: $typed, prompt: Text(verbatim: valueBeforeTyping.map { DecimalField.text(for: $0) } ?? "0").foregroundStyle(AmberTheme.amberSoft))
                    .font(DOSTypography.mono(size: 48, weight: .bold))
                    .foregroundStyle(AmberTheme.amber)
                    .keyboardType(glucoseUnit == .mmolL ? .decimalPad : .numberPad)
                    .focused($isTyping)
                    .fixedSize()
                    .accessibilityHint("Opens the number pad")
                Text(glucoseUnit.localizedDescription)
                    .font(DOSTypography.mono(size: 14))
                    .foregroundStyle(AmberTheme.amberSoft)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { isTyping = true }

            squareButton(isTyping ? "keyboard.chevron.compact.down" : "keyboard", label: isTyping ? "Close the number pad" : "Type the value") {
                isTyping.toggle()
            }
            squareButton("mic", label: "Dictate the value") {
                isTyping = false
                dictationHint = nil
                micToken += 1
            }
        }
        .padding(DOSSpacing.sm)
        .dosCard(.panel, stroke: isTyping ? AmberTheme.amber : nil, padding: 0)
        // Typing starts from an empty field, so the old number needn't be deleted first.
        .onChange(of: isTyping) { _, isTyping in
            if isTyping {
                dictationStopToken += 1
                valueBeforeTyping = displayValue
                typed = ""
            } else {
                if displayValue == nil { displayValue = valueBeforeTyping }
                typed = DecimalField.text(for: displayValue)
            }
        }
        .onChange(of: typed) { _, text in
            guard isTyping else { return }
            guard text != "" || displayValue != valueBeforeTyping else { return }
            displayValue = StepperField.parseEditorValue(text)
        }
        // From the wheel or the mic.
        .onChange(of: displayValue, initial: true) { _, value in
            guard let value, StepperField.parseEditorValue(typed) != value else { return }
            typed = DecimalField.text(for: value)
        }
    }

    private func squareButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(DOSTypography.mono(size: 20, weight: .medium))
                .foregroundStyle(AmberTheme.amber)
                .frame(width: 56, height: 56)
                .overlay(Rectangle().stroke(AmberTheme.amberDark, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func applyDictation(_ transcript: String) {
        let steps = GlucoseSteps(glucoseUnit: glucoseUnit)
        let range = steps.displayValue(for: steps.range.lowerBound) ... steps.displayValue(for: steps.range.upperBound)
        guard let value = SpokenGlucose.value(in: transcript, range: range) else {
            dictationHint = "Heard “\(transcript)”. Say one value, \(rangeLabel)."
            return
        }
        dictationHint = nil
        displayValue = value
        DirectNotifications.shared.hapticFeedback()
    }

    private var input: BloodGlucoseDraft {
        BloodGlucoseDraft(time: time, displayValue: displayValue)
    }

    private var logLabel: String {
        guard let displayValue else { return "LOG" }
        return "LOG \(StepperField.editorText(for: displayValue)) \(glucoseUnit.localizedDescription.uppercased())"
    }

    private var rangeLabel: String {
        let range = Self.displayRange(for: glucoseUnit)
        let format = glucoseUnit == .mmolL ? "%.1f" : "%.0f"
        return "\(String(format: format, range.lowerBound))–\(String(format: format, range.upperBound)) \(glucoseUnit.localizedDescription.uppercased())"
    }

    // MARK: - Conversion (unit-tested)

    private var enteredMgdL: Int? {
        Self.mgdLValue(fromDisplay: displayValue, glucoseUnit: glucoseUnit)
    }

    /// Entry bounds in display units: 40–500 mg/dL, converted for mmol/L.
    /// Used to clamp the stepper buttons.
    static func displayRange(for glucoseUnit: GlucoseUnit) -> ClosedRange<Double> {
        glucoseUnit == .mmolL ? 40.toMmolL()...500.toMmolL() : 40...500
    }

    /// Display-unit value → stored Int mg/dL. Nil when the field is empty
    /// or out of the entry bounds. mmol/L validates AFTER conversion with a
    /// one-step tolerance clamp, so typing the app's own displayed bounds
    /// ("2.2" / "27.8" — the 1-decimal renderings of 40/500 mg/dL) is
    /// accepted rather than silently rejected by the exact converted range.
    static func mgdLValue(fromDisplay displayValue: Double?, glucoseUnit: GlucoseUnit) -> Int? {
        guard let displayValue else { return nil }

        if glucoseUnit == .mmolL {
            guard let mgdL = displayValue.toMgdl(), (39...501).contains(mgdL) else { return nil }
            return min(max(mgdL, 40), 500)
        }

        let mgdL = Int(displayValue.rounded())
        guard (40...500).contains(mgdL) else { return nil }
        return mgdL
    }
}

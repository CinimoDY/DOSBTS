import SwiftUI
import Testing
import UIKit
@testable import DOSBTSApp

@Suite("StepperField")
struct StepperFieldTests {
    @Test("incrementing past upper bound clamps")
    func clampsUp() {
        var v: Double? = 49.5
        StepperField.increment(&v, step: 0.5, range: 0...50)
        #expect(v == 50.0)
        StepperField.increment(&v, step: 0.5, range: 0...50)
        #expect(v == 50.0)
    }

    @Test("decrementing nil treats it as 0 and clamps to lower bound")
    func clampsDown() {
        var v: Double? = nil
        StepperField.decrement(&v, step: 0.5, range: 0...50)
        #expect(v == 0.0)
    }
}

// MARK: - AddBloodGlucoseView conversion (DMNC-796 U6)

@Suite("AddBloodGlucoseView display-unit conversion")
struct BloodGlucoseConversionTests {

    @Test("mg/dL value round-trips unchanged")
    func mgdLRoundTrip() {
        #expect(AddBloodGlucoseView.mgdLValue(fromDisplay: 100, glucoseUnit: .mgdL) == 100)
    }

    @Test("mmol/L value converts to stored mg/dL")
    func mmolLConverts() {
        // 5.5 mmol/L / 0.0555 = 99.099… → 99 mg/dL
        #expect(AddBloodGlucoseView.mgdLValue(fromDisplay: 5.5, glucoseUnit: .mmolL) == 99)
    }

    @Test("empty field yields nil (Add disabled)")
    func emptyFieldNil() {
        #expect(AddBloodGlucoseView.mgdLValue(fromDisplay: nil, glucoseUnit: .mgdL) == nil)
    }

    @Test("out-of-range values are rejected in both units")
    func rangeClamps() {
        #expect(AddBloodGlucoseView.mgdLValue(fromDisplay: 39, glucoseUnit: .mgdL) == nil)
        #expect(AddBloodGlucoseView.mgdLValue(fromDisplay: 501, glucoseUnit: .mgdL) == nil)
        #expect(AddBloodGlucoseView.mgdLValue(fromDisplay: 1.0, glucoseUnit: .mmolL) == nil)
        #expect(AddBloodGlucoseView.mgdLValue(fromDisplay: 30.0, glucoseUnit: .mmolL) == nil)
    }

    @Test("bounds themselves are accepted")
    func boundsAccepted() {
        #expect(AddBloodGlucoseView.mgdLValue(fromDisplay: 40, glucoseUnit: .mgdL) == 40)
        #expect(AddBloodGlucoseView.mgdLValue(fromDisplay: 500, glucoseUnit: .mgdL) == 500)
        #expect(AddBloodGlucoseView.mgdLValue(fromDisplay: 40.toMmolL(), glucoseUnit: .mmolL) == 40)
        #expect(AddBloodGlucoseView.mgdLValue(fromDisplay: 500.toMmolL(), glucoseUnit: .mmolL) == 500)
    }

    @Test("typing the app's displayed mmol bounds is accepted and clamped")
    func displayedMmolBoundsAccepted() {
        // The app renders 40 mg/dL as "2.2" and 500 mg/dL as "27.8" (1-decimal
        // formatter). A user typing those back must not be silently rejected.
        #expect(AddBloodGlucoseView.mgdLValue(fromDisplay: 2.2, glucoseUnit: .mmolL) == 40)
        #expect(AddBloodGlucoseView.mgdLValue(fromDisplay: 27.8, glucoseUnit: .mmolL) == 500)
    }

    @Test("display range converts for mmol/L users")
    func displayRangeConverted() {
        let range = AddBloodGlucoseView.displayRange(for: .mmolL)
        #expect(abs(range.lowerBound - 40.toMmolL()) < 0.0001)
        #expect(abs(range.upperBound - 500.toMmolL()) < 0.0001)
    }
}

// MARK: - Editor text parsing (per-keystroke binding commit)

@Suite("StepperField editor parsing")
struct StepperFieldEditorTests {

    @Test("parses dot and comma decimal separators")
    func parsesSeparators() {
        #expect(StepperField.parseEditorValue("4.5") == 4.5)
        #expect(StepperField.parseEditorValue("4,5") == 4.5)
        #expect(StepperField.parseEditorValue(" 12 ") == 12)
    }

    @Test("empty or unparseable text yields nil")
    func unparseableNil() {
        #expect(StepperField.parseEditorValue("") == nil)
        #expect(StepperField.parseEditorValue("abc") == nil)
        #expect(StepperField.parseEditorValue("4.5.6") == nil)
    }

    @Test("editor seed text matches the unfocused display format")
    func editorSeedFormat() {
        #expect(StepperField.editorText(for: 100) == "100")
        #expect(StepperField.editorText(for: 5.5) == "5.5")
        #expect(StepperField.editorText(for: 5.55) == "5.55")
    }

    @Test("seed text round-trips through the parser")
    func seedRoundTrip() {
        for v in [40.0, 5.6, 27.8, 354.0] {
            #expect(StepperField.parseEditorValue(StepperField.editorText(for: v)) == v)
        }
    }
}

// MARK: - Glucose wheel

@Suite("Glucose wheel")
struct GlucoseWheelTests {
    @Test("Every value of the wheels can be logged and comes back unchanged", arguments: [GlucoseUnit.mgdL, .mmolL])
    func everyStep(unit: GlucoseUnit) {
        let wheel = GlucoseSteps(glucoseUnit: unit)
        for steps in wheel.range {
            let value = wheel.displayValue(for: steps)
            #expect(wheel.steps(for: value) == steps)
            #expect(wheel.steps(first: steps / 10, last: steps % 10) == steps)
            #expect(AddBloodGlucoseView.mgdLValue(fromDisplay: value, glucoseUnit: unit) != nil)
        }
    }

    @Test("Positions outside the range turn back to its end")
    func clamps() {
        #expect(GlucoseSteps(glucoseUnit: .mgdL).steps(first: 50, last: 7) == 500)
        #expect(GlucoseSteps(glucoseUnit: .mmolL).steps(first: 2, last: 0) == 22)
        #expect(GlucoseSteps(glucoseUnit: .mmolL).steps(for: 5.55) == 56)
    }
}

@Suite("Glucose wheel motion")
@MainActor
struct WheelMotionTests {
    /// Without them the app can't tell that a wheel is still turning, and LOG would save
    /// the value from before.
    @Test("iOS still builds the wheel from scroll views")
    func scrollViewsInside() {
        let host = UIHostingController(rootView: GlucoseWheel(displayValue: .constant(100), glucoseUnit: .mgdL, motion: WheelMotion()))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 400))
        window.rootViewController = host
        window.isHidden = false
        window.layoutIfNeeded()
        #expect(WheelMotion.scrollViews(in: host.view).count >= 2)
    }
}

@Suite("Spoken glucose")
struct SpokenGlucoseTests {
    private let mgdL = 40.0 ... 500.0
    private let mmolL = 2.2 ... 27.8

    @Test("The ways a recognizer writes one value", arguments: [
        ("142", 142), ("My blood sugar is 142.", 142), ("142 mg/dL", 142), ("1 42", 142), ("one forty two", 142),
        ("one hundred and forty-two", 142), ("a hundred five", 105), ("one oh five", 105), ("ninety eight", 98), ("two fifty", 250),
        ("four hundred", 400), ("142 at 8", 142), ("hundertzweiundvierzig", 142), ("Einhundertfünf", 105), ("achtundneunzig", 98),
    ])
    func spokenMgdL(text: String, expected: Double) {
        #expect(SpokenGlucose.value(in: text, range: mgdL) == expected)
    }

    @Test("Decimals", arguments: [("5.5", 5.5), ("5,5 mmol", 5.5), ("5 point 5", 5.5), ("five point five", 5.5), ("fünf Komma acht", 5.8), ("twelve point three", 12.3), ("seven", 7)])
    func spokenMmolL(text: String, expected: Double) {
        #expect(SpokenGlucose.value(in: text, range: mmolL) == expected)
    }

    @Test("Never a guess", arguments: ["", "hello", "142 no 124", "120, 95", "20", "900", "5.5", "one two three four", "100 200 300"])
    func noValue(text: String) {
        #expect(SpokenGlucose.value(in: text, range: mgdL) == nil)
    }

    @Test("A value in the other unit is not taken")
    func otherUnit() {
        #expect(SpokenGlucose.value(in: "142", range: mmolL) == nil)
    }
}

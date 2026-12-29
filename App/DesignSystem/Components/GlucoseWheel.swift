//
//  GlucoseWheel.swift
//  DOSBTS
//

import SwiftUI
import UIKit

// MARK: - GlucoseSteps

/// A glucose value as the wheels show it: the last digit has a wheel of its own, so any
/// value is two flicks away. One step is 1 mg/dL or 0.1 mmol/L.
struct GlucoseSteps: Equatable {
    let glucoseUnit: GlucoseUnit

    var range: ClosedRange<Int> {
        // The bounds of the entry as the app shows them, 2.2 and 27.8 mmol/L.
        glucoseUnit == .mmolL ? 22 ... 278 : 40 ... 500
    }

    var firstColumn: ClosedRange<Int> {
        range.lowerBound / 10 ... range.upperBound / 10
    }

    /// The nearest position of the wheels.
    func steps(for displayValue: Double) -> Int {
        let steps = (glucoseUnit == .mmolL ? displayValue * 10 : displayValue).rounded()
        return Int(min(max(steps, Double(range.lowerBound)), Double(range.upperBound)))
    }

    func displayValue(for steps: Int) -> Double {
        glucoseUnit == .mmolL ? Double(steps) / 10 : Double(steps)
    }

    func steps(first: Int, last: Int) -> Int {
        min(max(first * 10 + last, range.lowerBound), range.upperBound)
    }
}

// MARK: - WheelMotion

/// The wheel reports its value only when it has stopped. Until then the value it shows is
/// not the one that would be logged.
@MainActor
final class WheelMotion {
    fileprivate weak var picker: UIPickerView?

    var isMoving: Bool {
        guard let picker else { return false }
        return Self.scrollViews(in: picker).contains { $0.isTracking || $0.isDragging || $0.isDecelerating }
    }

    /// `UIPickerView` doesn't say that it is turning, but the scroll views inside it do.
    static func scrollViews(in view: UIView) -> [UIScrollView] {
        view.subviews.flatMap { [$0 as? UIScrollView].compactMap { $0 } + scrollViews(in: $0) }
    }
}

// MARK: - SharpPickerView

/// iOS marks the chosen row with a grey pill. Here it is an amber bar with square corners.
private final class SharpPickerView: UIPickerView {
    override func layoutSubviews() {
        super.layoutSubviews()
        for bar in subviews where WheelMotion.scrollViews(in: bar).isEmpty && bar.bounds.height < bounds.height / 2 {
            bar.backgroundColor = UIColor(AmberTheme.amber).withAlphaComponent(0.12)
            bar.layer.cornerRadius = 0
            bar.cornerConfiguration = .corners(radius: .fixed(0))
        }
    }
}

// MARK: - GlucoseWheel

/// The iOS wheel with rows large enough to hit without looking closely. SwiftUI's
/// `Picker` has a fixed row height, so this is `UIPickerView`.
struct GlucoseWheel: UIViewRepresentable {
    @Binding var displayValue: Double?
    let glucoseUnit: GlucoseUnit
    let motion: WheelMotion

    static let rowHeight: CGFloat = 72
    static let height: CGFloat = 300

    func makeUIView(context: Context) -> UIPickerView {
        let picker = SharpPickerView()
        picker.dataSource = context.coordinator
        picker.delegate = context.coordinator
        picker.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        motion.picker = picker
        return picker
    }

    func updateUIView(_ picker: UIPickerView, context: Context) {
        context.coordinator.wheel = self
        // An empty or half-typed number leaves the wheels where they are.
        guard let displayValue, !motion.isMoving, AddBloodGlucoseView.mgdLValue(fromDisplay: displayValue, glucoseUnit: glucoseUnit) != nil else { return }
        context.coordinator.show(steps.steps(for: displayValue), in: picker, animated: context.coordinator.isShown)
        context.coordinator.isShown = true
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIPickerView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 320, height: Self.height)
    }

    func makeCoordinator() -> Coordinator { Coordinator(wheel: self) }

    private var steps: GlucoseSteps { GlucoseSteps(glucoseUnit: glucoseUnit) }

    final class Coordinator: NSObject, UIPickerViewDataSource, UIPickerViewDelegate, UIPickerViewAccessibilityDelegate {
        var wheel: GlucoseWheel
        var isShown = false

        init(wheel: GlucoseWheel) {
            self.wheel = wheel
        }

        func show(_ steps: Int, in picker: UIPickerView, animated: Bool) {
            for (column, row) in [steps / 10 - wheel.steps.firstColumn.lowerBound, steps % 10].enumerated()
            where picker.selectedRow(inComponent: column) != row {
                picker.selectRow(row, inComponent: column, animated: animated)
            }
        }

        func numberOfComponents(in _: UIPickerView) -> Int { 2 }

        func pickerView(_: UIPickerView, numberOfRowsInComponent column: Int) -> Int {
            column == 0 ? wheel.steps.firstColumn.count : 10
        }

        func pickerView(_: UIPickerView, rowHeightForComponent _: Int) -> CGFloat { GlucoseWheel.rowHeight }

        /// Close enough to read as one number, far enough apart that the tilted rows above
        /// and below don't run into each other.
        func pickerView(_: UIPickerView, widthForComponent _: Int) -> CGFloat { 112 }

        func pickerView(_: UIPickerView, viewForRow row: Int, forComponent column: Int, reusing view: UIView?) -> UIView {
            let label = view as? UILabel ?? UILabel()
            label.font = .monospacedSystemFont(ofSize: 56, weight: .bold)
            label.textColor = UIColor(AmberTheme.amber)
            label.textAlignment = .center
            label.text = text(row, column)
            return label
        }

        func pickerView(_ picker: UIPickerView, didSelectRow _: Int, inComponent _: Int) {
            let steps = wheel.steps
            let chosen = steps.steps(first: picker.selectedRow(inComponent: 0) + steps.firstColumn.lowerBound, last: picker.selectedRow(inComponent: 1))
            show(chosen, in: picker, animated: true)
            wheel.displayValue = steps.displayValue(for: chosen)
        }

        func pickerView(_: UIPickerView, accessibilityLabelForComponent column: Int) -> String? {
            column == 0 ? "Glucose" : "Glucose, last digit"
        }

        private func text(_ row: Int, _ column: Int) -> String {
            guard column == 1 else { return "\(row + wheel.steps.firstColumn.lowerBound)" }
            return wheel.glucoseUnit == .mmolL ? (Locale.current.decimalSeparator ?? ".") + "\(row)" : "\(row)"
        }
    }
}

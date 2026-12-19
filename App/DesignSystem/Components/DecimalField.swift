//
//  DecimalField.swift
//  DOSBTS
//

import SwiftUI

/// A plain number field that writes every keystroke to its binding. `TextField(value:format:)`
/// only does so on submit or focus loss, and the decimal pad has no submit: a button tapped
/// straight after typing would still read the old number.
struct DecimalField: View {
    var placeholder: String = ""
    @Binding var value: Double?
    /// What an emptied field writes.
    var emptyValue: Double?

    @State private var text = ""

    var body: some View {
        TextField(placeholder, text: $text)
            .onChange(of: text) { oldText, newText in
                // Showing a rounded number must not round the number.
                guard newText != Self.text(for: value) else { return }
                let number = StepperField.parseEditorValue(newText)
                // A second separator must not drop the number. A leading one is the start of ",5".
                if number == nil, !["", ",", "."].contains(newText.trimmingCharacters(in: .whitespaces)) {
                    text = oldText
                    return
                }
                value = number ?? emptyValue
            }
            .onChange(of: value, initial: true) { _, newValue in
                guard (StepperField.parseEditorValue(text) ?? emptyValue) != newValue else { return }
                text = Self.text(for: newValue)
            }
    }

    static func text(for value: Double?, locale: Locale = .current) -> String {
        guard let value else { return "" }
        return StepperField.editorText(for: value)
            .replacingOccurrences(of: ".", with: locale.decimalSeparator ?? ".")
    }
}

extension DecimalField {
    /// For a number that is never absent: an emptied field counts as 0.
    init(placeholder: String = "0", value: Binding<Double>) {
        self.init(
            placeholder: placeholder,
            value: Binding(get: { value.wrappedValue }, set: { value.wrappedValue = $0 ?? 0 }),
            emptyValue: 0
        )
    }
}

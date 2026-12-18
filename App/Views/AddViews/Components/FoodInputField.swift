//
//  FoodInputField.swift
//  DOSBTS
//
//  The one food input, shared by Log Meal and the plate's REPLACE panel
//  (DMNC-1784).
//

import SwiftUI

/// One field for typing or saying a food, with the other ways in as buttons
/// inside it. It only ever fills `text`; what to do with it is the host's job,
/// and nothing here dispatches.
struct FoodInputField: View {
    @Binding var text: String
    let prompt: String
    /// Recognition bias for the mic. Nil leaves the mic out.
    var contextualStrings: [String]?
    /// See `DictationControl.stopToken`.
    var dictationStopToken: Int = 0
    var onScan: (() -> Void)?
    var onPhoto: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: DOSSpacing.xs) {
            HStack(spacing: DOSSpacing.xxs) {
                TextField(prompt, text: $text, prompt: Text(prompt).foregroundStyle(AmberTheme.amberSoft))
                    .font(DOSTypography.body)
                    .foregroundStyle(AmberTheme.amber)
                    .textFieldStyle(.plain)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .frame(minHeight: 44)

                if !text.isEmpty {
                    Button { text = "" } label: {
                        Image(systemName: "xmark")
                            .font(DOSTypography.caption)
                            .foregroundStyle(AmberTheme.amberSoft)
                            .frame(width: 28, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear text")
                }

                if contextualStrings != nil {
                    inputButton("MIC", accessibilityLabel: "Dictate a food") { micToken += 1 }
                }
                if let onScan {
                    inputButton("SCAN", accessibilityLabel: "Scan a barcode", action: onScan)
                }
                if let onPhoto {
                    inputButton("PHOTO", accessibilityLabel: "Analyze a food photo", action: onPhoto)
                }
            }
            .padding(.horizontal, DOSSpacing.xs)
            .dosCard(.panel, stroke: AmberTheme.amber, padding: 0)

            if let contextualStrings {
                DictationControl(
                    contextualStrings: contextualStrings,
                    stopToken: dictationStopToken,
                    micToken: micToken
                ) { transcript in
                    text = transcript
                }
            }
        }
    }

    // MARK: Private

    @State private var micToken = 0

    private func inputButton(_ title: String, accessibilityLabel: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(DOSTypography.microLabel)
                .foregroundStyle(AmberTheme.amber)
                .padding(.horizontal, 6)
                .frame(minHeight: 32)
                .overlay(Rectangle().stroke(AmberTheme.amberDark, lineWidth: 1))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }
}

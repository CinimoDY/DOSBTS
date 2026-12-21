//
//  SheetChrome.swift
//  DOSBTS
//
//  Every entry sheet closes and confirms the same way: one text control at
//  the top left, and the action as a full-width button at the bottom.
//

import SwiftUI

/// The top-left control of a sheet. "CANCEL" throws away what was entered,
/// "CLOSE" leaves a sheet that has saved as it went.
struct SheetCloseItem: ToolbarContent {
    var label: String = "CANCEL"
    var tint: Color = AmberTheme.amber
    let action: () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .navigationBarLeading) {
            Button(action: action) {
                Text(verbatim: label)
                    .font(DOSTypography.mono(size: 15, weight: .semibold))
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .fixedSize()
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label.capitalized)
        }
        .sharedBackgroundVisibility(.hidden)
    }
}

/// The one confirm button of a sheet, pinned to the bottom within reach of the
/// thumb. Says what it saves; while it can't, it says what is missing.
struct SheetActionBar: View {
    let label: String
    var missing: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(verbatim: missing ?? label)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.dosPrimary)
        .disabled(missing != nil)
        .padding(.horizontal, DOSSpacing.md)
        .padding(.vertical, DOSSpacing.sm)
        .background(AmberTheme.dosBlack)
    }
}

extension View {
    func sheetActionBar(_ label: String, missing: String? = nil, action: @escaping () -> Void) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            SheetActionBar(label: label, missing: missing, action: action)
        }
    }
}

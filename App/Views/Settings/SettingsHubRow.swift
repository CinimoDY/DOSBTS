//
//  SettingsHubRow.swift
//  DOSBTS
//

import SwiftUI

/// One category on the Settings hub. Rows share the height there is (`SettingsView`),
/// so the content sits centred in whatever room the row gets.
struct SettingsHubRow: View {
    let icon: String
    let title: String
    let subtitle: String

    /// Below this a row would be cramped: the hub scrolls instead.
    /// One line of title and two of subtitle, so six rows fit on an iPhone SE.
    static let minHeight: CGFloat = 56

    var body: some View {
        HStack(spacing: DOSSpacing.md) {
            Image(systemName: icon)
                .font(DOSTypography.mono(size: 24))
                .foregroundStyle(AmberTheme.amberSoft)
                .frame(width: 36, alignment: .center)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(DOSTypography.bodyLarge)
                    .foregroundStyle(AmberTheme.amber)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(subtitle)
                    .font(DOSTypography.caption)
                    .foregroundStyle(AmberTheme.amberSoft)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: "chevron.right")
                .font(DOSTypography.caption)
                .foregroundStyle(AmberTheme.amberDark)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, DOSSpacing.md)
        .frame(maxWidth: .infinity, minHeight: Self.minHeight, maxHeight: .infinity)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
        .accessibilityHint(subtitle)
    }
}

//
//  DayLogRow.swift
//  DOSBTS
//

import SwiftUI

/// One line of the Log: time, icon, what, how much. The same columns for every kind of
/// entry, so a meal and its insulin read together.
struct DayLogRow<Icon: View>: View {
    let time: Date
    let title: String
    var detail: String?
    var titleLines = 1
    let value: String
    var valueColor: Color = AmberTheme.amber
    @ViewBuilder let icon: () -> Icon

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DOSSpacing.sm) {
            Text(verbatim: time.toLocalTime())
                .font(DOSTypography.caption)
                .monospacedDigit()
                .foregroundStyle(AmberTheme.amberSoft)
                .fixedSize()

            icon()
                .frame(width: 20, height: 16)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: DOSSpacing.xxs) {
                // Can be written by the user, so never read as a key or as markdown.
                Text(verbatim: title)
                    .font(DOSTypography.bodySmall)
                    .foregroundStyle(AmberTheme.amber)
                    .lineLimit(titleLines)
                    .truncationMode(.tail)
                if let detail {
                    Text(verbatim: detail)
                        .font(DOSTypography.caption)
                        .foregroundStyle(AmberTheme.amberSoft)
                }
            }

            Spacer(minLength: DOSSpacing.xs)

            Text(verbatim: value)
                .font(DOSTypography.bodySmall)
                .monospacedDigit()
                .foregroundStyle(valueColor)
                .fixedSize()
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// A row for something logged as a symbol.
extension DayLogRow where Icon == AnyView {
    init(time: Date, title: String, detail: String? = nil, titleLines: Int = 1, value: String, valueColor: Color = AmberTheme.amber, symbol: String, symbolColor: Color) {
        self.init(time: time, title: title, detail: detail, titleLines: titleLines, value: value, valueColor: valueColor) {
            AnyView(Image(systemName: symbol).font(DOSTypography.caption).foregroundStyle(symbolColor))
        }
    }
}

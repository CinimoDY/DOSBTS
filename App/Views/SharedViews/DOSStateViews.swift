//
//  DOSStateViews.swift
//  DOSBTS
//
//  Shared empty and error state components for the DOS amber vocabulary.
//

import SwiftUI

/// Full-width empty state — use when a data set is genuinely empty.
/// title renders bodyLarge amber; optional detail renders caption amberSoft;
/// optional action renders as a ghost DOS button.
struct DOSEmptyState: View {
    let title: String
    /// An SF Symbol above the title: what the empty page would hold.
    var symbol: String? = nil
    var detail: String? = nil
    var action: (label: String, handler: () -> Void)? = nil

    var body: some View {
        VStack(spacing: DOSSpacing.md) {
            if let symbol {
                Image(systemName: symbol)
                    .font(DOSTypography.mono(size: 28))
                    .foregroundStyle(AmberTheme.amberSoft)
                    .frame(height: 32)
                    .accessibilityHidden(true)
            }
            Text(title)
                .font(DOSTypography.bodyLarge)
                .foregroundStyle(AmberTheme.amber)
                .multilineTextAlignment(.center)

            if let detail {
                Text(detail)
                    .font(DOSTypography.caption)
                    .foregroundStyle(AmberTheme.amberSoft)
                    .multilineTextAlignment(.center)
            }

            if let action {
                Button(action.label, action: action.handler)
                    .buttonStyle(.dosGhost)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(DOSSpacing.md)
    }
}

/// Full-width error state — use when an operation has failed.
/// message renders caption cgaRed; optional retry renders as a ghost DOS button.
struct DOSErrorState: View {
    let message: String
    var retry: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: DOSSpacing.md) {
            Text(message)
                .font(DOSTypography.caption)
                .foregroundStyle(AmberTheme.cgaRed)
                .multilineTextAlignment(.center)

            if let retry {
                Button("RETRY", action: retry)
                    .buttonStyle(.dosGhost)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(DOSSpacing.md)
    }
}

/// "LOADING_" with a blinking cursor: how the app says it is still reading.
struct DOSLoadingLine: View {
    var label: String = "LOADING"
    var font: Font = DOSTypography.caption

    var body: some View {
        HStack(spacing: 0) {
            Text(verbatim: label)
            BlinkingCursor()
        }
        .font(font)
        .foregroundStyle(AmberTheme.amber)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
    }
}

/// The DOS cursor. Reduce Motion keeps it steady: it still marks the place.
struct BlinkingCursor: View {
    var glyph: String = "_"

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visible = true

    var body: some View {
        Text(verbatim: glyph)
            .opacity(visible ? 1 : 0)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(AnimationTokens.blink) {
                    visible = false
                }
            }
            .accessibilityHidden(true)
    }
}

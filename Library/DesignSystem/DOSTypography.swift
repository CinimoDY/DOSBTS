//
//  DOSTypography.swift
//  DOSBTS
//
//  DOS-Inspired Typography System
//  Monospace fonts for retro terminal aesthetic
//

import SwiftUI

/// DOS-inspired typography system using monospace fonts for retro terminal aesthetic
///
/// Text roles (display, body, caption, label, button) follow the phone's text
/// size: they are Apple's text styles in SF Mono, the same sizes at the default
/// setting. Numbers that hold a layout together (glucose hero, stat numerals,
/// micro labels, tab bar, `mono(size:)`) stay fixed. The app caps growth at
/// `DOSTypography.largestTextSize`.
public enum DOSTypography {

    /// The largest text size the app follows; past it, layouts stop fitting.
    public static let largestTextSize = DynamicTypeSize.accessibility1

    // MARK: - Display Sizes (Headers)

    /// Medium display (28pt) - Section headers
    public static let displayMedium = Font.system(.title, design: .monospaced, weight: .bold)

    // MARK: - Body Text

    /// Large body (20pt) - Emphasized content
    public static let bodyLarge = Font.system(.title3, design: .monospaced, weight: .regular)

    /// Regular body (17pt) - Standard text
    public static let body = Font.system(.body, design: .monospaced, weight: .regular)

    /// Small body (15pt) - Secondary text, timestamps, metadata
    public static let bodySmall = Font.system(.subheadline, design: .monospaced, weight: .regular)

    // MARK: - Data Display (Tabular Numbers)

    /// 24pt semibold — stat-card values, stepper display digits
    public static let numeral = Font.system(size: 24, weight: .semibold, design: .monospaced)

    /// Glucose hero (60pt) - The main glucose reading
    public static let glucoseHero = Font.system(size: 60, weight: .bold, design: .monospaced)
        .monospacedDigit()

    // MARK: - Micro / Label Scale

    /// 9pt regular — smallest legible: stat help captions, axis micro-labels
    public static let micro = Font.system(size: 9, weight: .regular, design: .monospaced)

    /// 10pt medium — ALL-CAPS stat/grid labels (pair with .tracking(0.6)); tabBar stays for tab semantics
    public static let microLabel = Font.system(size: 10, weight: .medium, design: .monospaced)

    /// 11pt medium — chip labels, hero-stat captions, IOB sublabels
    public static let label = Font.system(.caption2, design: .monospaced, weight: .medium)

    // MARK: - Labels & Captions

    /// Caption (12pt) - Small descriptive text, chart axes
    public static let caption = Font.system(.caption, design: .monospaced, weight: .regular)

    // MARK: - UI Elements

    /// Button text (17pt) - Interactive elements
    public static let button = Font.system(.body, design: .monospaced, weight: .semibold)

    /// Tab bar (10pt) - Navigation labels
    public static let tabBar = Font.system(size: 10, weight: .medium, design: .monospaced)

    // MARK: - Custom Sizes

    /// Creates a monospaced font with custom size and weight
    public static func mono(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        return Font.system(size: size, weight: weight, design: .monospaced)
    }
}

// MARK: - Glow Modifiers

extension View {

    /// Large phosphor glow for hero glucose, headers
    public func dosGlowLarge(color: Color = AmberTheme.amber) -> some View {
        // Two layers from DOSEffects.Glow (DOS-86 long-reading preset, DMNC-1664).
        dosPhosphorLayers(color: color)
    }
}

// MARK: - CRT Animation Modifiers

extension View {

    /// CRT phosphor power-on effect: warm-up from dark blur to full brightness
    public func dosPowerOn(isActive: Binding<Bool>, duration: Double = 0.6) -> some View {
        modifier(DOSPowerOnModifier(isActive: isActive, duration: duration))
    }

    /// CRT power-off effect: shrink to horizontal line, then fade
    public func dosPowerOff(isActive: Binding<Bool>, duration: Double = 0.3) -> some View {
        modifier(DOSPowerOffModifier(isActive: isActive, duration: duration))
    }
}

private struct DOSPowerOnModifier: ViewModifier {
    @Binding var isActive: Bool
    let duration: Double
    @State private var animating = false

    func body(content: Content) -> some View {
        content
            .opacity(animating ? 1 : 0)
            .blur(radius: animating ? 0 : 4)
            .brightness(animating ? 0 : -0.7)
            .onAppear {
                guard isActive else { return }
                withAnimation(.easeOut(duration: duration)) {
                    animating = true
                }
            }
            .onChange(of: isActive) { _, active in
                if active {
                    animating = false
                    withAnimation(.easeOut(duration: duration)) {
                        animating = true
                    }
                }
            }
    }
}

private struct DOSPowerOffModifier: ViewModifier {
    @Binding var isActive: Bool
    let duration: Double
    @State private var animating = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(y: animating ? 0.002 : 1)
            .opacity(animating ? 0 : 1)
            .brightness(animating ? 1 : 0)
            .onChange(of: isActive) { _, active in
                if active {
                    withAnimation(.easeIn(duration: duration)) {
                        animating = true
                    }
                } else {
                    animating = false
                }
            }
    }
}

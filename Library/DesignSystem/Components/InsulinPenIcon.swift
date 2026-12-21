//
//  InsulinPenIcon.swift
//  DOSBTS
//
//  An insulin pen drawn in code, like `AppleIcon`: a vector shape, so it is
//  sharp at every size and takes `.foregroundStyle()` and our glow.
//  Filled for bolus, outlined for basal.
//

import SwiftUI

public struct InsulinPenIcon: View {
    public enum Style { case filled, outline }

    public let style: Style

    public init(_ style: Style = .filled) {
        self.style = style
    }

    public var body: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)
            switch style {
            case .filled:
                InsulinPenShape(windowCut: true)
                    .fill(style: FillStyle(eoFill: true))
            case .outline:
                InsulinPenShape(windowCut: false)
                    .stroke(style: StrokeStyle(lineWidth: max(1, side * 0.07), lineJoin: .miter))
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// A pen laid along the diagonal, needle bottom-left, dial top-right, the way
/// SF Symbols draw a syringe.
private struct InsulinPenShape: Shape {
    let windowCut: Bool

    func path(in rect: CGRect) -> Path {
        // Drawn lying flat, length along x, centred on y = 0, then turned 45°.
        let length = min(rect.width, rect.height) * 1.32
        let x = { (fraction: CGFloat) in (fraction - 0.5) * length }
        let half = { (fraction: CGFloat) in fraction * length / 2 }

        var flat = Path()
        func part(_ from: CGFloat, _ to: CGFloat, thickness: CGFloat) {
            flat.addRect(CGRect(x: x(from), y: -half(thickness), width: x(to) - x(from), height: half(thickness) * 2))
        }
        part(0.00, 0.12, thickness: 0.035) // needle
        part(0.12, 0.20, thickness: 0.12)  // needle hub
        part(0.20, 0.74, thickness: 0.22)  // cartridge and body
        part(0.76, 0.90, thickness: 0.18)  // dose dial
        part(0.90, 0.98, thickness: 0.09)  // push button
        if windowCut {
            // The window onto the insulin, cut out of the filled body.
            part(0.30, 0.50, thickness: 0.09)
        }

        let turn = CGAffineTransform(translationX: rect.midX, y: rect.midY).rotated(by: -.pi / 4)
        return flat.applying(turn)
    }
}

// MARK: - One icon per kind of entry

/// The icon of an entry kind everywhere it is listed: the pen for insulin
/// (filled for bolus and correction, outlined for basal), our apple for meals
/// (never Apple's logo), and the SF Symbol for exercise.
struct EventIcon: View {
    let type: EventMarkerType
    let size: CGFloat

    init(_ type: EventMarkerType, size: CGFloat) {
        self.type = type
        self.size = size
    }

    public var body: some View {
        switch type {
        case .meal:
            AppleIcon().frame(width: size, height: size)
        case .bolus, .correction:
            InsulinPenIcon(.filled).frame(width: size, height: size)
        case .basal:
            InsulinPenIcon(.outline).frame(width: size, height: size)
        case .exercise:
            Image(systemName: "figure.run")
                .font(DOSTypography.mono(size: size * 0.9))
                .frame(width: size, height: size)
        }
    }
}

//
//  EntrySparkle.swift
//  DOSBTS
//
//  A short glint where an entry that was just logged has arrived in the chart (DMNC-1900).
//

import SwiftUI

struct EntrySparkle: View {
    let center: CGPoint
    /// Of the whole animation of the entry.
    let progress: Double

    var body: some View {
        Sparkle(center: center, progress: progress)
            .fill(AmberTheme.amberLight)
            .shadow(color: AmberTheme.amber, radius: 6)
    }
}

/// A star of square pixels that opens and closes, with a few pixels flying off.
private struct Sparkle: Shape {
    let center: CGPoint
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    private static let ray: CGFloat = 13
    private static let reach: CGFloat = 22

    func path(in rect: CGRect) -> Path {
        let time = EntryMotion.sparkle(progress)
        guard time > 0, time < 1 else { return Path() }
        let open = sin(time * .pi)

        return Path { path in
            func add(_ dx: CGFloat, _ dy: CGFloat, _ width: CGFloat, _ height: CGFloat) {
                path.addRect(CGRect(x: center.x + dx - width / 2, y: center.y + dy - height / 2, width: width, height: height))
            }
            let ray = Self.ray * open
            add(0, 0, 2, ray * 2)
            add(-ray / 2 - 1, 0, ray, 2)
            add(ray / 2 + 1, 0, ray, 2)

            let size = 3 * (1 - time)
            for angle in stride(from: Double.pi / 4, to: 2 * .pi, by: .pi / 2) {
                add(cos(angle) * Self.reach * time, sin(angle) * Self.reach * time, size, size)
            }
        }
    }
}

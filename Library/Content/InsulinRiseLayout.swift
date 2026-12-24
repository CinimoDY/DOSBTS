//
//  InsulinRiseLayout.swift
//  DOSBTS
//
//  How an entry that was just logged comes into the chart (DMNC-1900): insulin rises from
//  below, food drips from above (`FoodShapeLayout`). Only the entry's own place moves, so
//  nobody has to wonder whether past values changed.
//

import CoreGraphics
import Foundation

/// One moment of the insulin on board curve.
struct IOBPoint: Equatable {
    let date: Date
    let total: Double
    let basal: Double

    /// The amount that reaches the top of the curve's space.
    static func ceiling(_ points: [IOBPoint]) -> Double {
        max(1, points.map(\.total).max() ?? 1)
    }
}

/// The three steps that food and insulin share. They overlap a little.
enum EntryMotion {
    /// The drop is on its way to its place.
    static func travelled(_ progress: Double) -> Double { ease(progress, from: 0, to: 0.4) }
    /// It spreads into the curve.
    static func settled(_ progress: Double) -> Double { ease(progress, from: 0.35, to: 0.7) }
    /// The sparkle that ends it, not eased.
    static func sparkle(_ progress: Double) -> Double { min(1, max(0, (progress - 0.55) / 0.45)) }

    /// 0 before `start`, 1 after `end`, slow at both.
    private static func ease(_ progress: Double, from start: Double, to end: Double) -> Double {
        let t = min(1, max(0, (progress - start) / (end - start)))
        return t * t * (3 - 2 * t)
    }
}

/// The insulin on board curve while a dose rises into it. The curve of the other doses
/// stands still at its final height from the start, also when the new dose changes the scale.
struct InsulinRiseLayout {
    struct Column: Equatable {
        let x: CGFloat
        /// Heights above the bottom of the plot.
        let old: CGFloat
        let basal: CGFloat
        let total: CGFloat
    }

    /// The same moments in both.
    let before: [IOBPoint]
    let after: [IOBPoint]
    let doseTime: Date
    let axis: ChartTimeAxis
    /// Height of the curve's space.
    let fullHeight: CGFloat

    func columns(progress: Double) -> [Column] {
        let settled = EntryMotion.settled(progress)
        let scale = fullHeight / IOBPoint.ceiling(after)

        return zip(before, after).map { old, new in
            func height(_ amount: KeyPath<IOBPoint, Double>) -> CGFloat {
                (old[keyPath: amount] + (new[keyPath: amount] - old[keyPath: amount]) * settled) * scale
            }
            return Column(x: axis.x(for: new.date), old: old.total * scale, basal: height(\.basal), total: height(\.total))
        }
    }

    /// Where the dose arrives: the top of the curve, or of its basal part, when it was taken.
    func arrival(inBasal: Bool) -> (x: CGFloat, height: CGFloat) {
        let point = after.first { $0.date >= doseTime } ?? after.last
        let amount = (inBasal ? point?.basal : point?.total) ?? 0
        return (min(max(axis.x(for: doseTime), 0), axis.plotWidth), amount * fullHeight / IOBPoint.ceiling(after))
    }
}

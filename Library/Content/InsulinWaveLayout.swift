//
//  InsulinWaveLayout.swift
//  DOSBTS
//
//  How an entry that was just logged flows into the chart (DMNC-1900): insulin as a wave
//  from below, food as a drip from above (`FoodShapeLayout`).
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

/// A film over the full width of what is seen of the plot, which runs together at one place and is gone there.
struct GatheringFilm {
    let width: CGFloat
    /// The plot scrolls: from further away than this, nobody would see it run.
    let visibleWidth: CGFloat
    let target: CGFloat

    /// The width over which the film's edge fades out.
    private static let edge: CGFloat = 48

    /// How much of the film is at `x`, 0 to 1. Nothing at `progress` 0 and 1.
    func amount(at x: CGFloat, progress: Double) -> Double {
        let target = min(max(target, 0), width)
        let arrived = Self.ease(progress, from: 0, to: 0.2)
        let gathered = Self.ease(progress, from: 0.25, to: 0.85)
        let reach = (1 - gathered) * (min(visibleWidth, max(target, width - target)) + Self.edge)
        return arrived * min(1, max(0, (reach - abs(x - target)) / Self.edge))
    }

    /// 0 before `start`, 1 after `end`, slow at both.
    static func ease(_ progress: Double, from start: Double, to end: Double) -> Double {
        let t = min(1, max(0, (progress - start) / (end - start)))
        return t * t * (3 - 2 * t)
    }
}

/// The insulin on board curve while a dose rises into it: `before` at progress 0, `after` at 1.
struct InsulinWaveLayout {
    struct Column: Equatable {
        let x: CGFloat
        /// Heights above the bottom of the plot.
        let old: CGFloat
        let basal: CGFloat
        let total: CGFloat
    }

    static let waveHeight: CGFloat = 16

    /// The same moments in both.
    let before: [IOBPoint]
    let after: [IOBPoint]
    let doseTime: Date
    let isBasal: Bool
    let axis: ChartTimeAxis
    /// Height of the curve's space.
    let fullHeight: CGFloat
    let visibleWidth: CGFloat

    func columns(progress: Double) -> [Column] {
        let film = GatheringFilm(width: axis.plotWidth, visibleWidth: visibleWidth, target: axis.x(for: doseTime))
        let risen = GatheringFilm.ease(progress, from: 0.4, to: 1)
        let oldScale = fullHeight / IOBPoint.ceiling(before)
        let newScale = fullHeight / IOBPoint.ceiling(after)

        return zip(before, after).map { old, new in
            let x = axis.x(for: new.date)
            let ripple = 0.6 + 0.4 * sin(Double(x) * 0.07 - progress * 14)
            let wave = Self.waveHeight * film.amount(at: x, progress: progress) * ripple
            func height(_ amount: KeyPath<IOBPoint, Double>) -> CGFloat {
                old[keyPath: amount] * oldScale * (1 - risen) + new[keyPath: amount] * newScale * risen
            }
            return Column(
                x: x,
                old: old.total * oldScale,
                basal: height(\.basal) + (isBasal ? wave : 0),
                total: height(\.total) + wave
            )
        }
    }
}

//
//  FoodShapeLayout.swift
//  DOSBTS
//
//  The food that hangs from the top of the glucose chart (DMNC-1888). It has its own
//  fixed scale and never touches the glucose axis.
//

import CoreGraphics
import Foundation

struct FoodShapeLayout {
    static let barWidth: CGFloat = 3
    static let barGap: CGFloat = 1
    /// Food for a full scale hangs down this far, as a share of the plot.
    static let maxDepth: CGFloat = 0.3
    /// Only more food than this at one time stretches the scale, so days stay comparable.
    static let minFullScale: Double = 100

    let axis: ChartTimeAxis
    let plotHeight: CGFloat
    let fullScale: Double

    /// `portions` are all that is drawn, also food that is still dropping in.
    init(portions: [CarbPortion], axis: ChartTimeAxis, plotHeight: CGFloat) {
        self.axis = axis
        self.plotHeight = plotHeight
        // It only ever grows at a meal, so the highest point is at one of them or at the left edge.
        let peak = ([axis.timeRange.lowerBound] + portions.map(\.time).filter(axis.timeRange.contains))
            .map { CarbAbsorption.remaining(of: portions, at: $0) }.max() ?? 0
        fullScale = max(Self.minFullScale, peak)
    }

    func depth(_ grams: Double) -> CGFloat {
        // A crumb is still a visible line.
        grams < 0.5 ? 0 : max(1, plotHeight * Self.maxDepth * grams / fullScale)
    }

    /// Bars of what is left, hanging from the top.
    func bars(_ portions: [CarbPortion]) -> [CGRect] {
        columns.compactMap { x, date in
            let depth = depth(CarbAbsorption.remaining(of: portions, at: date))
            return depth > 0 ? CGRect(x: x, y: 0, width: Self.barWidth, height: depth) : nil
        }
    }

    // MARK: Dripping in

    private static let filmDepth: CGFloat = 30
    private static let dripWidth: CGFloat = 14

    /// A meal that was just logged: a film runs along the whole top, drips together where
    /// the meal is, and spreads into its curve below the food already there. Nothing at
    /// `progress` 0, exactly its part of `bars` at 1.
    func drippingBars(_ portion: CarbPortion, onto others: [CarbPortion], visibleWidth: CGFloat, progress: Double) -> [CGRect] {
        let start = axis.x(for: portion.time)
        let film = GatheringFilm(width: axis.plotWidth, visibleWidth: visibleWidth, target: start + Self.dripWidth / 2)
        let dripped = GatheringFilm.ease(progress, from: 0.3, to: 0.7)
        let settled = GatheringFilm.ease(progress, from: 0.65, to: 1)

        return columns.compactMap { x, date in
            let elapsed = date.timeIntervalSince(portion.time)
            var share = 0.0
            if elapsed >= 0 {
                let drip = x < start + Self.dripWidth ? dripped * (1 - settled) : 0
                let curve = settled > 0
                    ? CarbAbsorption.remainingFraction(after: elapsed, duration: CarbAbsorption.duration * settled)
                    : 0
                share = max(drip, curve)
            }
            let base = CarbAbsorption.remaining(of: others, at: date)
            let top = depth(base)
            let food = depth(base + portion.grams * share) - top
            let height = max(food, Self.filmDepth * Self.dripLength(at: x) * film.amount(at: x, progress: progress))
            return height > 0 ? CGRect(x: x, y: top, width: Self.barWidth, height: height) : nil
        }
    }

    /// Uneven, but the same every time: mostly short, with a long drip here and there.
    private static func dripLength(at x: CGFloat) -> Double {
        let wave = (2 + sin(Double(x) * 0.17) + sin(Double(x) * 0.071 + 2)) / 4
        return 0.2 + 0.8 * wave * wave * wave
    }

    // MARK: Private

    /// Each bar stands for its right edge, so the first one of a meal is never empty.
    private var columns: [(x: CGFloat, date: Date)] {
        stride(from: 0, to: axis.plotWidth - Self.barWidth, by: Self.barWidth + Self.barGap).map { x in
            (x, axis.date(at: x + Self.barWidth))
        }
    }
}

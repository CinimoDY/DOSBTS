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

    // MARK: Dropping in

    /// Where the block has landed and starts to settle.
    static let landing: Double = 0.45
    private static let blockWidth: CGFloat = 14
    /// How far above the plot a block starts.
    private static let dropHeight: CGFloat = 56

    /// A meal that was just logged: a block falls from above the chart, then spreads into
    /// its curve below the food already there. At `progress` 1 it equals its part of `bars`.
    func droppingBars(_ portion: CarbPortion, onto others: [CarbPortion], progress: Double) -> [CGRect] {
        let full = depth(portion.grams)
        let fall = min(1, progress / Self.landing)
        let offset = -(1 - fall * fall) * (full + Self.dropHeight)
        let settling = max(0, (progress - Self.landing) / (1 - Self.landing))
        let settled = 1 - (1 - settling) * (1 - settling)
        let blockEnd = axis.x(for: portion.time) + Self.blockWidth

        return columns.compactMap { x, date in
            let elapsed = date.timeIntervalSince(portion.time)
            guard elapsed >= 0 else { return nil }
            let block = x < blockEnd ? 1 - settled : 0
            let curve = settled > 0
                ? CarbAbsorption.remainingFraction(after: elapsed, duration: CarbAbsorption.duration * settled)
                : 0
            let base = CarbAbsorption.remaining(of: others, at: date)
            let top = depth(base)
            let height = depth(base + portion.grams * max(block, curve)) - top
            return height > 0 ? CGRect(x: x, y: top + offset, width: Self.barWidth, height: height) : nil
        }
    }

    // MARK: Private

    /// Each bar stands for its right edge, so the first one of a meal is never empty.
    private var columns: [(x: CGFloat, date: Date)] {
        stride(from: 0, to: axis.plotWidth - Self.barWidth, by: Self.barWidth + Self.barGap).map { x in
            (x, axis.date(at: x + Self.barWidth))
        }
    }
}

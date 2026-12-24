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

    private static let dripWidth: CGFloat = 15
    /// The drip hangs lower than the meal until it settles, so a small meal can be seen too.
    private static let dripExtra: CGFloat = 16

    /// A meal that was just logged: it drips down where it was eaten and spreads into its
    /// curve, below the food already there. Nothing at `progress` 0, exactly its part of
    /// `bars` at 1.
    func drippingBars(_ portion: CarbPortion, onto others: [CarbPortion], progress: Double) -> [CGRect] {
        let settled = EntryMotion.settled(progress)
        let hanging = EntryMotion.travelled(progress) * (1 - settled)
        let middle = arrivalX(of: portion)

        return columns.compactMap { x, date in
            let base = CarbAbsorption.remaining(of: others, at: date)
            let top = depth(base)
            func food(_ share: Double) -> CGFloat { depth(base + portion.grams * share) - top }

            let elapsed = date.timeIntervalSince(portion.time)
            let curve = elapsed >= 0 && settled > 0
                ? food(CarbAbsorption.remainingFraction(after: elapsed, duration: portion.duration * settled))
                : 0
            let offset = abs(x + Self.barWidth / 2 - middle) / (Self.dripWidth / 2)
            let drip = offset < 1 ? (food(1) + Self.dripExtra) * hanging * (1 - 0.6 * offset * offset) : 0

            let height = max(drip, curve)
            return height > 0 ? CGRect(x: x, y: top, width: Self.barWidth, height: height) : nil
        }
    }

    /// The lower edge of a meal at the time it was eaten.
    func arrival(of portion: CarbPortion, onto others: [CarbPortion]) -> CGPoint {
        CGPoint(x: arrivalX(of: portion), y: depth(CarbAbsorption.remaining(of: others, at: portion.time) + portion.grams))
    }

    /// The drip needs its full width, also at the edge of the plot.
    private func arrivalX(of portion: CarbPortion) -> CGFloat {
        let half = Self.dripWidth / 2
        return max(half, min(axis.x(for: portion.time) + half, axis.plotWidth - half))
    }

    // MARK: Private

    /// Each bar stands for its right edge, so the first one of a meal is never empty.
    private var columns: [(x: CGFloat, date: Date)] {
        stride(from: 0, to: axis.plotWidth - Self.barWidth, by: Self.barWidth + Self.barGap).map { x in
            (x, axis.date(at: x + Self.barWidth))
        }
    }
}

//
//  FoodShapeView.swift
//  DOSBTS
//
//  Food still being absorbed, hanging from the top of the glucose chart: the mirror of
//  the insulin on board curve (DMNC-1888). An estimate, drawn behind the glucose line.
//

import SwiftUI

struct FoodShapeView: View {
    let portions: [CarbPortion]
    /// A meal that was just logged. It drips in below `portions`.
    let dropping: CarbPortion?
    let dropProgress: Double
    let axis: ChartTimeAxis

    static let opacity: Double = 0.45

    var body: some View {
        ZStack {
            HangingFood(portions: portions, dropping: dropping, axis: axis)
                .fill(AmberTheme.amber.opacity(Self.opacity)) // same tint for both, so the join can't be seen
            if let dropping {
                DroppingFood(portion: dropping, others: portions, axis: axis, progress: dropProgress)
                    .fill(AmberTheme.amber)
                    .opacity(1 - (1 - Self.opacity) * dropProgress)
                GeometryReader { plot in
                    let layout = FoodShapeLayout(portions: portions + [dropping], axis: axis, plotHeight: plot.size.height)
                    EntrySparkle(center: layout.arrival(of: dropping, onto: portions), progress: dropProgress)
                }
            }
        }
        .allowsHitTesting(false)
        // The labels above the chart speak for the meals.
        .accessibilityHidden(true)
    }
}

private struct HangingFood: Shape {
    let portions: [CarbPortion]
    let dropping: CarbPortion?
    let axis: ChartTimeAxis

    func path(in rect: CGRect) -> Path {
        let layout = FoodShapeLayout(
            portions: portions + [dropping].compactMap { $0 }, axis: axis, plotHeight: rect.height
        )
        return Path { $0.addRects(layout.bars(portions)) }
    }
}

private struct DroppingFood: Shape {
    let portion: CarbPortion
    let others: [CarbPortion]
    let axis: ChartTimeAxis
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let layout = FoodShapeLayout(portions: others + [portion], axis: axis, plotHeight: rect.height)
        return Path { $0.addRects(layout.drippingBars(portion, onto: others, progress: progress)) }
    }
}

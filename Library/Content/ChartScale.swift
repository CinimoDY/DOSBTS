//
//  ChartScale.swift
//  DOSBTS
//

import Foundation

/// The top of the main chart's scale. Two fixed steps, so calm days fill the chart
/// and two days stay comparable; above the second step it grows with the readings.
enum ChartScale {
    /// `values` in the unit shown: everything drawn on the glucose axis.
    static func top(for values: [Double], glucoseUnit: GlucoseUnit) -> Double {
        let highest = values.max() ?? 0
        let calm: Double = glucoseUnit == .mmolL ? 13 : 230
        guard highest > calm else { return calm }

        let gridStep: Double = glucoseUnit == .mmolL ? 3 : 50
        return max(full(glucoseUnit), (highest / gridStep).rounded(.up) * gridStep)
    }

    /// The second step.
    static func full(_ glucoseUnit: GlucoseUnit) -> Double {
        glucoseUnit == .mmolL ? 18 : 300
    }

    /// How high the insulin on board curve reaches. Fixed, so an alarm limit can't stretch it.
    static func iobTop(_ glucoseUnit: GlucoseUnit) -> Double {
        glucoseUnit == .mmolL ? 80.0.toMmolL() : 80
    }
}

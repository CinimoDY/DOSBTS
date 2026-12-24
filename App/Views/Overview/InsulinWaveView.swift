//
//  InsulinWaveView.swift
//  DOSBTS
//
//  Stands in for the chart's insulin on board curve while a dose that was just logged
//  rises into it (DMNC-1900). Starts and ends as exactly that curve.
//

import SwiftUI

struct InsulinWaveView: View {
    let before: [IOBPoint]
    let after: [IOBPoint]
    let doseTime: Date
    let isBasal: Bool
    let isSplit: Bool
    let progress: Double
    let axis: ChartTimeAxis
    /// Height of the curve's space, as a share of the plot.
    let share: Double
    let visibleWidth: CGFloat

    static let basalOpacity: Double = 0.85
    static let bolusOpacity: Double = 0.7
    static let totalOpacity: Double = 0.4

    var body: some View {
        ZStack {
            if isSplit {
                wave(.basal).fill(AmberTheme.iobBasal.opacity(Self.basalOpacity))
                wave(.bolus).fill(AmberTheme.iobBolus.opacity(Self.bolusOpacity))
            } else {
                wave(.total).fill(AmberTheme.iobBolus.opacity(Self.totalOpacity))
            }
            // What is new glows until it has become part of the curve.
            wave(.new)
                .fill(isSplit && isBasal ? AmberTheme.iobBasal : AmberTheme.iobBolus)
                .opacity(1 - progress)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func wave(_ layer: InsulinWave.Layer) -> InsulinWave {
        InsulinWave(layer: layer, before: before, after: after, doseTime: doseTime, isBasal: isBasal, axis: axis, share: share, visibleWidth: visibleWidth, progress: progress)
    }
}

private struct InsulinWave: Shape {
    enum Layer { case basal, bolus, total, new }

    let layer: Layer
    let before: [IOBPoint]
    let after: [IOBPoint]
    let doseTime: Date
    let isBasal: Bool
    let axis: ChartTimeAxis
    let share: Double
    let visibleWidth: CGFloat
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let columns = InsulinWaveLayout(
            before: before, after: after, doseTime: doseTime, isBasal: isBasal, axis: axis,
            fullHeight: rect.height * share, visibleWidth: visibleWidth
        ).columns(progress: progress)

        let edges = columns.map { column -> (x: CGFloat, bottom: CGFloat, top: CGFloat) in
            switch layer {
            case .basal: return (column.x, 0, column.basal)
            case .bolus: return (column.x, column.basal, column.total)
            case .total: return (column.x, 0, column.total)
            case .new: return (column.x, min(column.old, column.total), column.total)
            }
        }
        return Path { path in
            path.addLines(
                edges.map { CGPoint(x: $0.x, y: rect.maxY - $0.top) }
                    + edges.reversed().map { CGPoint(x: $0.x, y: rect.maxY - $0.bottom) }
            )
            path.closeSubpath()
        }
    }
}

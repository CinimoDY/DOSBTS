//
//  InsulinRiseView.swift
//  DOSBTS
//
//  Stands in for the chart's insulin on board curve while a dose that was just logged
//  rises into it (DMNC-1900). Starts and ends as exactly that curve.
//

import SwiftUI

struct InsulinRiseView: View {
    let before: [IOBPoint]
    let after: [IOBPoint]
    let doseTime: Date
    let isBasal: Bool
    let isSplit: Bool
    let progress: Double
    let axis: ChartTimeAxis
    /// Height of the curve's space, as a share of the plot.
    let share: Double

    static let basalOpacity: Double = 0.85
    static let bolusOpacity: Double = 0.7
    static let totalOpacity: Double = 0.4

    var body: some View {
        ZStack {
            if isSplit {
                layer(.basal).fill(AmberTheme.iobBasal.opacity(Self.basalOpacity))
                layer(.bolus).fill(AmberTheme.iobBolus.opacity(Self.bolusOpacity))
            } else {
                layer(.total).fill(AmberTheme.iobBolus.opacity(Self.totalOpacity))
            }
            // What is new glows until it has become part of the curve.
            layer(.new)
                .fill(isSplit && isBasal ? AmberTheme.iobBasal : AmberTheme.iobBolus)
                .opacity(1 - progress)

            GeometryReader { plot in
                let arrival = InsulinRiseLayout(
                    before: before, after: after, doseTime: doseTime, axis: axis, fullHeight: plot.size.height * share
                ).arrival(inBasal: isSplit && isBasal)
                RisingDrop(arrival: arrival, progress: progress)
                    .fill(AmberTheme.amberLight)
                EntrySparkle(center: CGPoint(x: arrival.x, y: plot.size.height - arrival.height), progress: progress)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func layer(_ layer: InsulinRise.Layer) -> InsulinRise {
        InsulinRise(layer: layer, before: before, after: after, doseTime: doseTime, axis: axis, share: share, progress: progress)
    }
}

/// The dose on its way up from the bottom of the plot.
private struct RisingDrop: Shape {
    let arrival: (x: CGFloat, height: CGFloat)
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    private static let width: CGFloat = 4
    private static let length: CGFloat = 12

    func path(in rect: CGRect) -> Path {
        let travelled = EntryMotion.travelled(progress)
        guard travelled > 0, travelled < 1 else { return Path() }
        let top = arrival.height * travelled
        // It grows out of the bottom.
        let length = min(top, Self.length)
        return Path(CGRect(x: arrival.x - Self.width / 2, y: rect.maxY - top, width: Self.width, height: length))
    }
}

private struct InsulinRise: Shape {
    enum Layer { case basal, bolus, total, new }

    let layer: Layer
    let before: [IOBPoint]
    let after: [IOBPoint]
    let doseTime: Date
    let axis: ChartTimeAxis
    let share: Double
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let columns = InsulinRiseLayout(
            before: before, after: after, doseTime: doseTime, axis: axis,
            fullHeight: rect.height * share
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

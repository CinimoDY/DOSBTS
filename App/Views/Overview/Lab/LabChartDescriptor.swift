//
//  LabChartDescriptor.swift
//  DOSBTS
//
//  Chart Lab (DMNC-1500 / P5): the app's FIRST `AXChartDescriptor`.
//
//  VoiceOver hears how many readings the chart holds, and the Audio Graph rotor
//  gets the glucose trace as a continuous series.
//

import Accessibility
import SwiftUI

// MARK: - LabChartAccessibility

enum LabChartAccessibility {
    /// What VoiceOver says when it lands on the chart. Pure, so the copy is
    /// pinned by tests.
    static func summary(readings: Int) -> String {
        guard readings > 0 else { return "Lab chart. No readings to plot." }
        return "Lab chart. \(readings) glucose \(readings == 1 ? "reading" : "readings")."
    }
}

// MARK: - LabChartDescriptor

struct LabChartDescriptor: AXChartDescriptorRepresentable {
    let series: LabChartSeries
    let glucoseUnit: GlucoseUnit

    func makeChartDescriptor() -> AXChartDescriptor {
        let points = series.glucose
        // The night fetches a few hours of lead for its meal baselines; only what
        // is on the plot is counted.
        let plotted = points.filter { $0.time >= series.domainStart && $0.time <= series.domainEnd }.count
        let times = points.map(\.time.timeIntervalSinceReferenceDate)
        let values = points.map(\.value)

        let xAxis = AXNumericDataAxisDescriptor(
            title: "Time",
            range: (times.min() ?? 0) ... (times.max() ?? 1),
            gridlinePositions: []
        ) { value in
            Date(timeIntervalSinceReferenceDate: value).toLocalTime()
        }

        let yAxis = AXNumericDataAxisDescriptor(
            title: "Glucose",
            range: (values.min() ?? 0) ... (values.max() ?? 1),
            gridlinePositions: []
        ) { value in
            "\(value.formatted()) \(glucoseUnit.localizedDescription)"
        }

        return AXChartDescriptor(
            title: "Lab chart",
            summary: LabChartAccessibility.summary(readings: plotted),
            xAxis: xAxis,
            yAxis: yAxis,
            series: [AXDataSeriesDescriptor(
                name: "Glucose",
                isContinuous: true,
                dataPoints: zip(times, values).map { AXDataPoint(x: $0, y: $1) }
            )]
        )
    }
}

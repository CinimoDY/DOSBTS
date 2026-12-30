//
//  GlucoseChartView.swift
//  DOSBTS
//

import Charts
import SwiftUI

// MARK: - ChartView

struct ChartView: View {
    // MARK: Internal

    @EnvironmentObject var store: DirectStore
    @EnvironmentObject var sheets: SheetCoordinator
    let selectedReportType: ReportType
    let onTapMarkerGroup: (ConsolidatedMarkerGroup) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch selectedReportType {
                case .glucose:
                    GlucoseChartContent
                case .timeInRange:
                    TimeInRangeReportView()
                case .statistics:
                    StatisticsReportView()
                case .labNight: LabNightView()
                }
            }
            .id(selectedReportType)
            // The new report slides in a little; Reduce Motion fades it.
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: DOSSpacing.sm)))
        }
        .animation(AnimationTokens.adapted(animation: AnimationTokens.easeReveal, reduceMotion: reduceMotion), value: selectedReportType)
    }

    // MARK: - Glucose Chart Content

    private var GlucoseChartContent: some View {
        VStack {
                    // Only on a past day: the buttons under the chart already show the zoom.
                    if let selectedDate = store.state.selectedDate {
                        Button {
                            store.dispatch(.setSelectedDate(selectedDate: nil))
                        } label: {
                            HStack(spacing: DOSSpacing.sm) {
                                Text(verbatim: selectedDate.toLocalDate())
                                    .foregroundStyle(AmberTheme.amber)
                                Text("SHOW TODAY")
                                    .foregroundStyle(AmberTheme.amberSoft)
                            }
                            .font(DOSTypography.caption)
                            .frame(maxWidth: .infinity, minHeight: 32)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }

                    // The unit is in the header, next to the reading.
                    let showsFood = hasFoodInRange
                    let showsHeartRate = store.state.showHeartRateOverlay && !store.state.heartRateSeries.isEmpty
                    if showsFood || showsHeartRate || !usualRangeBand.isEmpty {
                        HStack(spacing: DOSSpacing.sm) {
                            usualRangeLegend
                            Spacer()
                            if showsFood { foodLegend }
                            if showsHeartRate { heartRateLegend }
                        }
                        .padding(.horizontal, DOSSpacing.sm)
                    }

                    GeometryReader { chartAreaGeo in
                    // Adapts to the space actually available so the Overview VStack never
                    // overflows the screen when the treatment banner is inserted above.
                    let budget = ChartLaneBudget(available: chartAreaGeo.size.height, hasContext: hasContext)
                    ZStack(alignment: .topLeading) {
                        ScrollViewReader { scrollViewProxy in
                            ScrollView(.horizontal, showsIndicators: false) {
                                VStack(spacing: 0) {
                                    if store.state.markerLanePosition == .top, budget.showsInsulin {
                                        InsulinLaneView(
                                            doses: doseGroups,
                                            axis: timeAxis,
                                            isAboveChart: true,
                                            onTapGroup: onTapMarkerGroup
                                        )
                                    }

                                    if budget.showsMeals {
                                        MealLaneView(
                                            meals: mealGroups,
                                            axis: timeAxis,
                                            onTapGroup: onTapMarkerGroup
                                        )
                                    }

                                    glucoseChart
                                        // Room for the upper half of the scale's top number.
                                        .padding(.top, DOSSpacing.sm)
                                        // Leading: mmol/L labels are narrower, and centring would shift the curve off the lanes.
                                        .frame(width: timeAxis.totalWidth, height: budget.chartHeight, alignment: .leading)
                                    .onChange(of: store.state.sensorGlucoseValues) {
                                        scrollToEnd(scrollViewProxy: scrollViewProxy)

                                    }.onChange(of: store.state.bloodGlucoseValues) {
                                        scrollToEnd(scrollViewProxy: scrollViewProxy)

                                    }.onChange(of: store.state.insulinDeliveryValues.map(\.id)) {
                                        // Ids only: editing an entry must not scroll the chart away from it.
                                        scrollToEnd(scrollViewProxy: scrollViewProxy)

                                    }.onChange(of: store.state.chartZoomLevel) {
                                        scrollToEnd(scrollViewProxy: scrollViewProxy, force: true)

                                    }.onAppear {
                                        scrollToEnd(scrollViewProxy: scrollViewProxy)

                                    }.onTapGesture(count: 2) {
                                        showUnsmoothedValues = !showUnsmoothedValues
                                    }

                                    if budget.showsContext {
                                        ContextStripView(
                                            sleep: store.state.sleepSpans,
                                            exercise: store.state.exerciseEntryValues,
                                            axis: timeAxis
                                        )
                                    }

                                    if store.state.markerLanePosition == .bottom, budget.showsInsulin {
                                        InsulinLaneView(
                                            doses: doseGroups,
                                            axis: timeAxis,
                                            isAboveChart: false,
                                            onTapGroup: onTapMarkerGroup
                                        )
                                    }
                                } // VStack
                            }
                        }

                        if selectedSmoothSensorPoint != nil || selectedRawSensorPoint != nil || selectedBloodPoint != nil || selectedHeartRate != nil {
                            ChartSelectionTooltip(
                                selectedSmoothSensorPoint: selectedSmoothSensorPoint,
                                selectedRawSensorPoint: selectedRawSensorPoint,
                                selectedBloodPoint: selectedBloodPoint,
                                selectedHeartRate: selectedHeartRate,
                                showRawPoint: showUnsmoothedValues && store.state.showSmoothedGlucose,
                                showHeartRate: store.state.showHeartRateOverlay,
                                moment: selectedMoment,
                                showsSplitIOB: store.state.showSplitIOB
                            )
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
        }
    }

    @ViewBuilder
    private var usualRangeLegend: some View {
        if let label = UsualRangeBuilder.accessibilityLabel(for: usualRangeBand, glucoseUnit: store.state.glucoseUnit) {
            Text(verbatim: "▒ USUAL RANGE")
                .font(DOSTypography.mono(size: 9, weight: .medium))
                .foregroundStyle(AmberTheme.amberSoft)
                .accessibilityLabel(label)
        }
    }

    private var foodLegend: some View {
        Text(verbatim: "▒ FOOD LEFT · ESTIMATE")
            .font(DOSTypography.mono(size: 9, weight: .medium))
            .foregroundStyle(AmberTheme.amberSoft)
            .accessibilityLabel("The shape at the top is food still being absorbed. An estimate: 3 hours for most meals, 1 hour for sugar, 5 hours with much fat and protein.")
    }

    private var heartRateLegend: some View {
        HStack(spacing: 3) {
            Canvas { context, size in
                var path = Path()
                path.move(to: CGPoint(x: 0, y: size.height / 2))
                path.addLine(to: CGPoint(x: size.width, y: size.height / 2))
                context.stroke(path, with: .color(AmberTheme.cgaMagenta.opacity(0.4)),
                               style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            }
            .frame(width: 16, height: 8)
            Text("HR")
                .font(DOSTypography.mono(size: 9, weight: .medium))
                .foregroundStyle(AmberTheme.cgaMagenta.opacity(0.5))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Heart rate, in beats per minute on the glucose scale")
    }

    var glucoseChart: some View {
        let timeRange = timeAxis.timeRange
        let chartTop = chartTop

        return Chart {
            RectangleMark(
                yStart: .value("Low", alarmLow),
                yEnd: .value("High", alarmHigh)
            )
            .foregroundStyle(AmberTheme.cgaGreen.opacity(0.08))

            // Under everything that carries a number: limits, IOB, glucose, prediction.
            ForEach(usualRangeBand) { point in
                AreaMark(
                    x: .value("Time", point.time),
                    yStart: .value("Usual low", point.low),
                    yEnd: .value("Usual high", point.high),
                    series: .value("Series", "usual-range-\(point.run)")
                )
                .foregroundStyle(AmberTheme.amber.opacity(Config.usualRangeOpacity))
                // The legend speaks for the whole band.
                .accessibilityHidden(true)
            }

            RuleMark(y: .value("Lower limit", alarmLow))
                .foregroundStyle(AmberTheme.cgaRed)
                .lineStyle(Config.ruleStyle)

            RuleMark(y: .value("Upper limit", alarmHigh))
                .foregroundStyle(AmberTheme.cgaRed)
                .lineStyle(Config.ruleStyle)

            ForEach(glucoseSegments) { segment in
                ForEach(segment.points) { point in
                    LineMark(
                        x: .value("Time", point.time),
                        y: .value("Glucose", point.value),
                        series: .value("Series", segment.id)
                    )
                    .interpolationMethod(.monotone)
                    .foregroundStyle(segment.color)
                    .lineStyle(Config.smoothLineStyle)
                }

                // One reading alone makes no line.
                if segment.points.count == 1, let point = segment.points.first {
                    PointMark(x: .value("Time", point.time), y: .value("Glucose", point.value))
                        .symbolSize(Config.symbolSize)
                        .foregroundStyle(segment.color)
                }
            }

            // MARK: - Prediction projection line
            if let latest = store.state.latestSensorGlucose,
               let minuteChange = smoothedMinuteChange,
               Date().timeIntervalSince(latest.timestamp) < 5 * 60,
               store.state.selectedDate == nil
            {
                let currentGlucose = convertToRequired(mgdLValue: latest.glucoseValue)
                let predictedGlucose = predictedGlucose(from: latest, minuteChange: minuteChange)
                let endTime = latest.timestamp.addingTimeInterval(20 * 60)
                let predColor = AmberTheme.glucoseColor(forValue: Int(store.state.glucoseUnit == .mmolL ? predictedGlucose * 18.0182 : predictedGlucose), low: store.state.alarmLow, high: store.state.alarmHigh)

                LineMark(
                    x: .value("Time", latest.timestamp),
                    y: .value("Glucose", currentGlucose),
                    series: .value("Series", "prediction")
                )
                .foregroundStyle(predColor)
                .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 3]))

                LineMark(
                    x: .value("Time", endTime),
                    y: .value("Glucose", predictedGlucose),
                    series: .value("Series", "prediction")
                )
                .foregroundStyle(predColor)
                .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 3]))

                // Threshold crossing marker when prediction crosses alarmLow
                if minuteChange < 0 {
                    let currentMgdL = Double(latest.glucoseValue)
                    let alarmLowMgdL = Double(store.state.alarmLow)
                    if currentMgdL > alarmLowMgdL {
                        let minutesToCross = (alarmLowMgdL - currentMgdL) / minuteChange
                        if minutesToCross > 0, minutesToCross <= 20 {
                            let crossingTime = latest.timestamp.addingTimeInterval(minutesToCross * 60)
                            PointMark(
                                x: .value("Time", crossingTime),
                                y: .value("Glucose", alarmLow)
                            )
                            .symbol(.cross)
                            .symbolSize(80)
                            .foregroundStyle(AmberTheme.cgaRed)
                        }
                    }
                }
            }

            ForEach(bloodGlucoseSeries) { value in
                PointMark(
                    x: .value("Time", value.time),
                    y: .value("Glucose", value.value)
                )
                .symbolSize(Config.symbolSize)
                .foregroundStyle(AmberTheme.cgaRed)
            }

            // MARK: - IOB decay curve
            // Computed when doses change, so drop samples the range has moved past.
            // `risingInsulin` draws it while a dose rises.
            let iobSeries = iobBefore == nil ? iobSeries.filter { timeRange.contains($0.date) } : []
            if !iobSeries.isEmpty {
                let iobCeiling = IOBPoint.ceiling(iobSeries)
                let iobTop = ChartScale.iobTop(store.state.glucoseUnit)

                if store.state.showSplitIOB {
                    // Bottom layer: basal + correction IOB — sky blue. Basal
                    // is the constant background baseline, so it sits at the
                    // floor of the chart. `series:` is required so Charts
                    // treats this and the bolus layer above as two independent
                    // series; without it the two ForEach loops auto-group into
                    // one stack and only one renders.
                    ForEach(Array(iobSeries.enumerated()), id: \.offset) { _, point in
                        AreaMark(
                            x: .value("Time", point.date),
                            yStart: .value("Bottom", 0),
                            yEnd: .value("IOB", point.basal.map(from: 0...iobCeiling, to: 0...iobTop)),
                            series: .value("IOB Layer", "Basal")
                        )
                        .foregroundStyle(AmberTheme.iobBasal.opacity(InsulinRiseView.basalOpacity))
                        .interpolationMethod(.monotone)
                    }

                    // Top layer: meal/snack bolus IOB stacked above basal — warm green.
                    ForEach(Array(iobSeries.enumerated()), id: \.offset) { _, point in
                        AreaMark(
                            x: .value("Time", point.date),
                            yStart: .value("Bottom", point.basal.map(from: 0...iobCeiling, to: 0...iobTop)),
                            yEnd: .value("IOB", point.total.map(from: 0...iobCeiling, to: 0...iobTop)),
                            series: .value("IOB Layer", "Bolus")
                        )
                        .foregroundStyle(AmberTheme.iobBolus.opacity(InsulinRiseView.bolusOpacity))
                        .interpolationMethod(.monotone)
                    }
                } else {
                    ForEach(Array(iobSeries.enumerated()), id: \.offset) { _, point in
                        AreaMark(
                            x: .value("Time", point.date),
                            y: .value("IOB", point.total.map(from: 0...iobCeiling, to: 0...iobTop))
                        )
                        .foregroundStyle(AmberTheme.iobBolus.opacity(InsulinRiseView.totalOpacity))
                        .interpolationMethod(.monotone)
                    }
                }
            }

            if store.state.showHeartRateOverlay {
                let heartRateSeries = store.state.heartRateSeries.filter { timeRange.contains($0.0) }
                ForEach(heartRateSeries.indices, id: \.self) { index in
                    let point = heartRateSeries[index]
                    LineMark(
                        x: .value("Time", point.0),
                        y: .value("HR", scaledHR(point.1)),
                        series: .value("Series", "HeartRate")
                    )
                    .interpolationMethod(.monotone)
                    .foregroundStyle(AmberTheme.cgaMagenta.opacity(0.3))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }

                if let last = heartRateSeries.last,
                   Date().timeIntervalSince(last.0) < 10 * 60 {
                    PointMark(
                        x: .value("Time", last.0),
                        y: .value("HR", scaledHR(last.1))
                    )
                    .foregroundStyle(AmberTheme.cgaMagenta.opacity(0.7))
                    .symbolSize(30)
                    .annotation(position: .trailing, alignment: .leading, spacing: 4) {
                        Text("\(Int(last.1))")
                            .font(DOSTypography.caption)
                            .foregroundStyle(AmberTheme.cgaMagenta.opacity(0.7))
                    }
                }
            }

            if showUnsmoothedValues, store.state.showSmoothedGlucose {
                if !rawSensorGlucoseSeries.isEmpty {
                    ForEach(rawSensorGlucoseSeries) { value in
                        LineMark(
                            x: .value("Time", value.time),
                            y: .value("Glucose", value.value),
                            series: .value("Series", "Raw")
                        )
                        .interpolationMethod(.monotone)
                        .opacity(0.5)
                        .foregroundStyle(AmberTheme.amberDark)
                        .lineStyle(Config.rawLineStyle)
                    }
                }

                if let selectedPointInfo = selectedRawSensorPoint {
                    PointMark(
                        x: .value("Time", selectedPointInfo.time),
                        y: .value("Glucose", selectedPointInfo.value)
                    )
                    //.symbol(.square)
                    .opacity(0.75)
                    .symbolSize(Config.selectionSize)
                    .foregroundStyle(AmberTheme.amberDark)
                }
            }

            if let selectedPointInfo = selectedSmoothSensorPoint {
                PointMark(
                    x: .value("Time", selectedPointInfo.time),
                    y: .value("Glucose", selectedPointInfo.value)
                )
                .opacity(0.75)
                .symbolSize(Config.selectionSize)
                .foregroundStyle(AmberTheme.amberLight)
            }

            if let selectedPointInfo = selectedBloodPoint {
                PointMark(
                    x: .value("Time", selectedPointInfo.time),
                    y: .value("Glucose", selectedPointInfo.value)
                )
                //.symbol(.square)
                .opacity(0.75)
                .symbolSize(Config.selectionSize)
                .foregroundStyle(AmberTheme.cgaRed)
            }

        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour, count: labelEvery)) { _ in
                AxisGridLine(stroke: Config.axisStyle)
                AxisTick(length: 4, stroke: Config.tickStyle)
                    .foregroundStyle(AmberTheme.amberDark)
                AxisValueLabel(format: .dateTime.hour(.defaultDigits(amPM: .narrow)), anchor: .top)
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .stride(by: yAxisSteps)) { value in
                AxisGridLine(stroke: Config.axisStyle)

                if let glucoseValue = value.as(Double.self), glucoseValue > 0 {
                    AxisTick(length: 4, stroke: Config.tickStyle)
                        .foregroundStyle(AmberTheme.amberDark)
                    AxisValueLabel()
                        .font(DOSTypography.mono(size: 10))
                }
            }
        }
        .chartLegend(.hidden)
        .chartYScale(domain: 0...chartTop)
        // Exactly the range and width the lanes use, so a bar or chip sits under
        // its moment on the curve whatever marks or axis labels are drawn.
        .chartXScale(domain: timeRange)
        .chartPlotStyle { plot in
            plot
                .frame(width: timeAxis.plotWidth)
                .background {
                    ZStack {
                        foodShape
                        risingInsulin
                    }
                }
        }
        .id(Config.chartID)
        .task(id: mealToDrop) { if mealToDrop != nil { dropMeal() } }
        .task(id: dosesToRaise) { if !dosesToRaise.isEmpty { raiseDoses() } }
        .onChange(of: store.state.risingDoseIDs) { _, ids in
            if ids.isEmpty { iobBefore = nil }
        }
        .onChange(of: store.state.showSmoothedGlucose) {
            if shouldRefresh {
                DirectLog.info("onChange: sensorGlucoseValues")

                debounceSeriesMetadata()
                updateSensorSeries()
            }

        }.onChange(of: store.state.sensorGlucoseValues) {
            if shouldRefresh {
                DirectLog.info("onChange: sensorGlucoseValues")

                debounceSeriesMetadata()
                updateSensorSeries()
                // The IOB curve spans the loaded readings.
                updateIOBSeries()
                updateSmoothedMinuteChange()
                updateUsualRangeBand()
            }

        }.onChange(of: store.state.bloodGlucoseValues) {
            if shouldRefresh {
                DirectLog.info("onChange: bloodGlucoseValues")

                debounceSeriesMetadata()
                updateBloodSeries()
                updateIOBSeries()
                updateUsualRangeBand()
            }

        }.onChange(of: store.state.usualRange) {
            updateUsualRangeBand()

        }.onChange(of: store.state.insulinDeliveryValues) {
            if shouldRefresh {
                DirectLog.info("onChange: insulinDeliveryValues")

                debounceSeriesMetadata()
                updateEntryGroups()
            }

        }.onChange(of: store.state.iobDeliveries) {
            if shouldRefresh {
                DirectLog.info("onChange: iobDeliveries")
                updateIOBSeries()
            }

        }.onChange(of: store.state.bolusInsulinPreset) {
            if shouldRefresh {
                DirectLog.info("onChange: bolusInsulinPreset")
                updateIOBSeries()
            }

        }.onChange(of: store.state.basalDIAMinutes) {
            if shouldRefresh {
                DirectLog.info("onChange: basalDIAMinutes")
                updateIOBSeries()
            }

        }.onChange(of: store.state.mealEntryValues) {
            if shouldRefresh {
                DirectLog.info("onChange: mealEntryValues")

                debounceSeriesMetadata()
                updateEntryGroups()
            }

        }.onChange(of: store.state.chartZoomLevel) {
            if shouldRefresh {
                DirectLog.info("onChange: chartZoomLevel")

                // Marker groups are zoom-independent now (one group per marker);
                // zoom reactivity flows through updateSeriesMetadata() → seriesWidth
                // → lane totalWidth → the pixel-overlap consolidator (DMNC-1415).
                debounceSeriesMetadata()
            }

        }.onChange(of: store.state.showSmoothedGlucose) {
            showUnsmoothedValues = false

        }.onChange(of: store.state.selectedDate) {
            selectedSmoothSensorPoint = nil
            selectedRawSensorPoint = nil
            selectedBloodPoint = nil
            selectedHeartRate = nil

        }.onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
            if shouldRefresh {
                DirectLog.info("onChange: orientation")

                debounceSeriesMetadata()
            }

        }.onAppear {
            DirectLog.info("onAppear")

            updateSeriesMetadata()
            updateSensorSeries()
            updateBloodSeries()
            updateIOBSeries()
            updateSmoothedMinuteChange()
            updateEntryGroups()
            updateUsualRangeBand()

        }.chartOverlay { overlayProxy in
            GeometryReader { geometryProxy in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard let plotFrame = overlayProxy.plotFrame else { return }
                            let currentX = value.location.x - geometryProxy[plotFrame].origin.x

                            if let currentDate: Date = overlayProxy.value(atX: currentX) {
                                let rounded = currentDate.toRounded(on: 1, .minute)
                                let selectedSmoothSensorPoint = smoothSensorPointInfos[rounded]
                                let selectedRawSensorPoint = rawSensorPointInfos[rounded]
                                let selectedBloodPoint = bloodPointInfos[rounded]

                                if let selectedSmoothSensorPoint {
                                    self.selectedSmoothSensorPoint = selectedSmoothSensorPoint
                                }

                                self.selectedRawSensorPoint = selectedRawSensorPoint
                                self.selectedBloodPoint = selectedBloodPoint

                                // Search nearby minutes for heart rate (HR samples may not align exactly).
                                // Skip when the overlay is disabled — keeps the HR chip in the tooltip
                                // hidden and avoids the lookup work on every drag tick.
                                if store.state.showHeartRateOverlay {
                                    self.selectedHeartRate = heartRate(at: rounded)
                                }
                            }
                        }
                        .onEnded { dragValue in
                            let wasTap = abs(dragValue.translation.width) < 10 && abs(dragValue.translation.height) < 10

                            selectedSmoothSensorPoint = nil
                            selectedRawSensorPoint = nil
                            selectedBloodPoint = nil
                            selectedHeartRate = nil

                            guard wasTap else { return }
                        }
                    )
            }
        }
    }

    // MARK: Private

    private enum Config {
        static let chartID = "chart"
        static let cornerRadius: CGFloat = 20
        static let rangeCornerRadius: CGFloat = 2
        static let insulinSize: MarkDimension = 10
        static let symbolSize: CGFloat = 20
        static let selectionSize: CGFloat = 100
        static let mealSymbolSize: CGFloat = 120
        static let insulinSymbolSizeRange: ClosedRange<Double> = 30...160
        static let spacerWidth: CGFloat = 50
        static let lineStyle: StrokeStyle = .init(lineWidth: 3, lineCap: .round)
        static let smoothLineStyle: StrokeStyle = .init(lineWidth: 3.5, lineCap: .round)
        static let rawLineStyle: StrokeStyle = .init(lineWidth: 3, lineCap: .round)
        static let ruleStyle: StrokeStyle = .init(lineWidth: 1, dash: [2])
        static let gridStyle: StrokeStyle = .init(lineWidth: 1)
        static let dayStyle: StrokeStyle = .init(lineWidth: 1)
        static let axisStyle: StrokeStyle = .init(lineWidth: 0.3, dash: [2, 3])
        static let tickStyle: StrokeStyle = .init(lineWidth: 4)
        static let zoomLevels: [ZoomLevel] = [
            ZoomLevel(level: 3, name: LocalizedString("3h"), visibleHours: 3, labelEvery: 1),
            ZoomLevel(level: 6, name: LocalizedString("6h"), visibleHours: 6, labelEvery: 2),
            ZoomLevel(level: 12, name: LocalizedString("12h"), visibleHours: 12, labelEvery: 3),
            ZoomLevel(level: 24, name: LocalizedString("24h"), visibleHours: 24, labelEvery: 4)
        ]
        static let usualRangeOpacity: Double = 0.14
    }

    @State private var showUnsmoothedValues: Bool = false

    @State private var seriesWidth: CGFloat = 0
    @State private var smoothSensorGlucoseSeries: [GlucoseDatapoint] = []
    @State private var glucoseSegments: [GlucoseSegment] = []
    @State private var rawSensorGlucoseSeries: [GlucoseDatapoint] = []
    @State private var bloodGlucoseSeries: [GlucoseDatapoint] = []
    @State private var iobSeries: [IOBPoint] = []
    /// The curve without the doses that were just logged, until they have risen into it.
    @State private var iobBefore: [IOBPoint]?
    @State private var riseProgress: Double = 0

    @State private var smoothSensorPointInfos: [Date: GlucoseDatapoint] = [:]
    @State private var rawSensorPointInfos: [Date: GlucoseDatapoint] = [:]
    @State private var bloodPointInfos: [Date: GlucoseDatapoint] = [:]

    @State private var selectedSmoothSensorPoint: GlucoseDatapoint? = nil
    @State private var selectedRawSensorPoint: GlucoseDatapoint? = nil
    @State private var selectedBloodPoint: GlucoseDatapoint? = nil
    @State private var selectedHeartRate: Int? = nil

    /// One group per entry: the lanes merge what would overlap at this zoom (DMNC-1415).
    @State private var mealGroups: [ConsolidatedMarkerGroup] = []
    @State private var doseGroups: [ConsolidatedMarkerGroup] = []

    @State private var smoothedMinuteChange: Double? = nil

    /// How far the meal that was just logged has dropped in.
    @State private var dropProgress: Double = 0

    /// Empty unless the setting is on and enough days are behind it.
    @State private var usualRangeBand: [UsualRangePoint] = []

    private let calculationQueue = DispatchQueue(label: "libre-direct.chart-calculation", qos: .utility)

    @State private var metadataDebounceTask: DispatchWorkItem? = nil

    private func debounceSeriesMetadata() {
        metadataDebounceTask?.cancel()
        let task = DispatchWorkItem { updateSeriesMetadata() }
        metadataDebounceTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(100), execute: task)
    }

    private var timeAxis: ChartTimeAxis {
        ChartTimeAxis(totalWidth: max(0, screenWidth, seriesWidth), timeRange: visibleRange)
    }

    private var visibleRange: ClosedRange<Date> {
        ChartTimeAxis.range(
            first: firstTimestamp,
            last: lastTimestamp,
            selectedDate: store.state.selectedDate,
            visibleHours: zoomLevel?.visibleHours ?? 24,
            now: Date()
        )
    }

    private var screenWidth: CGFloat {
        // Clamp to 0: pre-scene cold launch returns 0 for UIScreen.screenWidth,
        // which would cache into seriesWidth @State and stick there.
        // Full width: the chart is full-bleed since the HIG wave; the old -40
        // (20pt padding per side) left a 40pt dead strip right of the y-axis.
        max(0, UIScreen.screenWidth)
    }

    private var yAxisSteps: Double {
        if store.state.glucoseUnit == .mmolL {
            return 3
        }

        return 50
    }

    private var zoomLevel: ZoomLevel? {
        if let zoomLevel = Config.zoomLevels.first(where: { $0.level == store.state.chartZoomLevel }) {
            return zoomLevel
        }

        return Config.zoomLevels.first
    }

    private var labelEvery: Int {
        if let zoomLevel = zoomLevel {
            return zoomLevel.labelEvery
        }

        return 1
    }

    private var chartTop: Double {
        var values = smoothSensorGlucoseSeries.map(\.value) + bloodGlucoseSeries.map(\.value) + usualRangeBand.map(\.high)
        values.append(alarmHigh)
        if showUnsmoothedValues { values += rawSensorGlucoseSeries.map(\.value) }
        if store.state.showHeartRateOverlay { values += store.state.heartRateSeries.map { scaledHR($0.1) } }
        if let latest = store.state.latestSensorGlucose, let smoothedMinuteChange, store.state.selectedDate == nil {
            values.append(predictedGlucose(from: latest, minuteChange: smoothedMinuteChange))
        }
        return ChartScale.top(for: values, glucoseUnit: store.state.glucoseUnit)
    }

    /// Where the dashed line ends, 20 minutes on. Not below the axis.
    private func predictedGlucose(from latest: SensorGlucose, minuteChange: Double) -> Double {
        let change = minuteChange * 20 * (store.state.glucoseUnit == .mmolL ? 1 / 18.0182 : 1)
        return max(0, convertToRequired(mgdLValue: latest.glucoseValue) + change)
    }

    private var selectedMoment: ChartMoment? {
        (selectedSmoothSensorPoint ?? selectedBloodPoint).map {
            ChartMoment.at(
                $0.time,
                meals: absorbingMeals,
                deliveries: store.state.iobDeliveries,
                bolusModel: ExponentialInsulinModel.bolus(preset: store.state.bolusInsulinPreset),
                basalModel: ExponentialInsulinModel.basal(diaMinutes: store.state.basalDIAMinutes)
            )
        }
    }

    // MARK: Food and context (DMNC-1888)

    private var absorbingMeals: [MealEntry] { store.state.mealLeadIn + store.state.mealEntryValues }

    private var hasFoodInRange: Bool {
        let range = timeAxis.timeRange
        return absorbingMeals.carbPortions.contains {
            $0.time < range.upperBound && $0.time.addingTimeInterval($0.duration) > range.lowerBound
        }
    }

    /// The meal waits out of sight until it drops in, so it isn't there twice.
    private var foodShape: some View {
        let dropID = reduceMotion ? nil : store.state.droppingMealID
        let waiting = absorbingMeals.first { $0.id == dropID }
        return FoodShapeView(
            portions: absorbingMeals.filter { $0.id != waiting?.id }.carbPortions,
            dropping: waiting.flatMap { [$0].carbPortions.first },
            dropProgress: dropProgress,
            axis: timeAxis
        )
    }

    /// Only once the chart can be seen: a meal is logged in a sheet, and from any tab.
    private var isInSight: Bool {
        sheets.activeSheet == nil
            && store.state.selectedView == DirectConfig.overviewViewTag
            && store.state.appState == .active
    }

    private var mealToDrop: UUID? { isInSight ? store.state.droppingMealID : nil }

    private func dropMeal() {
        guard !reduceMotion else {
            store.dispatch(.mealDropPlayed)
            return
        }
        dropProgress = 0
        // The sheet needs a moment to get out of the way.
        withAnimation(AnimationTokens.loggedEntry.delay(AnimationTokens.durationLong)) {
            dropProgress = 1
        } completion: {
            store.dispatch(.mealDropPlayed)
            dropProgress = 0
        }
    }

    @ViewBuilder
    private var risingInsulin: some View {
        if let iobBefore, let dose = store.state.iobDeliveries.last(where: { store.state.risingDoseIDs.contains($0.id) }) {
            let range = timeAxis.timeRange
            InsulinRiseView(
                before: iobBefore.filter { range.contains($0.date) },
                after: iobSeries.filter { range.contains($0.date) },
                doseTime: dose.starts,
                isBasal: dose.type == .basal,
                isSplit: store.state.showSplitIOB,
                progress: riseProgress,
                axis: timeAxis,
                share: ChartScale.iobTop(store.state.glucoseUnit) / chartTop
            )
        }
    }

    private var dosesToRaise: Set<UUID> { isInSight && iobBefore != nil ? store.state.risingDoseIDs : [] }

    private func raiseDoses() {
        let doses = dosesToRaise
        riseProgress = 0
        withAnimation(AnimationTokens.loggedEntry.delay(AnimationTokens.durationLong)) {
            riseProgress = 1
        } completion: {
            // Another dose may have been logged in the meantime.
            guard store.state.risingDoseIDs == doses else { return }
            iobBefore = nil
            riseProgress = 0
            store.dispatch(.doseRisePlayed)
        }
    }

    private var hasContext: Bool {
        let range = timeAxis.timeRange
        return store.state.sleepSpans.contains { $0.start < range.upperBound && $0.end > range.lowerBound }
            || store.state.exerciseEntryValues.contains { $0.startTime < range.upperBound && $0.endTime > range.lowerBound }
    }

    private var alarmLow: Double {
        convertToRequired(mgdLValue: store.state.alarmLow)
    }

    private var alarmHigh: Double {
        convertToRequired(mgdLValue: store.state.alarmHigh)
    }

    private func scaledHR(_ bpm: Double) -> Double {
        // Plot the actual BPM on the same Y axis the glucose line uses, so
        // an HR of 80 lands at the same height as a glucose of 80 mg/dL.
        // For mmol/L users, convert through the same path the glucose values
        // take (80 mg/dL → 4.4 mmol/L) so the line stays on the visible axis.
        convertToRequired(mgdLValue: Int(bpm.rounded()))
    }

    private var shouldRefresh: Bool {
        store.state.appState == .active
    }

    private var firstTimestamp: Date? {
        let dates = [store.state.sensorGlucoseValues.first?.timestamp, store.state.bloodGlucoseValues.first?.timestamp]
            .compactMap { $0 }
            .sorted(by: { $0 < $1 })

        return dates.first
    }

    private var lastTimestamp: Date? {
        let dates = [store.state.sensorGlucoseValues.last?.timestamp, store.state.bloodGlucoseValues.last?.timestamp]
            .compactMap { $0 }
            .sorted(by: { $0 > $1 })

        return dates.first
    }

    private func convertToRequired(mgdLValue: Int) -> Double {
        if store.state.glucoseUnit == .mmolL {
            return mgdLValue.toMmolL()
        }

        return mgdLValue.toDouble()
    }

    private func scrollToStart(scrollViewProxy: ScrollViewProxy, force: Bool = false) {
        scrollTo(scrollViewProxy: scrollViewProxy, force: force, anchor: .leading)
    }

    private func scrollToEnd(scrollViewProxy: ScrollViewProxy, force: Bool = false) {
        scrollTo(scrollViewProxy: scrollViewProxy, force: force, anchor: .trailing)
    }

    private func scrollTo(scrollViewProxy: ScrollViewProxy, force: Bool = false, anchor: UnitPoint) {
        if selectedSmoothSensorPoint == nil || force {
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(250)) {
                scrollViewProxy.scrollTo(Config.chartID, anchor: anchor)
            }

            if force {
                selectedSmoothSensorPoint = nil
                selectedRawSensorPoint = nil
                selectedBloodPoint = nil
            }
        }
    }

    private func updateSeriesMetadata() {
        DirectLog.info("updateSeriesMetadata()")

        if let firstTimestamp = firstTimestamp,
           let lastTimestamp = lastTimestamp,
           let zoomLevel = zoomLevel
        {
            let minuteWidth = (screenWidth / CGFloat(zoomLevel.visibleHours * 60))
            let chartMinutes = CGFloat((lastTimestamp.timeIntervalSince1970 - firstTimestamp.timeIntervalSince1970) / 60)
            let seriesWidth = CGFloat(minuteWidth * chartMinutes)

            if self.seriesWidth != seriesWidth {
                self.seriesWidth = seriesWidth
            }
        }
    }

    private func updateSensorSeries() {
        DirectLog.info("updateSensorSeries()")

        // Snapshot store.state on the main actor before crossing the queue
        // boundary. Reading @Published state from a background queue is not
        // strict-concurrency-clean and would surface as a Sendable warning
        // under Swift 6 strict mode.
        let showSmoothedGlucose = store.state.showSmoothedGlucose
        let sensorGlucoseValues = store.state.sensorGlucoseValues
        let smoothThreshold = store.state.smoothThreshold

        calculationQueue.async {
            var smoothSensorPointInfos: [Date: GlucoseDatapoint] = [:]
            var rawSensorPointInfos: [Date: GlucoseDatapoint] = [:]

            let smoothSensorGlucoseSeries = DirectConfig.showSmoothedGlucose && showSmoothedGlucose
                ? populateSmoothValues(glucoseValues: sensorGlucoseValues)
                : populateValues(glucoseValues: sensorGlucoseValues)
            smoothSensorGlucoseSeries.forEach { value in
                if smoothSensorPointInfos[value.time] == nil {
                    smoothSensorPointInfos[value.time] = value
                }
            }

            let rawSensorGlucoseSeries = showSmoothedGlucose
                ? populateValues(glucoseValues: sensorGlucoseValues.filter {
                    $0.timestamp < smoothThreshold
                })
                : []
            rawSensorGlucoseSeries.forEach { value in
                if rawSensorPointInfos[value.time] == nil {
                    rawSensorPointInfos[value.time] = value
                }
            }

            let segments = segmentGlucoseSeries(smoothSensorGlucoseSeries)

            DispatchQueue.main.async {
                self.smoothSensorGlucoseSeries = smoothSensorGlucoseSeries
                self.glucoseSegments = segments
                self.smoothSensorPointInfos = smoothSensorPointInfos

                self.rawSensorGlucoseSeries = rawSensorGlucoseSeries
                self.rawSensorPointInfos = rawSensorPointInfos
            }
        }
    }

    private func updateBloodSeries() {
        DirectLog.info("updateBloodSeries()")

        let bloodGlucoseValues = store.state.bloodGlucoseValues

        calculationQueue.async {
            var bloodPointInfos: [Date: GlucoseDatapoint] = [:]
            let bloodGlucoseSeries = populateValues(glucoseValues: bloodGlucoseValues)
            bloodGlucoseSeries.forEach { value in
                if bloodPointInfos[value.time] == nil {
                    bloodPointInfos[value.time] = value
                }
            }

            DispatchQueue.main.async {
                self.bloodGlucoseSeries = bloodGlucoseSeries
                self.bloodPointInfos = bloodPointInfos
            }
        }
    }

    private func updateIOBSeries() {
        DirectLog.info("updateIOBSeries()")

        // Snapshot all needed state up front. Building the bolus/basal
        // models on the main actor keeps the factory (which reads enum +
        // Int values) off the background queue too.
        let bolusModel = ExponentialInsulinModel.bolus(preset: store.state.bolusInsulinPreset)
        let basalModel = ExponentialInsulinModel.basal(diaMinutes: store.state.basalDIAMinutes)
        let iobDeliveries = store.state.iobDeliveries
        let firstTS = firstTimestamp
        // Today on to the edge of the chart, like the food: a dose logged now shows at once.
        let lastTS = store.state.selectedDate == nil ? lastTimestamp?.addingTimeInterval(20 * 60) : lastTimestamp
        let rising = reduceMotion ? [] : store.state.risingDoseIDs
        let hasRising = iobDeliveries.contains { rising.contains($0.id) }

        calculationQueue.async {
            func curve(_ deliveries: [InsulinDelivery]) -> [IOBPoint] {
                guard let first = firstTS, let last = lastTS else { return [] }
                // 1-minute sampling smooths visible step transitions when a
                // new bolus is delivered between two adjacent samples
                // (5-min sampling produced visible "cuts" in the area chart).
                return stride(from: first, through: last, by: 60).map { date in
                    let iob = computeIOB(deliveries: deliveries, bolusModel: bolusModel, basalModel: basalModel, at: date)
                    return IOBPoint(date: date, total: iob.total, basal: iob.correctionBasalIOB)
                }
            }
            let iobPoints = iobDeliveries.isEmpty ? [] : curve(iobDeliveries)
            let before = hasRising ? curve(iobDeliveries.filter { !rising.contains($0.id) }) : nil

            DispatchQueue.main.async {
                self.iobSeries = iobPoints
                self.iobBefore = store.state.risingDoseIDs.isEmpty ? nil : before
            }
        }
    }

    private func updateEntryGroups() {
        let meals = store.state.mealEntryValues.map { meal in
            EventMarker(
                id: "meal-\(meal.id.uuidString)",
                time: meal.timestamp,
                type: .meal,
                label: meal.carbsGrams.map { "\(Int($0.rounded()))g" } ?? "?g",
                rawValue: meal.carbsGrams ?? 0,
                sourceID: meal.id,
                name: meal.mealDescription,
                isUnquantified: meal.carbsGrams == nil
            )
        }
        // A basal dose is loaded for as long as it lasts, also one from before the chart.
        let loadedFrom = DayLog.loadedFrom(selectedDate: store.state.selectedDate)
        let doses = store.state.insulinDeliveryValues.filter { $0.starts >= loadedFrom }.map { dose in
            EventMarker(
                id: "insulin-\(dose.id.uuidString)",
                time: dose.starts,
                type: dose.type.markerType,
                label: "\(dose.units.asInsulin())U",
                rawValue: dose.units,
                sourceID: dose.id
            )
        }
        func groups(_ markers: [EventMarker]) -> [ConsolidatedMarkerGroup] {
            markers
                .sorted { $0.time < $1.time }
                .map { ConsolidatedMarkerGroup(id: "group-\($0.id)", time: $0.time, markers: [$0]) }
        }
        mealGroups = groups(meals)
        doseGroups = groups(doses)
    }

    private func updateSmoothedMinuteChange() {
        // The alarm's own slope, so the line and the "Trending Low" alarm agree.
        smoothedMinuteChange = predictedSlope(store.state.recentSensorGlucose)
    }

    /// A handful of points per day, built once per new reading, never in `body`.
    private func updateUsualRangeBand() {
        guard let evidence = store.state.usualRange, let firstTimestamp, let lastTimestamp else {
            if !usualRangeBand.isEmpty { usualRangeBand = [] }
            return
        }
        usualRangeBand = UsualRangeBuilder.build(
            evidence: evidence,
            from: firstTimestamp,
            to: lastTimestamp,
            glucoseUnit: store.state.glucoseUnit,
            ceiling: ChartScale.full(store.state.glucoseUnit)
        )
    }

    /// The samples are hourly averages, dated at the start of their hour.
    private func heartRate(at date: Date) -> Int? {
        store.state.heartRateSeries
            .last { $0.0 <= date && date.timeIntervalSince($0.0) < 3600 }
            .map { Int($0.1) }
    }

    private func populateValues(glucoseValues: [InsulinDelivery]) -> [InsulinDatapoint] {
        glucoseValues.map { value in
            value.toDatapoint(minDate: visibleRange.lowerBound, maxDate: visibleRange.upperBound)
        }
        .compactMap { $0 }
    }

    private func populateValues(glucoseValues: [BloodGlucose]) -> [GlucoseDatapoint] {
        glucoseValues.map { value in
            value.toDatapoint(glucoseUnit: store.state.glucoseUnit, alarmLow: store.state.alarmLow, alarmHigh: store.state.alarmHigh)
        }
        .compactMap { $0 }
    }

    private func populateValues(glucoseValues: [SensorGlucose]) -> [GlucoseDatapoint] {
        return glucoseValues.map { value in
            value.toDatapoint(glucoseUnit: store.state.glucoseUnit, alarmLow: store.state.alarmLow, alarmHigh: store.state.alarmHigh)
        }.compactMap { $0 }
    }

    private func populateSmoothValues(glucoseValues: [SensorGlucose]) -> [GlucoseDatapoint] {
        return glucoseValues.map { value in
            if value.timestamp < store.state.smoothThreshold {
                return value.toSmoothDatapoint(glucoseUnit: store.state.glucoseUnit, alarmLow: store.state.alarmLow, alarmHigh: store.state.alarmHigh)
            }

            return value.toDatapoint(glucoseUnit: store.state.glucoseUnit, alarmLow: store.state.alarmLow, alarmHigh: store.state.alarmHigh)
        }.compactMap { $0 }
    }
}

/// A free function, because inside `ChartView` the name means its own property.
private func predictedSlope(_ readings: [SensorGlucose]) -> Double? {
    smoothedMinuteChange(of: readings)
}

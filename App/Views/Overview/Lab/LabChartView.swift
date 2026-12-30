//
//  LabChartView.swift
//  DOSBTS
//
//  Chart Lab (DMNC-1500) native chart platform, drawn for LAB: NIGHT. Mirrors the
//  shipping GLUCOSE chart's marks over one fixed window, and adds the instrument
//  cursors: a scrub cursor that persists after release, an A→B range with a fixed
//  readout strip, and detent haptics.
//
//  Deliberately NOT a copy of ChartView: no marker lane, no content-width zoom,
//  no prediction line, no raw-trace toggle. The shipping chart body is untouched.
//
//  The interaction logic lives in `LabCursorState` / `LabChartMath` / `LabDetent`
//  so it is pinned by tests rather than only by eye; this file forwards events in
//  and renders what comes back.
//
//  Nothing in the lab is dosing advice.
//

import Charts
import SwiftUI

// MARK: - LabChartView

struct LabChartView: View {
    // MARK: Internal

    @EnvironmentObject var store: DirectStore

    /// Mark-sets this lab tab layers on.
    let overlays: Set<ChartLabOverlay>

    /// The snapshot to draw, over its own interval (DMNC-1506). The visible domain is
    /// the whole window: a night is a thing you look at, not a thing you scroll through.
    let inputs: LabChartInputs

    var body: some View {
        VStack(spacing: 0) {
            LabDayPager()

            unitRow

            GeometryReader { geo in
                plotArea(height: LabChartMath.chartHeight(
                    available: geo.size.height,
                    minimum: Config.minHeight,
                    maximum: Config.maxHeight
                ))
                .onAppear { plotWidth = geo.size.width }
                .onChange(of: geo.size.width) { plotWidth = geo.size.width }
            }
            // The chart can compress, but never past its floor — otherwise a
            // short available height (treatment banner mounted) eats into the
            // readout strip instead (swiftui-vstack-overflow-sinks-safeareainset).
            .frame(minHeight: Config.minHeight)

            LabReadoutStrip(
                series: series,
                cursor: cursors.cursor,
                range: cursors.range,
                glucoseUnit: store.state.glucoseUnit,
                pinnedHeight: Config.readoutHeight,
                onClear: { cursors.clear() }
            )
            .padding(.horizontal, DOSSpacing.sm)
            .padding(.top, DOSSpacing.xs)
        }
        .onAppear { rebuild() }
        .onChange(of: inputs) { rebuild() }
        .onChange(of: store.state.selectedDate) {
            // Another day's numbers under a cursor the user placed on this one
            // would read as `n=0 · G —` with nothing visible to explain it.
            cursors.clear()
            lastDetentKey = nil
        }
    }

    // MARK: Private

    private enum Config {
        /// Shipping chart height (250) plus the 60 pt marker-lane budget this
        /// chart does not spend.
        static let maxHeight: CGFloat = 310
        static let minHeight: CGFloat = 140
        /// PINNED — the readout must never change height between its states
        /// (branch-height learning: swiftui-viewbuilder-branch-height-mismatch).
        static let readoutHeight: CGFloat = 64
        static let selectionSymbolSize: CGFloat = 100
        static let bloodSymbolSize: CGFloat = 20
        static let heartRateSymbolSize: CGFloat = 30
        static let smoothLineStyle: StrokeStyle = .init(lineWidth: 3.5, lineCap: .round)
        static let ruleStyle: StrokeStyle = .init(lineWidth: 1, dash: [2])
        static let cursorStyle: StrokeStyle = .init(lineWidth: 1, dash: [3, 3])
        static let axisStyle: StrokeStyle = .init(lineWidth: 0.3, dash: [2, 3])
        static let tickStyle: StrokeStyle = .init(lineWidth: 4)
        /// A cursor within this of an event is "on" it, for the detent tick.
        static let detentWindow: TimeInterval = 2 * 60
        /// Two presses closer together than this ON SCREEN are a re-scrub, not
        /// an A→B measurement.
        static let minRangePoints: CGFloat = 12
        /// Shorter than this, with no movement, is a tap (clear) — not a scrub.
        static let tapMaxDuration: TimeInterval = 0.35
        static let tapMaxDistance: CGFloat = 10
        /// The FIRST and LAST hour labels are the two numbers that name the window
        /// (20:00 → 10:00), so they get the room to render whole.
        static let plotSideInset: CGFloat = 22
    }

    @State private var series: LabChartSeries = .empty
    /// `chartXSelection(value:)` — non-nil while the finger is down, nil on release.
    @State private var liveSelection: Date? = nil
    /// What actually renders: survives the release.
    @State private var cursors = LabCursorState()

    @State private var scrollPosition: Date = Date()
    @State private var lastDetentKey: String? = nil
    /// When the current press began, so a tap can be told from a scrub.
    @State private var pressStartedAt: Date? = nil
    @State private var plotWidth: CGFloat = 0

    /// `static` so rebuilds serialise on ONE queue: a `let` on a `View` struct
    /// allocates a fresh queue for every instance SwiftUI makes.
    private static let calculationQueue = DispatchQueue(label: "dosbts.lab-chart-calculation", qos: .utility)

    // MARK: Layout

    private var unitRow: some View {
        HStack(spacing: DOSSpacing.xs) {
            Spacer()
            Text(store.state.glucoseUnit.localizedDescription)
                .font(DOSTypography.mono(size: 9, weight: .medium))
                .foregroundStyle(AmberTheme.amberSoft)
        }
        .padding(.horizontal, DOSSpacing.xs)
        .padding(.bottom, DOSSpacing.xxs)
    }

    @ViewBuilder
    private func plotArea(height: CGFloat) -> some View {
        if series.isEmpty {
            // The window is known up front, so "no rows" is a fact about it, not a
            // load still in flight: a pulse here would spin forever.
            emptyState
                .frame(maxWidth: .infinity)
                .frame(height: height)
        } else {
            chart
                .frame(height: height)
                .accessibilityLabel("Lab chart")
        }
    }

    private var emptyState: some View {
        VStack {
            Spacer()
            VStack(alignment: .leading, spacing: DOSSpacing.xxs) {
                Text("NO READINGS TO PLOT")
                    .font(DOSTypography.bodySmall)
                    .foregroundStyle(AmberTheme.cgaCyan)
                Text(emptyCaption)
                    .font(DOSTypography.caption)
                    .foregroundStyle(AmberTheme.amberSoft)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .dosCard(.info)
            .padding(.horizontal, DOSSpacing.sm)
            Spacer()
        }
    }

    /// Names the window it found nothing in: that is the informative part.
    private var emptyCaption: String {
        guard let window = inputs.domainOverride else { return "n=\(series.readingCount)" }
        return "n=\(series.readingCount) · \(window.start.toLocalTime()) → \(window.end.toLocalTime())"
    }

    // MARK: Chart

    private var chart: some View {
        Chart {
            // MARK: In-range band
            RectangleMark(
                yStart: .value("Low", alarmLow),
                yEnd: .value("High", alarmHigh)
            )
            .foregroundStyle(AmberTheme.cgaGreen.opacity(0.08))

            // MARK: Lab overlays (under-layer)
            ForEach(sortedOverlays, id: \.self) { overlay in
                LabOverlayMarks.marks(for: overlay, series: series, yMax: yMax)
            }

            // MARK: Limit rules
            RuleMark(y: .value("Lower limit", alarmLow))
                .foregroundStyle(AmberTheme.cgaRed)
                .lineStyle(Config.ruleStyle)

            RuleMark(y: .value("Upper limit", alarmHigh))
                .foregroundStyle(AmberTheme.cgaRed)
                .lineStyle(Config.ruleStyle)

            // MARK: Glucose trace
            ForEach(series.glucoseSegments) { segment in
                ForEach(segment.points) { point in
                    LineMark(
                        x: .value("Time", point.time),
                        y: .value("Glucose", point.value),
                        series: .value("Series", segment.id)
                    )
                    .interpolationMethod(.monotone)
                    .foregroundStyle(segment.level.color)
                    .lineStyle(Config.smoothLineStyle)
                }

                // One reading alone makes no line.
                if segment.points.count == 1, let point = segment.points.first {
                    PointMark(x: .value("Time", point.time), y: .value("Glucose", point.value))
                        .symbolSize(Config.bloodSymbolSize)
                        .foregroundStyle(segment.level.color)
                }
            }

            // MARK: Manual blood glucose
            ForEach(series.bloodGlucose) { value in
                PointMark(
                    x: .value("Time", value.time),
                    y: .value("Glucose", value.value)
                )
                .symbolSize(Config.bloodSymbolSize)
                .foregroundStyle(AmberTheme.cgaRed)
            }

            // MARK: Basal bars
            ForEach(series.insulin.filter { $0.type == .basal }) { value in
                RectangleMark(
                    xStart: .value("Starts", value.starts),
                    xEnd: .value("Ends", value.ends),
                    yStart: .value("Units", 0),
                    yEnd: .value("Units", value.value.map(from: 0...20, to: 0...alarmLow))
                )
                .opacity(0.25)
                .annotation(position: .overlay, alignment: .bottom) {
                    Text(value.value.asInsulin())
                        .foregroundStyle(AmberTheme.amberSoft)
                        .padding(.horizontal, 2.5)
                        .background(AmberTheme.dosBlack.opacity(0.5))
                        .bold()
                        .font(DOSTypography.caption)
                }
                // amberSoft, matching the basal/insulin chip colour (EventMarkerType.basal).
                .foregroundStyle(AmberTheme.amberSoft)
            }

            // MARK: IOB decay curve
            if !series.iob.isEmpty {
                let iobCeiling = max(series.iob.map(\.total).max() ?? 1.0, 1.0)

                if store.state.showSplitIOB {
                    // `series:` is load-bearing — without it the two ForEach
                    // loops auto-group into one stack and only one renders
                    // (ChartView.swift:286-289).
                    ForEach(Array(series.iob.enumerated()), id: \.offset) { _, point in
                        AreaMark(
                            x: .value("Time", point.date),
                            yStart: .value("Bottom", 0),
                            yEnd: .value("IOB", point.corrBasal.map(from: 0...iobCeiling, to: 0...alarmLow)),
                            series: .value("IOB Layer", "Basal")
                        )
                        .foregroundStyle(AmberTheme.iobBasal.opacity(0.85))
                        .interpolationMethod(.monotone)
                    }

                    ForEach(Array(series.iob.enumerated()), id: \.offset) { _, point in
                        AreaMark(
                            x: .value("Time", point.date),
                            yStart: .value("Bottom", point.corrBasal.map(from: 0...iobCeiling, to: 0...alarmLow)),
                            yEnd: .value("IOB", point.total.map(from: 0...iobCeiling, to: 0...alarmLow)),
                            series: .value("IOB Layer", "Bolus")
                        )
                        .foregroundStyle(AmberTheme.iobBolus.opacity(0.7))
                        .interpolationMethod(.monotone)
                    }
                } else {
                    ForEach(Array(series.iob.enumerated()), id: \.offset) { _, point in
                        AreaMark(
                            x: .value("Time", point.date),
                            y: .value("IOB", point.total.map(from: 0...iobCeiling, to: 0...alarmLow))
                        )
                        .foregroundStyle(AmberTheme.iobBolus.opacity(0.4))
                        .interpolationMethod(.monotone)
                    }
                }
            }

            // MARK: Exercise strip
            ForEach(series.exercise) { exercise in
                RectangleMark(
                    xStart: .value("Start", exercise.startTime),
                    xEnd: .value("End", exercise.endTime),
                    yStart: .value("Bottom", yMax),
                    yEnd: .value("Top", yMax * 0.95)
                )
                .foregroundStyle(AmberTheme.cgaCyan.opacity(0.3))
            }

            // MARK: Heart rate
            // Gated by the SERIES, not the setting, so the night window can
            // force it on without drawing a second line from the overlay arm.
            if series.showsHeartRate {
                ForEach(series.heartRate.indices, id: \.self) { index in
                    let point = series.heartRate[index]
                    LineMark(
                        x: .value("Time", point.time),
                        y: .value("HR", scaledHR(point.bpm)),
                        series: .value("Series", "HeartRate")
                    )
                    .interpolationMethod(.monotone)
                    .foregroundStyle(AmberTheme.cgaMagenta.opacity(0.3))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }

                if let last = series.heartRate.last,
                   Date().timeIntervalSince(last.time) < 10 * 60 {
                    PointMark(
                        x: .value("Time", last.time),
                        y: .value("HR", scaledHR(last.bpm))
                    )
                    .foregroundStyle(AmberTheme.cgaMagenta.opacity(0.7))
                    .symbolSize(Config.heartRateSymbolSize)
                    .annotation(position: .trailing, alignment: .leading, spacing: 4) {
                        Text("\(Int(last.bpm))")
                            .font(DOSTypography.caption)
                            .foregroundStyle(AmberTheme.cgaMagenta.opacity(0.7))
                    }
                }
            }

            // MARK: Instrument cursors
            if let range = cursors.range {
                RectangleMark(
                    xStart: .value("A", range.lowerBound),
                    xEnd: .value("B", range.upperBound),
                    yStart: .value("Bottom", 0),
                    yEnd: .value("Top", yMax)
                )
                .foregroundStyle(AmberTheme.surfaceTint)

                cursorRule(at: range.lowerBound, label: "A \(range.lowerBound.toLocalTime())")
                cursorRule(at: range.upperBound, label: "B \(range.upperBound.toLocalTime())")
                cursorPoint(at: range.lowerBound)
                cursorPoint(at: range.upperBound)
            } else if let cursor = cursors.cursor {
                cursorRule(at: cursor, label: cursor.toLocalTime())
                cursorPoint(at: cursor)
            }
        }
        .chartXScale(domain: series.domainStart...series.domainEnd)
        .chartYScale(domain: 0...yMax)
        .chartScrollableAxes(.horizontal)
        .chartXVisibleDomain(length: visibleDuration)
        .chartScrollPosition(x: $scrollPosition)
        .chartScrollTargetBehavior(.valueAligned(matching: DateComponents(minute: 0)))
        // ONLY the value selection. A range binding here would be dead wiring
        // that fights the two-press promotion below — A→B is built from two
        // sticky presses, which is also the interaction the spec describes.
        .chartXSelection(value: $liveSelection)
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour, count: labelEvery)) { _ in
                AxisGridLine(stroke: Config.axisStyle)
                AxisTick(length: 4, stroke: Config.tickStyle)
                    .foregroundStyle(AmberTheme.amberDark)
                // The labels are hours apart and cannot collide with each other —
                // the only thing they "collide" with is the plot frame, and Charts
                // resolves that by dropping the two that NAME the window.
                AxisValueLabel(
                    format: .dateTime.hour(.defaultDigits(amPM: .narrow)),
                    anchor: .top,
                    collisionResolution: .disabled
                )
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
        // A little horizontal room so the edge hour labels are not clipped by
        // the chart frame. No TOP inset: the chart's height budget is fixed, so
        // insetting the plot downwards pushes the x-axis labels out of frame —
        // the cursor labels get their headroom from `overflowResolution` instead.
        .chartPlotStyle { plotArea in
            plotArea.padding(.horizontal, Config.plotSideInset)
        }
        // Simultaneous, so it never starves the scroll or the selection gesture.
        // A quick tap on empty plot clears the cursors; a press-and-hold (which
        // IS the scrub gesture) deliberately does not.
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    // The first event of a gesture carries no translation. Keying
                    // off it means a gesture the scroll view CANCELS (no .onEnded,
                    // so no reset) cannot strand a stale timestamp and kill
                    // tap-to-clear until the next completed gesture.
                    if value.translation == .zero || pressStartedAt == nil {
                        pressStartedAt = value.time
                    }
                }
                .onEnded { value in
                    let held = value.time.timeIntervalSince(pressStartedAt ?? value.time)
                    pressStartedAt = nil

                    if LabChartMath.isClearTap(
                        held: held,
                        translation: value.translation,
                        maxDuration: Config.tapMaxDuration,
                        maxDistance: Config.tapMaxDistance
                    ) {
                        cursors.clear()
                    }
                }
        )
        .accessibilityChartDescriptor(LabChartDescriptor(
            series: series,
            glucoseUnit: store.state.glucoseUnit
        ))
        .onChange(of: liveSelection) {
            cursors.apply(selection: liveSelection, minRange: minRangeSeconds)
        }
        .onChange(of: cursors.cursor) { fireDetentIfNeeded() }
    }

    @ChartContentBuilder
    private func cursorRule(at date: Date, label: String) -> some ChartContent {
        RuleMark(x: .value("Cursor", date))
            .foregroundStyle(AmberTheme.amberLight)
            .lineStyle(Config.cursorStyle)
            .annotation(
                position: .top,
                overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))
            ) {
                Text(label)
                    .font(DOSTypography.microLabel)
                    .foregroundStyle(AmberTheme.amberLight)
                    .monospacedDigit()
            }
    }

    @ChartContentBuilder
    private func cursorPoint(at date: Date) -> some ChartContent {
        if let point = series.nearestGlucose(at: date) {
            PointMark(
                x: .value("Time", point.time),
                y: .value("Glucose", point.value)
            )
            .opacity(0.75)
            .symbolSize(Config.selectionSymbolSize)
            .foregroundStyle(AmberTheme.amberLight)
        }
    }

    // MARK: Derived values

    private var sortedOverlays: [ChartLabOverlay] {
        overlays.sorted { $0.drawOrder < $1.drawOrder }
    }

    private var visibleDuration: TimeInterval {
        max(3600, series.domainEnd.timeIntervalSince(series.domainStart))
    }

    private var labelEvery: Int {
        LabChartMath.labelEvery(visibleHours: Int((visibleDuration / 3600).rounded()))
    }

    /// 12 pt of plot, whatever that is worth in time.
    private var minRangeSeconds: TimeInterval {
        LabChartMath.minRangeSeconds(
            visibleDuration: visibleDuration,
            plotWidth: plotWidth - 2 * Config.plotSideInset,
            points: Config.minRangePoints
        )
    }

    private var yAxisSteps: Double {
        store.state.glucoseUnit == .mmolL ? 3 : 50
    }

    /// Floor of the y domain's top, as the shipping chart forces it with an
    /// invisible rule mark (:701-707).
    private var chartMinimum: Double {
        store.state.glucoseUnit == .mmolL ? 18 : 300
    }

    private var yMax: Double {
        LabChartMath.yMax(floor: chartMinimum, plotted: plottedValues)
    }

    /// Only what is actually ON the plot. The window path fetches a 4-hour lead
    /// so a meal keeps its pre-meal baseline — but a 19:00 spike must not lift
    /// the night's axis for a reading the user cannot see.
    private var plottedValues: [Double] {
        (series.glucose + series.bloodGlucose)
            .filter { $0.time >= series.domainStart && $0.time <= series.domainEnd }
            .map(\.value)
    }

    private var alarmLow: Double {
        convertToRequired(mgdLValue: store.state.alarmLow)
    }

    private var alarmHigh: Double {
        convertToRequired(mgdLValue: store.state.alarmHigh)
    }

    private func convertToRequired(mgdLValue: Int) -> Double {
        store.state.glucoseUnit == .mmolL ? mgdLValue.toMmolL() : mgdLValue.toDouble()
    }

    /// Plot BPM on the glucose axis, so 80 bpm sits where 80 mg/dL does
    /// (ChartView.swift:717-723).
    private func scaledHR(_ bpm: Double) -> Double {
        convertToRequired(mgdLValue: Int(bpm.rounded()))
    }

    // MARK: Series rebuild

    private func rebuild() {
        // Same guard every DataStore middleware uses: nothing to draw while the
        // scene is inactive (ChartView.swift:737-739).
        guard store.state.appState == .active else { return }

        let snapshot = inputs

        Self.calculationQueue.async {
            let built = LabChartSeriesBuilder.build(snapshot)

            DispatchQueue.main.async {
                self.series = built
                self.scrollPosition = built.domainStart
            }
        }
    }

    // MARK: Detents

    /// A light tick as the cursor crosses an event, a medium one as it crosses an
    /// alarm bound. Silent through the night profile, mirroring the celebration
    /// toast's night gate.
    private func fireDetentIfNeeded() {
        guard let cursor = cursors.cursor else {
            lastDetentKey = nil
            return
        }

        let key = series.detentKey(
            at: cursor,
            alarmLow: alarmLow,
            alarmHigh: alarmHigh,
            window: Config.detentWindow
        )
        let feedback = LabDetent.feedback(
            newKey: key,
            previousKey: lastDetentKey,
            isNight: store.state.activeAlarmProfile == .night
        )
        lastDetentKey = key

        switch feedback {
        case .light: DirectNotifications.shared.hapticFeedback(.light)
        case .medium: DirectNotifications.shared.hapticFeedback(.medium)
        case nil: break
        }
    }
}

// MARK: - LabDayPager

/// DOS-style day pager, the lab's own copy of the shipping chart's
/// (ChartView.swift:35-77) so the shipping file stays untouched.
private struct LabDayPager: View {
    @EnvironmentObject var store: DirectStore

    var body: some View {
        HStack {
            let canGoBack = (store.state.selectedDate ?? Date()).startOfDay > store.state.minSelectedDate.startOfDay

            Button(action: {
                setSelectedDate(addDays: -1)
            }, label: {
                Text(verbatim: "<")
                    .font(DOSTypography.mono(size: 17, weight: .bold))
                    .frame(minWidth: 32, minHeight: 32)
                    .accessibilityLabel("Previous day")
            })
            .opacity(canGoBack ? 0.7 : 0)
            .disabled(!canGoBack)

            Spacer()

            Group {
                // A date, never "24 hours": the window is 14, and it belongs to a DAY.
                Text(verbatim: (store.state.selectedDate ?? Date()).toLocalDate())
            }
            .monospacedDigit()
            .onTapGesture {
                store.dispatch(.setSelectedDate(selectedDate: nil))
            }
            .accessibilityAction(named: "Show today") {
                store.dispatch(.setSelectedDate(selectedDate: nil))
            }

            Spacer()

            Button(action: {
                setSelectedDate(addDays: +1)
            }, label: {
                Text(verbatim: ">")
                    .font(DOSTypography.mono(size: 17, weight: .bold))
                    .frame(minWidth: 32, minHeight: 32)
                    .accessibilityLabel("Next day")
            })
            .opacity(store.state.selectedDate == nil ? 0 : 0.7)
            .disabled(store.state.selectedDate == nil)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, DOSSpacing.sm)
    }

    private func setSelectedDate(addDays: Int) {
        store.dispatch(.setSelectedDate(
            selectedDate: Calendar.current.date(byAdding: .day, value: +addDays, to: store.state.selectedDate ?? Date())
        ))

        DirectNotifications.shared.hapticFeedback()
    }
}

// MARK: - LabReadoutStrip

/// Fixed-height instrument readout under the plot. Three states, ONE height —
/// the strip must never jump as the cursor changes.
private struct LabReadoutStrip: View {
    let series: LabChartSeries
    let cursor: Date?
    let range: ClosedRange<Date>?
    let glucoseUnit: GlucoseUnit
    /// ONE height for all three states — never per branch.
    let pinnedHeight: CGFloat
    let onClear: () -> Void

    var body: some View {
        HStack(spacing: DOSSpacing.xs) {
            VStack(alignment: .leading, spacing: 3) {
                if let range {
                    rangeContent(range)
                } else if let cursor {
                    cursorContent(cursor)
                } else {
                    Text("TOUCH & HOLD TO MEASURE")
                        .font(DOSTypography.label)
                        .foregroundStyle(AmberTheme.amberSoft)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if cursor != nil || range != nil {
                // The escape hatch: always reachable, even if a gesture is
                // mid-flight and the tap-to-clear is momentarily unavailable.
                Button(action: onClear) {
                    Text(verbatim: "×")
                        .font(DOSTypography.mono(size: 17, weight: .bold))
                        .foregroundStyle(AmberTheme.amberSoft)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear measurement")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .dosCard(.toast, padding: DOSSpacing.xs)
        .frame(height: pinnedHeight)
        .accessibilityElement(children: .combine)
    }

    // MARK: Cursor state

    @ViewBuilder
    private func cursorContent(_ cursor: Date) -> some View {
        let reading = series.nearestGlucose(at: cursor)
        let iob = series.iobValue(at: cursor)
        let meal = lastMeal(before: cursor)
        let heartRate = heartRate(at: cursor)

        let cursorLine: AttributedString = {
            var line = run(cursor.toLocalTime(), AmberTheme.amberLight)
            if let reading {
                line += separatorRun + run("G \(formatted(reading.value))", AmberTheme.amber)
            }
            if let iob, iob >= 0.05 {
                line += separatorRun + run("IOB \(formatUnits(iob))", AmberTheme.amber)
            }
            return line
        }()

        Text(cursorLine)
            .font(DOSTypography.label)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.8)

        let contextParts: [String] = {
            var parts: [String] = []
            if let meal, let carbs = meal.carbs {
                parts.append("MEAL \(Int(carbs.rounded()))g (\(minutesAgoLabel(from: meal.time, to: cursor)))")
            }
            if let heartRate {
                parts.append("HR \(Int(heartRate))")
            }
            return parts
        }()

        if !contextParts.isEmpty {
            Text(contextParts.map { run($0, AmberTheme.amber) }.joinedWithSeparator(separatorRun))
                .font(DOSTypography.label)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    // MARK: Range state

    @ViewBuilder
    private func rangeContent(_ range: ClosedRange<Date>) -> some View {
        let summary = series.summary(over: range)

        HStack {
            Text("A \(range.lowerBound.toLocalTime()) → B \(range.upperBound.toLocalTime())")
                .foregroundStyle(AmberTheme.amberLight)
            Spacer()
            Text("Δt \(durationLabel(range))")
                .foregroundStyle(AmberTheme.amber)
        }
        .font(DOSTypography.label)
        .monospacedDigit()
        // 12-hour locales render `A 11:11 AM → B 12:29 PM`.
        .lineLimit(1)
        .minimumScaleFactor(0.8)

        Text(joined(summary.readoutSegments(format: formatted, units: formatUnits)))
            .font(DOSTypography.label)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }

    // MARK: Helpers

    private func run(_ text: String, _ color: Color) -> AttributedString {
        var run = AttributedString(text)
        run.foregroundColor = color
        return run
    }

    /// Whitespace, as the prototype separates its groups — a ` · ` between every
    /// group cost 15 characters of a line that has to end with `n=`, and `n=`
    /// is the one thing that must never be the part that truncates.
    private var separatorRun: AttributedString {
        run("  ", AmberTheme.borderStrong)
    }

    /// ONE attributed string, so the whole line scales together instead of each
    /// run truncating on its own while a neighbour still has slack.
    private func joined(_ segments: [LabReadoutSegment]) -> AttributedString {
        segments
            .map { run($0.text, color(for: $0.emphasis)) }
            .joinedWithSeparator(separatorRun)
    }

    private func color(for emphasis: LabReadoutSegment.Emphasis) -> Color {
        switch emphasis {
        case .value: return AmberTheme.amber
        case .delta: return AmberTheme.amberLight
        case .sampleSize: return AmberTheme.amberSoft
        }
    }

    /// Values arrive already in the display unit (the datapoint builders convert),
    /// so they are formatted — never converted — here.
    private func formatted(_ value: Double) -> String {
        let formatter = glucoseUnit == .mmolL
            ? GlucoseFormatters.mmolLFormatter
            : GlucoseFormatters.mgdLFormatter
        return formatter.string(from: value as NSNumber) ?? "—"
    }

    /// Same shape as the hero's IOB label (GlucoseView.swift:240-242), so the
    /// lab and the hero never disagree on how many units they are showing.
    private func formatUnits(_ value: Double) -> String {
        String(format: "%.1fU", value)
    }

    private func durationLabel(_ range: ClosedRange<Date>) -> String {
        let minutes = Int(range.upperBound.timeIntervalSince(range.lowerBound) / 60)
        let hours = minutes / 60
        let remainder = minutes % 60
        return hours > 0 ? "\(hours)h\(String(format: "%02d", remainder))" : "\(remainder)m"
    }

    private func minutesAgoLabel(from: Date, to: Date) -> String {
        let minutes = Int(to.timeIntervalSince(from) / 60)
        return "−\(minutes) MIN"
    }

    private func lastMeal(before date: Date) -> MealDatapoint? {
        series.meals
            .filter { $0.time <= date && date.timeIntervalSince($0.time) <= 4 * 60 * 60 }
            .max { $0.time < $1.time }
    }

    /// The samples are hourly averages, dated at the start of their hour.
    private func heartRate(at date: Date) -> Double? {
        series.heartRate
            .last { $0.time <= date && date.timeIntervalSince($0.time) < 3600 }?
            .bpm
    }
}

// MARK: - AttributedString joining

private extension Array where Element == AttributedString {
    func joinedWithSeparator(_ separator: AttributedString) -> AttributedString {
        guard var result = first else { return AttributedString() }
        for element in dropFirst() {
            result += separator
            result += element
        }
        return result
    }
}

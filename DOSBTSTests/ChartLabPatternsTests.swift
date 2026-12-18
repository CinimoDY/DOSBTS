//
//  ChartLabPatternsTests.swift
//  DOSBTSTests
//
//  The main chart's usual-range band: the hourly percentiles behind it, the
//  setting and its loading gates, and the band's values and shape.
//
//  Everything here is pure — no view instantiation, no GRDB.
//

import Combine
import Foundation
import SwiftUI
import Testing
@testable import DOSBTSApp

// MARK: - Shared helpers

// Copies of the file-private helpers in DirectReducerTests.swift (they are
// file-private there, so every test file carries its own pair).
// `makeTestDefaults()` itself is target-wide.
private func makeState() -> AppState {
    AppState(defaults: makeTestDefaults())
}

private func reduce(_ state: inout DirectState, _ action: DirectAction) {
    directReducer(state: &state, action: action)
}

private var utcCalendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
    return calendar
}

/// A zone with a real DST transition, for the geometry tests. 2026-03-29 is the
/// European spring-forward: 02:00 → 03:00, so that day has 23 hours and no 02:xx.
private var berlinCalendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Berlin") ?? .current
    return calendar
}

private func berlinDate(day: Int, hour: Int, minute: Int = 0) throws -> Date {
    try #require(berlinCalendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour, minute: minute)))
}

/// 15 June 2026, UTC.
private func date(day: Int = 15, hour: Int, minute: Int = 0) throws -> Date {
    try #require(utcCalendar.date(from: DateComponents(year: 2026, month: 6, day: day, hour: hour, minute: minute)))
}

private func reading(day: Int = 15, hour: Int, minute: Int = 0, _ value: Int) throws -> SensorGlucose {
    SensorGlucose(timestamp: try date(day: day, hour: hour, minute: minute), rawGlucoseValue: value, intGlucoseValue: value)
}

// MARK: - Hourly percentiles

@Suite("Hourly percentiles")
struct HourlyPercentileTests {
    @Test("a 40-value hour: the quantiles match hand-computed type-7 values")
    func fortyValues() throws {
        // 100...139, one reading a minute in hour 11.
        let readings = try (0 ..< 40).map { try reading(hour: 11, minute: $0, 100 + $0) }
        let patterns = ClinicReportBuilder.hourlyPatterns(from: readings, calendar: utcCalendar)
        let hour = patterns[11]

        // n = 40 → rank = p × 39.
        // p25 → 9.75 → 109 + 0.75 = 109.75 → 110
        // p50 → 19.5 → 119 + 0.5  = 119.5  → 120
        // p75 → 29.25 → 129 + 0.25 = 129.25 → 129
        #expect(hour.p25 == 110)
        #expect(hour.median == 120)
        #expect(hour.p75 == 129)
        #expect(hour.readings == 40)
    }

    @Test("a single value is every quantile")
    func singleValue() throws {
        let patterns = ClinicReportBuilder.hourlyPatterns(from: [try reading(hour: 3, 142)], calendar: utcCalendar)
        #expect(patterns[3].p25 == 142)
        #expect(patterns[3].p75 == 142)
        #expect(patterns[3].median == 142)
        #expect(patterns[3].days == 1)
    }

    @Test("an empty hour: nil quantiles and days == 0")
    func emptyHour() {
        let patterns = ClinicReportBuilder.hourlyPatterns(from: [], calendar: utcCalendar)
        #expect(patterns.count == 24)
        #expect(patterns.allSatisfy { $0.p25 == nil && $0.p75 == nil && $0.days == 0 })
    }

    @Test("days counts DISTINCT calendar days, not readings")
    func distinctDays() throws {
        // Three readings in hour 7 on two days — 3 readings, 2 days.
        let readings = [
            try reading(day: 15, hour: 7, minute: 0, 100),
            try reading(day: 15, hour: 7, minute: 30, 110),
            try reading(day: 16, hour: 7, minute: 0, 120),
        ]
        let patterns = ClinicReportBuilder.hourlyPatterns(from: readings, calendar: utcCalendar)
        #expect(patterns[7].readings == 3)
        #expect(patterns[7].days == 2)
    }

    @Test("the compatibility initializer keeps the clinic report's call shape")
    func compatibilityInit() {
        let row = HourlyPattern(hour: 4, median: 120, p25: 100, p75: 140, readings: 12)
        #expect(row.days == 0)
    }
}

// MARK: - Usual range fixtures

/// Every hour p25 = 100 + hour, p75 = 160 + hour, over 20 days, except the hours in
/// `thin`, which have one day too few to be drawn.
private func evidence(thin: Set<Int> = [], loadedAt: Date = Date()) -> UsualRangeEvidence {
    UsualRangeEvidence(
        hourly: (0 ..< 24).map { hour in
            HourlyPattern(
                hour: hour, median: 130 + hour, p25: 100 + hour, p75: 160 + hour, readings: 240,
                days: thin.contains(hour) ? UsualRangeEvidence.minDays - 1 : 20
            )
        },
        loadedAt: loadedAt
    )
}

private func band(
    _ evidence: UsualRangeEvidence,
    from start: Date,
    to end: Date,
    unit: GlucoseUnit = .mgdL,
    ceiling: Double = 300,
    calendar: Calendar = utcCalendar
) -> [UsualRangePoint] {
    UsualRangeBuilder.build(evidence: evidence, from: start, to: end, glucoseUnit: unit, ceiling: ceiling, calendar: calendar)
}

// MARK: - Usual range setting

@Suite("Usual range setting")
struct UsualRangeStateTests {
    @Test("off by default, and the choice survives a relaunch")
    func persisted() {
        let defaults = makeTestDefaults()
        var state: DirectState = AppState(defaults: defaults)
        #expect(state.showUsualRange == false)

        reduce(&state, .setShowUsualRange(enabled: true))
        #expect(AppState(defaults: defaults).showUsualRange)
    }

    @Test("switching it off drops the evidence, and a read that lands later is ignored")
    func offDropsEvidence() {
        var state: DirectState = makeState()
        reduce(&state, .setUsualRange(evidence: evidence()))
        #expect(state.usualRange == nil)

        reduce(&state, .setShowUsualRange(enabled: true))
        reduce(&state, .setUsualRange(evidence: evidence()))
        #expect(state.usualRange != nil)

        reduce(&state, .setShowUsualRange(enabled: false))
        #expect(state.usualRange == nil)
        reduce(&state, .setUsualRange(evidence: evidence()))
        #expect(state.usualRange == nil)
    }
}

// MARK: - Usual range loading

@Suite("Usual range loading")
struct UsualRangeMiddlewareTests {
    private func state(on: Bool, appState: ScenePhase = .active, loadedAt: Date? = nil) -> DirectState {
        var state: DirectState = makeState()
        state.appState = appState
        state.showUsualRange = on
        state.usualRange = loadedAt.map { evidence(loadedAt: $0) }
        return state
    }

    /// Whether the action makes the middleware ask for a load.
    private func asksForLoad(_ state: DirectState, _ action: DirectAction) -> Bool {
        var asked = false
        let cancellable = usualRangeMiddleware()(state, action, state)?
            .sink(receiveCompletion: { _ in }, receiveValue: {
                if case .loadUsualRange = $0 { asked = true }
            })
        cancellable?.cancel()
        return asked
    }

    @Test("evidence is stale after an hour, or in another time zone")
    func stale() {
        let now = Date()
        #expect(!evidence(loadedAt: now).isStale(now: now))
        #expect(evidence(loadedAt: now.addingTimeInterval(-3600)).isStale(now: now))
        var elsewhere = evidence(loadedAt: now)
        elsewhere.timeZoneID = "Elsewhere"
        #expect(elsewhere.isStale(now: now))
    }

    @Test("switching it on loads; switching it off does not")
    func toggle() {
        #expect(asksForLoad(state(on: true), .setShowUsualRange(enabled: true)))
        #expect(asksForLoad(state(on: false), .setShowUsualRange(enabled: false)) == false)
    }

    @Test("coming to the foreground loads only while it is on, and only when the evidence is missing or old")
    func foreground() {
        let active = DirectAction.setAppState(appState: .active)
        #expect(asksForLoad(state(on: false), active) == false)
        #expect(asksForLoad(state(on: true), active))
        #expect(asksForLoad(state(on: true, loadedAt: Date()), active) == false)
        #expect(asksForLoad(state(on: true, loadedAt: Date(timeIntervalSinceNow: -2 * 60 * 60)), active))
        #expect(asksForLoad(state(on: true, appState: .background), .setAppState(appState: .background)) == false)
    }

    @Test("the read itself is refused while off or inactive: it completes at once, with nothing")
    func readGate() {
        for state in [state(on: false), state(on: true, appState: .inactive)] {
            var values = 0
            var completed = false
            let cancellable = usualRangeMiddleware()(state, .loadUsualRange, state)?
                .sink(receiveCompletion: { _ in completed = true }, receiveValue: { _ in values += 1 })
            #expect(completed)
            #expect(values == 0)
            cancellable?.cancel()
        }
    }
}

// MARK: - Usual range band

@Suite("Usual range band")
struct UsualRangeBuilderTests {
    @Test("each hour's range sits at the middle of the hour, with a straight edge between")
    func valuesAtHourCentres() throws {
        let points = band(evidence(), from: try date(hour: 9, minute: 30), to: try date(hour: 11, minute: 30))
        #expect(points.map(\.time) == [
            try date(hour: 9, minute: 30), try date(hour: 10, minute: 30), try date(hour: 11, minute: 30),
        ])
        #expect(points.map(\.low) == [109, 110, 111])
        #expect(points.map(\.high) == [169, 170, 171])

        let halfway = try #require(band(evidence(), from: try date(hour: 10), to: try date(hour: 11)).first)
        #expect(halfway.low == 109.5)
        #expect(halfway.high == 169.5)
    }

    @Test("it starts at the first reading and stops at the newest, never in the future")
    func clippedToReadings() throws {
        let start = try date(hour: 9, minute: 7)
        let end = try date(hour: 14, minute: 52)
        let points = band(evidence(), from: start, to: end)
        #expect(points.first?.time == start)
        #expect(points.last?.time == end)
        #expect(zip(points, points.dropFirst()).allSatisfy { $0.time < $1.time })
        #expect(Set(points.map(\.run)).count == 1)
    }

    @Test("across midnight, 23:30 is followed by 00:30 of the next day in the same run")
    func midnightWrap() throws {
        let points = band(evidence(), from: try date(day: 15, hour: 22, minute: 30), to: try date(day: 16, hour: 1, minute: 30))
        #expect(points.map(\.time) == [
            try date(day: 15, hour: 22, minute: 30), try date(day: 15, hour: 23, minute: 30),
            try date(day: 16, hour: 0, minute: 30), try date(day: 16, hour: 1, minute: 30),
        ])
        #expect(points.map(\.low) == [122, 123, 100, 101])
        #expect(Set(points.map(\.run)).count == 1)
    }

    @Test("an hour with too few days is a gap, and the sides are not joined across it")
    func thinHourIsAGap() throws {
        let points = band(evidence(thin: [11]), from: try date(hour: 9), to: try date(hour: 14))
        #expect(Set(points.map(\.run)).count == 2)
        let gap = (try date(hour: 11), try date(hour: 12))
        #expect(points.contains { $0.time > gap.0 && $0.time < gap.1 } == false)
        // The sides run right up to the missing hour and start again after it.
        let before = try #require(points.last { $0.run == points.first?.run })
        let after = try #require(points.first { $0.run == points.last?.run })
        #expect(before.time == (try date(hour: 11)))
        #expect(before.low == 110)
        #expect(after.time == (try date(hour: 12)))
        #expect(after.low == 112)
    }

    @Test("with too little data there is no band at all")
    func noBandWithoutEvidence() throws {
        let thin = evidence(thin: Set(0 ..< 24))
        #expect(thin.usableHours.isEmpty)
        #expect(band(thin, from: try date(hour: 0), to: try date(hour: 23)).isEmpty)
        let none = UsualRangeEvidence(hourly: ClinicReportBuilder.hourlyPatterns(from: [], calendar: utcCalendar), loadedAt: Date())
        #expect(band(none, from: try date(hour: 0), to: try date(hour: 23)).isEmpty)
        // Exactly enough days is enough.
        #expect(evidence().usableHours.count == 24)
        #expect(UsualRangeEvidence.minDays == 5)
    }

    @Test("one reading has no width to shade")
    func singleReading() throws {
        #expect(band(evidence(), from: try date(hour: 9), to: try date(hour: 9)).isEmpty)
    }

    @Test("mmol/L converts both edges")
    func mmol() throws {
        let point = try #require(band(evidence(), from: try date(hour: 9, minute: 30), to: try date(hour: 10), unit: .mmolL, ceiling: 18).first)
        #expect(point.low == 109.toMmolL())
        #expect(point.high == 169.toMmolL())
    }

    @Test("the band is cut at the chart's own ceiling, so it cannot rescale the glucose line")
    func ceiling() throws {
        let points = band(evidence(), from: try date(hour: 9), to: try date(hour: 12), ceiling: 150)
        #expect(points.allSatisfy { $0.high == 150 && $0.low < 150 })
    }

    @Test("a clock change keeps every hour under its own wall-clock name")
    func clockChange() throws {
        // 02:00 does not exist on 2026-03-29 in Berlin.
        let points = band(
            evidence(), from: try berlinDate(day: 29, hour: 0, minute: 30), to: try berlinDate(day: 29, hour: 4, minute: 30),
            calendar: berlinCalendar
        )
        #expect(points.map(\.low) == [100, 101, 103, 104])
    }

    @Test("VoiceOver hears what it is, what it looks back on, and the range at the newest reading")
    func spokenLabel() throws {
        let points = band(evidence(), from: try date(hour: 9), to: try date(hour: 11, minute: 30))
        let label = try #require(UsualRangeBuilder.accessibilityLabel(for: points, glucoseUnit: .mgdL))
        #expect(label.contains("usual range over the last 30 days"))
        #expect(label.contains("111 to 171 mg/dL"))
        #expect(UsualRangeBuilder.accessibilityLabel(for: [], glucoseUnit: .mgdL) == nil)
    }
}

//
//  ChartLabFactsTests.swift
//  DOSBTSTests
//
//  Chart Lab P5 (DMNC-1505 / DMNC-1500): the hypo episode INTERVALS, what
//  VoiceOver says on the lab chart, and the source-scan that keeps dosing
//  language out of every string the lab prints.
//
//  Everything here is pure: no view instantiation, no GRDB, no network.
//

import Foundation
import Testing
@testable import DOSBTSApp

// MARK: - Shared helpers

/// Exact minute boundary (1_757_664_000 / 60 == 29_294_400), so the models'
/// `toRounded(on: 1, .minute)` never shifts a fixture.
private let base = Date(timeIntervalSince1970: 1_757_664_000)

private func at(_ minutes: Int) -> Date {
    base.addingTimeInterval(TimeInterval(minutes * 60))
}

private func reading(_ minutes: Int, _ value: Int) -> SensorGlucose {
    SensorGlucose(timestamp: at(minutes), rawGlucoseValue: value, intGlucoseValue: value)
}

/// A run of readings every 5 minutes, inclusive of both ends.
private func run(from: Int, to: Int, value: Int) -> [SensorGlucose] {
    stride(from: from, through: to, by: 5).map { reading($0, value) }
}

// MARK: - Hypo episode intervals

@Suite("Hypo episode intervals")
struct HypoEpisodeIntervalTests {
    @Test("one 50-minute run is one interval with the run's own bounds")
    func singleRun() {
        let readings = run(from: 0, to: 50, value: 62)
        let intervals = ClinicReportBuilder.hypoEpisodeIntervals(from: readings)

        #expect(intervals.count == 1)
        #expect(intervals.first?.start == at(0))
        #expect(intervals.first?.end == at(50))
    }

    @Test("two runs 40 minutes apart are two intervals")
    func twoRuns() {
        let readings = run(from: 0, to: 20, value: 62) + run(from: 60, to: 80, value: 60)
        let intervals = ClinicReportBuilder.hypoEpisodeIntervals(from: readings)

        #expect(intervals.count == 2)
        #expect(intervals.first?.start == at(0))
        #expect(intervals.first?.end == at(20))
        #expect(intervals.last?.start == at(60))
        #expect(intervals.last?.end == at(80))
    }

    @Test("a 10-minute dip is too short to be an episode")
    func shortDip() {
        let intervals = ClinicReportBuilder.hypoEpisodeIntervals(from: run(from: 0, to: 10, value: 65))
        #expect(intervals.isEmpty)
    }

    @Test("a return to range shorter than the separation does not split an episode")
    func shortRecoveryDoesNotSplit() {
        // Lows at 0–20 and 40–60: the 20-minute in-range stretch is under the
        // 30-minute separation, so it is ONE 60-minute episode.
        let readings = run(from: 0, to: 20, value: 62)
            + run(from: 25, to: 35, value: 120)
            + run(from: 40, to: 60, value: 64)
        let intervals = ClinicReportBuilder.hypoEpisodeIntervals(from: readings)

        #expect(intervals.count == 1)
        #expect(intervals.first?.start == at(0))
        #expect(intervals.first?.end == at(60))
    }

    @Test("nothing low at all is no intervals")
    func noLows() {
        #expect(ClinicReportBuilder.hypoEpisodeIntervals(from: run(from: 0, to: 120, value: 110)).isEmpty)
    }

    @Test("the legacy count is exactly the interval count — on the same fixture")
    func countMatchesLegacy() {
        let fixture = run(from: 0, to: 50, value: 62)
            + run(from: 120, to: 140, value: 55)
            + run(from: 200, to: 210, value: 60) // too short — counted by neither
            + run(from: 300, to: 400, value: 140)

        #expect(
            ClinicReportBuilder.hypoEpisodes(from: fixture)
                == ClinicReportBuilder.hypoEpisodeIntervals(from: fixture).count
        )
        #expect(ClinicReportBuilder.hypoEpisodes(from: fixture) == 2)
    }

    @Test("unsorted input is still walked in time order")
    func unsortedInput() {
        let intervals = ClinicReportBuilder.hypoEpisodeIntervals(from: run(from: 0, to: 50, value: 62).reversed())
        #expect(intervals.count == 1)
        #expect(intervals.first?.start == at(0))
        #expect(intervals.first?.end == at(50))
    }
}

// MARK: - Lab figures

// MARK: - Accessibility

@Suite("Lab chart accessibility")
struct LabChartAccessibilityTests {
    @Test("the chart announces how many readings it holds, or that it holds none")
    func summary() {
        #expect(LabChartAccessibility.summary(readings: 88) == "Lab chart. 88 glucose readings.")
        #expect(LabChartAccessibility.summary(readings: 1) == "Lab chart. 1 glucose reading.")
        #expect(LabChartAccessibility.summary(readings: 0) == "Lab chart. No readings to plot.")
    }
}

// MARK: - Source guards

@Suite("Chart Lab fact copy guards")
struct ChartLabFactsCopyGuardTests {
    // #filePath → .../DOSBTSTests/ChartLabFactsTests.swift → repo root two levels up.
    private static let repoRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    /// Everything the lab prints, plus the figure type itself.
    private static let scopes = ["App/Views/Overview/Lab", "Library/Content/LabFigure.swift"]

    private static func swiftFiles() -> [URL] {
        var files: [URL] = []
        for scope in scopes {
            let url = repoRoot.appendingPathComponent(scope)
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { continue }
            if isDirectory.boolValue {
                guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil) else { continue }
                for case let file as URL in enumerator where file.pathExtension == "swift" {
                    files.append(file)
                }
            } else if url.pathExtension == "swift" {
                files.append(url)
            }
        }
        return files
    }

    private static func relativePath(of url: URL) -> String {
        let base = repoRoot.path.hasSuffix("/") ? repoRoot.path : repoRoot.path + "/"
        return url.path.hasPrefix(base) ? String(url.path.dropFirst(base.count)) : url.path
    }

    private static func isCommentLine(_ line: String) -> Bool {
        line.trimmingCharacters(in: .whitespaces).hasPrefix("//")
    }

    /// The STATIC text of a literal: interpolations are cut out.
    ///
    /// `"stack-\(dose.id)"` is an identity string, not copy — the reader never
    /// sees the word `dose`, and an identifier is not a claim. What a user reads
    /// is what stays after the `\(…)` spans are removed, so that is what the
    /// copy rules are applied to. A real violation (`"Take \(units)U now"`)
    /// still trips on its static half.
    private static func staticText(of literal: String) -> String {
        var result = ""
        var index = literal.startIndex
        while index < literal.endIndex {
            if literal[index] == "\\", literal.index(after: index) < literal.endIndex,
               literal[literal.index(after: index)] == "(" {
                var depth = 0
                var scan = literal.index(index, offsetBy: 2)
                while scan < literal.endIndex {
                    if literal[scan] == "(" { depth += 1 }
                    if literal[scan] == ")" {
                        if depth == 0 { break }
                        depth -= 1
                    }
                    scan = literal.index(after: scan)
                }
                index = scan < literal.endIndex ? literal.index(after: scan) : literal.endIndex
                continue
            }
            result.append(literal[index])
            index = literal.index(after: index)
        }
        return result
    }

    /// String literals on a line, contents only.
    private static func literals(in line: String) throws -> [String] {
        let regex = try NSRegularExpression(pattern: "\"((?:[^\"\\\\]|\\\\.)*)\"")
        let range = NSRange(line.startIndex ..< line.endIndex, in: line)
        return regex.matches(in: line, range: range).compactMap { match in
            guard let captured = Range(match.range(at: 1), in: line) else { return nil }
            return String(line[captured])
        }
    }

    /// Every scannable run of copy in a file, one entry per source line.
    ///
    /// Two things a naive per-literal scan misses, both of which would let real
    /// dosing copy through: a sentence SPLIT across concatenated literals
    /// (`"Ta" + "ke 2U now"`), and the body of a `\"\"\"` multi-line literal,
    /// which contains no quote characters at all on its own lines. So a line's
    /// literals are joined before matching, and multi-line bodies are tracked
    /// across lines and scanned whole.
    private static func copyRuns(in contents: String) throws -> [(line: Int, text: String)] {
        var runs: [(line: Int, text: String)] = []
        var insideMultiline = false

        for (index, line) in contents.components(separatedBy: "\n").enumerated() {
            let delimiters = line.components(separatedBy: "\"\"\"").count - 1

            if insideMultiline {
                if delimiters > 0 {
                    insideMultiline = false
                    // The tail before the closing delimiter is still copy.
                    if let head = line.components(separatedBy: "\"\"\"").first, !head.isEmpty {
                        runs.append((index + 1, head))
                    }
                } else {
                    runs.append((index + 1, line))
                }
                continue
            }

            if delimiters % 2 == 1 {
                insideMultiline = true
                continue
            }
            if isCommentLine(line) { continue }

            let joined = try literals(in: line).map { staticText(of: $0) }.joined()
            if !joined.isEmpty { runs.append((index + 1, joined)) }
        }

        return runs
    }

    @Test("the lab scans a non-empty set of sources — the guards below are not vacuous")
    func scopeResolves() {
        #expect(Self.swiftFiles().count >= 5)
    }

    /// Imperatives. `dose` is banned as a word; the standing safety footers
    /// are the one sanctioned use and are exempted by exact text.
    private static let bannedCopy = [
        "\\btake\\b", "\\btaking\\b", "\\binject", "\\bdose\\b", "\\bdosing\\b",
        "\\badminister", "\\bgive\\b", "units to", "you should", "bolus now", "bolus for", "correct with"
    ]

    @Test("no dosing language in anything the lab prints")
    func rule_noDosingLanguageInFactCopy() throws {
        let exempt: Set<String> = ["LAB · EXPERIMENTAL · NOT DOSE ADVICE", "REFERENCE ONLY · NOT DOSE ADVICE"]
        let regexes = try Self.bannedCopy.map { try NSRegularExpression(pattern: $0, options: .caseInsensitive) }

        var hits: [String] = []
        for file in Self.swiftFiles() {
            let contents = try String(contentsOf: file, encoding: .utf8)
            for run in try Self.copyRuns(in: contents) where !exempt.contains(run.text) {
                let range = NSRange(run.text.startIndex ..< run.text.endIndex, in: run.text)
                for regex in regexes where regex.firstMatch(in: run.text, range: range) != nil {
                    hits.append("\(Self.relativePath(of: file)):\(run.line): \"\(run.text)\"")
                }
            }
        }

        #expect(hits.isEmpty, "Dosing language in lab copy:\n\(hits.joined(separator: "\n"))")
    }

    @Test("the scan still bites — an imperative trips it, an interpolated identifier does not")
    func rule_scanDetectsRealCopy() throws {
        let regexes = try Self.bannedCopy.map { try NSRegularExpression(pattern: $0, options: .caseInsensitive) }

        func trips(_ literal: String) -> Bool {
            let copy = Self.staticText(of: literal)
            let range = NSRange(copy.startIndex ..< copy.endIndex, in: copy)
            return regexes.contains { $0.firstMatch(in: copy, range: range) != nil }
        }

        // Real copy, caught — including around an interpolation.
        #expect(trips("Take \\(units)U now"))
        #expect(trips("You should correct with 2U"))
        // Identity strings and honest facts, not caught.
        #expect(trips("stack-\\(dose.id.uuidString)") == false)
        #expect(trips("LAST BOLUS T-4h10") == false)
        #expect(trips("STACKED BOLUS") == false)
    }

    @Test("the scan reads split literals and multi-line bodies, not just single quoted runs")
    func rule_scanReadsSplitAndMultilineCopy() throws {
        let quote = "\"\"\""
        let source = [
            "let a = \"Ta\" + \"ke 2U now\"",
            "let b = " + quote,
            "You should give 2U for that",
            quote,
            "let c = \"stack-\\(dose.id)\""
        ].joined(separator: "\n")

        let runs = try Self.copyRuns(in: source).map(\.text)
        #expect(runs.contains("Take 2U now"))
        #expect(runs.contains("You should give 2U for that"))
        #expect(runs.contains("stack-"))

        let regexes = try Self.bannedCopy.map { try NSRegularExpression(pattern: $0, options: .caseInsensitive) }
        func trips(_ text: String) -> Bool {
            let range = NSRange(text.startIndex ..< text.endIndex, in: text)
            return regexes.contains { $0.firstMatch(in: text, range: range) != nil }
        }
        #expect(trips("Take 2U now"))
        #expect(trips("You should give 2U for that"))
        #expect(trips("stack-") == false)
        // The widened token list.
        #expect(trips("administer 2U"))
        #expect(trips("dosing guidance"))
        #expect(trips("taking insulin"))
        #expect(trips("bolus for 60g"))
    }

    @Test("every LabFigure in the lab is constructed with its sample size")
    func rule_everyFigureShipsWithN() throws {
        var hits: [String] = []

        for file in Self.swiftFiles() {
            let contents = try String(contentsOf: file, encoding: .utf8)
            let code = contents
                .components(separatedBy: "\n")
                .filter { !Self.isCommentLine($0) }
                .joined(separator: "\n")

            var search = code.startIndex
            while let found = code.range(of: "LabFigure(", range: search ..< code.endIndex) {
                var depth = 0
                var index = found.upperBound
                var closed = code.endIndex
                while index < code.endIndex {
                    let character = code[index]
                    if character == "(" { depth += 1 }
                    if character == ")" {
                        if depth == 0 { closed = index; break }
                        depth -= 1
                    }
                    index = code.index(after: index)
                }
                let arguments = String(code[found.upperBound ..< closed])
                if !arguments.contains("n:") {
                    hits.append("\(Self.relativePath(of: file)): LabFigure(\(arguments.prefix(60))…)")
                }
                search = closed == code.endIndex ? code.endIndex : code.index(after: closed)
            }
        }

        #expect(hits.isEmpty, "LabFigure built without its n:\n\(hits.joined(separator: "\n"))")
    }
}

//
//  DigestView.swift
//  DOSBTSApp
//

import SwiftUI

// MARK: - DigestView

struct DigestView: View {
    @EnvironmentObject var store: DirectStore
    @EnvironmentObject var sheets: SheetCoordinator

    @State private var selectedDate: Date = Date()
    /// Today was on screen, so after midnight the new today should be.
    @State private var followsToday = true

    var body: some View {
        ScrollView {
            VStack(spacing: DOSSpacing.md) {
                dateNavigationBar

                if store.state.dailyDigestLoading {
                    loadingView
                } else if let digest = store.state.currentDailyDigest, digest.isFor(selectedDate) {
                    daySummary(digest: digest)
                    statsRow(digest: digest)
                    aiInsightCard(digest: digest)
                    foodSections
                    eventTimeline
                } else {
                    noDataView
                }
            }
            .padding(.horizontal, DOSSpacing.md)
            .padding(.top, DOSSpacing.sm)
        }
        .background(AmberTheme.dosBlack)
        // Slim glucose strip at the top — the value sits where the
        // Overview hero puts it, on every tab (R7b).
        .safeAreaInset(edge: .top, spacing: 0) {
            GlucoseTopBar()
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            GlucoseStatusBar()
        }
        .onAppear {
            refresh()
        }
        // The load is dropped while the app is not active, and meals can be
        // logged from this tab's own bottom bar.
        .onChange(of: store.state.appState) { _, appState in
            // Not while another tab is open: a refresh can start a paid insight.
            if appState == .active, store.state.selectedView == DirectConfig.digestViewTag { refresh() }
        }
        .onChange(of: store.state.mealEntryValues) { loadFood() }
        .onChange(of: store.state.insulinDeliveryValues) { loadFood() }
        .onChange(of: selectedDate) { loadFood() }
        // "Today" starts at another moment in the new zone.
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange).receive(on: DispatchQueue.main)) { _ in
            loadFood()
        }
        // Reloads when the next 2-hour window closes, with each reading until its last one
        // is in, and when that wait is over, so IN PROGRESS clears while the screen stays open.
        .task(id: shownFood?.day.nextWindowEnd) {
            guard let end = shownFood?.day.nextWindowEnd else { return }
            for due in [end, end.addingTimeInterval(FoodDay.lastReadingGrace)] {
                try? await Task.sleep(for: .seconds(max(0, due.timeIntervalSinceNow) + 1))
                guard !Task.isCancelled else { return }
                loadFood()
            }
        }
        .onChange(of: store.state.latestSensorGlucose) {
            // "No lows." must not stand under a reading that is one.
            let showsToday = Calendar.current.isDateInToday(selectedDate) && store.state.selectedView == DirectConfig.digestViewTag
            let isWindowOver = shownFood?.day.nextWindowEnd.map { $0 <= Date() } ?? false
            if showsToday || isWindowOver { loadFood() }
        }
        .onChange(of: store.state.dailyDigestLoading) { _, isLoading in
            if !isLoading, store.state.currentDailyDigest != nil {
                DirectNotifications.shared.hapticFeedback(.light)
            }
        }
    }

    // MARK: - Date Navigation

    private var dateNavigationBar: some View {
        HStack {
            Button(action: { navigateDate(by: -1) }) {
                Text("<")
                    .font(DOSTypography.bodyLarge)
                    .foregroundStyle(AmberTheme.amberSoft)
            }
            .accessibilityLabel("Previous day")

            Spacer()

            Text(dateLabel)
                .font(DOSTypography.bodyLarge)
                .foregroundStyle(AmberTheme.amber)
                // Same shortcut as the Log's day pager.
                .onTapGesture { showToday() }
                .accessibilityAction(named: "Show today") { showToday() }

            Spacer()

            Button(action: { navigateDate(by: 1) }) {
                Text(">")
                    .font(DOSTypography.bodyLarge)
                    .foregroundStyle(isToday ? AmberTheme.borderFaint : AmberTheme.amberSoft)
            }
            .disabled(isToday)
            .accessibilityLabel("Next day")

            // Second capture surface for journal notes. Lives in the date bar
            // rather than the timeline header so it stays reachable on a day
            // with no digest data. Presents through the app's single
            // presentation root — never a local .sheet (R8a).
            Button {
                sheets.present(.journalNote)
            } label: {
                Image(systemName: "square.and.pencil")
                    .font(DOSTypography.body)
                    .foregroundStyle(AmberTheme.amber)
                    .accessibilityLabel("Add note")
            }
            .padding(.leading, DOSSpacing.md)
        }
        .padding(.vertical, DOSSpacing.sm)
    }

    // MARK: - Summary

    /// The stored digest is not recomputed when something is logged, so the food
    /// day's own total wins as soon as it is there.
    static func carbsCard(digest: DailyDigest, food: DigestFood.Content?) -> (value: String, help: String?) {
        guard let food else { return ("\(Int(digest.totalCarbsGrams.rounded()))g", nil) }
        let meals = food.day.meals.map(\.entry)
        return FoodDay.carbsLabel(meals).map { ($0, nil) } ?? ("—", meals.isEmpty ? "No meals logged" : "Not logged")
    }

    /// "How was the day?", answered before any number has to be read.
    @ViewBuilder
    private func daySummary(digest: DailyDigest) -> some View {
        let glucose = shownFood?.glucose
        VStack(alignment: .leading, spacing: DOSSpacing.sm) {
            if let glucose {
                Text(verbatim: glucose.sentence(
                    meals: shownFood?.day.meals.map(\.entry) ?? [],
                    glucoseUnit: store.state.glucoseUnit
                ))
                .font(DOSTypography.body)
                .foregroundStyle(AmberTheme.amberLight)
                .fixedSize(horizontal: false, vertical: true)

                rangeBar(glucose)
            } else if digest.readings == 0 {
                Text("No readings on this day.")
                    .font(DOSTypography.body)
                    .foregroundStyle(AmberTheme.amberLight)
            } else if foodForDate != nil {
                // The read failed: the stored counts still give the shares.
                Text("\(DayGlucose.percent(digest.tbr))% below, \(DayGlucose.percent(digest.tar))% above the limits. Episodes could not be loaded.")
                    .font(DOSTypography.body)
                    .foregroundStyle(AmberTheme.amberLight)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func rangeBar(_ glucose: DayGlucose) -> some View {
        func limit(_ mgdL: Int) -> String { mgdL.asGlucose(glucoseUnit: store.state.glucoseUnit) }
        return VStack(spacing: DOSSpacing.xs) {
            StackedTIRBar(
                tbr: Double(glucose.belowPercent),
                tir: Double(glucose.inRangePercent),
                tar: Double(glucose.abovePercent),
                height: 16
            )
            HStack {
                Text("below \(limit(glucose.limits.low)): \(glucose.belowPercent)%")
                    .foregroundStyle(glucose.belowPercent > 0 ? AmberTheme.cgaRed : AmberTheme.amberSoft)
                Spacer()
                Text("in range: \(glucose.inRangePercent)%")
                    .foregroundStyle(AmberTheme.cgaGreen)
                Spacer()
                Text("above \(limit(glucose.limits.high)): \(glucose.abovePercent)%")
                    .foregroundStyle(glucose.abovePercent > 0 ? AmberTheme.amber : AmberTheme.amberSoft)
            }
            .font(DOSTypography.caption)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .combine)
    }

    private func statsRow(digest: DailyDigest) -> some View {
        let carbs = Self.carbsCard(digest: digest, food: shownFood)
        let average = shownFood?.glucose?.average ?? (digest.readings == 0 ? nil : Int(digest.avg.rounded()))
        return HStack(spacing: DOSSpacing.sm) {
            StatCard(
                label: "AVG",
                value: average?.asGlucose(glucoseUnit: store.state.glucoseUnit) ?? "—",
                valueColor: AmberTheme.amber,
                help: store.state.glucoseUnit.localizedDescription
            )
            StatCard(
                label: "CARBS",
                value: carbs.value,
                valueColor: AmberTheme.amber,
                help: carbs.help
            )
            StatCard(
                label: "INSULIN",
                value: "\((shownFood?.insulinUnits ?? digest.totalInsulinUnits).asInsulin())U",
                valueColor: AmberTheme.amber
            )
        }
    }

    // MARK: - AI Insight Card

    private func aiInsightCard(digest: DailyDigest) -> some View {
        VStack(alignment: .leading, spacing: DOSSpacing.sm) {
            HStack {
                Text("AI INSIGHT")
                    .dosHeader(AmberTheme.cgaCyan)
                Spacer()
                if digest.aiInsight != nil {
                    Button(action: {
                        store.dispatch(.generateDailyDigestInsight(date: selectedDate, force: true))
                    }) {
                        Text("REFRESH")
                            .font(DOSTypography.caption)
                            .foregroundStyle(AmberTheme.amberSoft)
                    }
                }
            }

            if store.state.dailyDigestInsightLoading {
                Text("ANALYZING...")
                    .font(DOSTypography.body)
                    .foregroundStyle(AmberTheme.amber)
                    .opacity(0.7)
            } else if let insight = digest.aiInsight, !insight.isEmpty {
                if let structured = DigestInsight.parse(insight) {
                    DigestInsightCard(insight: structured)
                        // Re-run the reveal cascade when the day changes.
                        .id(digest.date)
                } else {
                    // Pre-structured-format insights render as before.
                    AIInsightContent(text: insight)
                }
            } else if !store.state.aiConsentDailyDigestV2 {
                Text("ENABLE AI INSIGHTS IN SETTINGS")
                    .font(DOSTypography.caption)
                    .foregroundStyle(AmberTheme.amber)
            } else if KeychainService.read(key: ClaudeService.keychainKey) == nil {
                Text("ADD API KEY IN SETTINGS")
                    .font(DOSTypography.caption)
                    .foregroundStyle(AmberTheme.amber)
            } else {
                Button(action: {
                    store.dispatch(.generateDailyDigestInsight(date: selectedDate, force: true))
                }) {
                    Text("INSIGHT UNAVAILABLE — TAP TO RETRY")
                        .font(DOSTypography.caption)
                        .foregroundStyle(AmberTheme.amber)
                }
            }
        }
        .dosCard(.info)
    }

    // MARK: - Food

    /// Another day's food is as good as none: never show it under this date.
    private var foodForDate: DigestFood? {
        store.state.digestFood.flatMap { $0.date == selectedDate.startOfDay ? $0 : nil }
    }

    private var shownFood: DigestFood.Content? { foodForDate?.content }

    private func loadFood() {
        store.dispatch(.loadDigestFood(date: selectedDate))
    }

    @ViewBuilder
    private var foodSections: some View {
        if let food = foodForDate {
            if let content = food.content {
                foodSection("FOOD DAY") {
                    FoodDayView(day: content.day, glucoseUnit: store.state.glucoseUnit)
                }
                foodSection("FOOD, LAST 7 DAYS") {
                    FoodWeekView(week: content.week)
                        .id(food.date)
                }
            } else {
                foodSection("FOOD DAY") { foodMessage("COULD NOT LOAD MEALS") }
            }
        } else {
            foodSection("FOOD DAY") { DOSLoadingLine() }
        }
    }

    private func foodSection(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: DOSSpacing.sm) {
            Text(title)
                .dosHeader(AmberTheme.amber)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, DOSSpacing.xs)
    }

    private func foodMessage(_ text: String) -> some View {
        Text(text)
            .font(DOSTypography.caption)
            .foregroundStyle(AmberTheme.amber)
    }

    // MARK: - Event Timeline

    private var eventTimeline: some View {
        VStack(alignment: .leading, spacing: DOSSpacing.xs) {
            Text("TIMELINE")
                .dosHeader(AmberTheme.amber)
                .padding(.bottom, 4)

            if let events = store.state.dailyDigestEvents {
                let timelineItems = buildTimelineItems(events: events)
                if timelineItems.isEmpty {
                    Text("NO EVENTS LOGGED")
                        .font(DOSTypography.caption)
                        .foregroundStyle(AmberTheme.amber)
                } else {
                    ForEach(timelineItems, id: \.id) { item in
                        HStack(spacing: DOSSpacing.sm) {
                            Text(item.timeString)
                                .font(DOSTypography.caption)
                                .foregroundStyle(AmberTheme.amber)
                                .frame(width: 45, alignment: .leading)
                            Text(item.label)
                                .font(DOSTypography.caption)
                                .foregroundStyle(item.color)
                        }
                    }
                }
            } else {
                DOSLoadingLine()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Loading / No Data States

    private var loadingView: some View {
        VStack(spacing: DOSSpacing.md) {
            Spacer()
            DOSLoadingLine(label: "READING THE DAY", font: DOSTypography.body)
            Spacer()
        }
        .frame(minHeight: 200)
    }

    private var noDataView: some View {
        VStack {
            Spacer()
            DOSEmptyState(
                title: "NO DATA FOR THIS DAY",
                symbol: "calendar",
                detail: isToday
                    ? "Nothing saved yet today. Readings come in by themselves; meals you log appear here."
                    : "No readings or entries were saved on this day.",
                action: isToday
                    ? (label: "LOG A MEAL", handler: { sheets.present(.meal) })
                    : (label: "BACK TO TODAY", handler: showToday)
            )
            Spacer()
        }
        .frame(minHeight: 200)
    }

    // MARK: - Helpers

    private var isToday: Bool {
        Calendar.current.isDateInToday(selectedDate)
    }

    private var dateLabel: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE MMM d"
        return formatter.string(from: selectedDate).uppercased()
    }

    private func navigateDate(by days: Int) {
        guard let newDate = Calendar.current.date(byAdding: .day, value: days, to: selectedDate) else { return }
        guard newDate.startOfDay <= Date() else { return }
        selectedDate = newDate
        followsToday = isToday
        store.dispatch(.loadDailyDigest(date: newDate))
    }

    private func showToday() {
        guard !isToday else { return }
        selectedDate = Date()
        followsToday = true
        store.dispatch(.loadDailyDigest(date: selectedDate))
    }

    private func refresh() {
        if followsToday, !isToday { selectedDate = Date() }
        store.dispatch(.loadDailyDigest(date: selectedDate))
        loadFood()
    }

}

// MARK: - AI Insight Content

/// Renders the daily-digest insight text with paragraph + bullet structure.
/// The AI prompt asks for a short opening paragraph followed by 2–4
/// bullet points starting with `- `; this view splits the response
/// accordingly and renders bullets with a cgaCyan glyph.
///
/// Falls back gracefully: if the response has no bullets, it renders as
/// a single paragraph; old cached insights from previous prompt
/// versions still display correctly.
// MARK: - Structured insight card (DOS infographic)

/// Renders the structured DigestInsight as a small DOS infographic:
/// grade-tinted headline, fact chips, "> " prompt tips, and an earned
/// cheer line with a phosphor pulse — revealed as a staged CRT cascade.
private struct DigestInsightCard: View {
    let insight: DigestInsight

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealedStages = 0
    @State private var cheerPulse = false

    private var gradeColor: Color {
        switch insight.grade {
        case .good: return AmberTheme.cgaGreen
        case .mixed: return AmberTheme.amber
        case .rough: return AmberTheme.cgaRed
        }
    }

    private func toneColor(_ tone: DigestInsight.Tone) -> Color {
        switch tone {
        case .good: return AmberTheme.cgaGreen
        case .warn: return AmberTheme.amber
        case .bad: return AmberTheme.cgaRed
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DOSSpacing.sm) {
            // Stage 0: headline with grade block glyph
            HStack(spacing: DOSSpacing.xs) {
                Rectangle()
                    .fill(gradeColor)
                    .frame(width: 6, height: 14)
                    .accessibilityHidden(true)
                Text(verbatim: insight.headline)
                    .font(DOSTypography.mono(size: 15, weight: .bold))
                    .foregroundStyle(AmberTheme.amberLight)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .stagedReveal(0, revealed: revealedStages)

            // Stage 1: fact chips
            if !insight.facts.isEmpty {
                HStack(spacing: DOSSpacing.xs) {
                    ForEach(insight.facts.indices, id: \.self) { idx in
                        let fact = insight.facts[idx]
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: fact.label)
                                .font(DOSTypography.mono(size: 9, weight: .medium))
                                .foregroundStyle(AmberTheme.amber)
                                .lineLimit(1)
                            Text(verbatim: fact.value)
                                .font(DOSTypography.mono(size: 14, weight: .bold))
                                .foregroundStyle(toneColor(fact.tone))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        .padding(.horizontal, DOSSpacing.xs)
                        .padding(.vertical, DOSSpacing.xxs)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .overlay(
                            Rectangle()
                                .stroke(toneColor(fact.tone).opacity(0.5), lineWidth: 1)
                        )
                    }
                }
                .stagedReveal(1, revealed: revealedStages)
            }

            // Stage 2: tips as prompt lines
            if !insight.tips.isEmpty {
                VStack(alignment: .leading, spacing: DOSSpacing.xs) {
                    ForEach(insight.tips.indices, id: \.self) { idx in
                        HStack(alignment: .firstTextBaseline, spacing: DOSSpacing.xs) {
                            Text(verbatim: ">")
                                .font(DOSTypography.mono(size: 13, weight: .bold))
                                .foregroundStyle(AmberTheme.cgaCyan)
                            Text(verbatim: insight.tips[idx])
                                .font(DOSTypography.bodySmall)
                                .foregroundStyle(AmberTheme.amberLight)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .stagedReveal(2, revealed: revealedStages)
            }

            // Stage 3: earned cheer with phosphor pulse
            if let cheer = insight.cheer {
                HStack(spacing: DOSSpacing.xs) {
                    Text(verbatim: "★")
                        .font(DOSTypography.mono(size: 12, weight: .bold))
                    Text(verbatim: cheer)
                        .font(DOSTypography.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(AmberTheme.cgaGreen)
                .dosGlowLarge(color: AmberTheme.cgaGreen.opacity(cheerPulse ? 0.9 : 0.3))
                .opacity(cheerPulse ? 1 : 0.82)
                .stagedReveal(3, revealed: revealedStages)
            }
        }
        .onAppear {
            guard !reduceMotion else {
                // No cascade, no pulse — everything static at full brightness.
                revealedStages = 4
                cheerPulse = true
                return
            }
            // CRT boot cascade. Async-stepped, not a synchronous
            // withAnimation loop: same-tick writes to one @State coalesce
            // into a single fade instead of staggering.
            Task { @MainActor in
                for stage in 0...3 {
                    withAnimation(AnimationTokens.easeReveal) {
                        revealedStages = stage + 1
                    }
                    try? await Task.sleep(for: .milliseconds(180))
                }
                withAnimation(AnimationTokens.pulse) {
                    cheerPulse = true
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: accessibilitySummary))
    }

    /// One punctuated sentence instead of a run-on of combined children.
    private var accessibilitySummary: String {
        var parts = [insight.headline]
        parts.append(contentsOf: insight.facts.map { "\($0.label): \($0.value)" })
        parts.append(contentsOf: insight.tips.map { "Tip: \($0)" })
        if let cheer = insight.cheer { parts.append(cheer) }
        return parts.joined(separator: ". ")
    }
}

/// Legacy fallback renderer: insights saved before the structured JSON
/// format (paragraph + "- " bullets), and any response DigestInsight.parse
/// rejects, render as plain text via this view.
private struct AIInsightContent: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(blocks.indices, id: \.self) { idx in
                switch blocks[idx] {
                case .paragraph(let s):
                    Text(LocalizedStringKey(s))
                        .font(DOSTypography.body)
                        .foregroundStyle(AmberTheme.amberLight)
                        .fixedSize(horizontal: false, vertical: true)
                case .bullet(let s):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•")
                            .font(DOSTypography.body)
                            .foregroundStyle(AmberTheme.cgaCyan)
                        Text(LocalizedStringKey(s))
                            .font(DOSTypography.body)
                            .foregroundStyle(AmberTheme.amberLight)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private var blocks: [Block] {
        var result: [Block] = []
        var paragraphLines: [String] = []

        func flushParagraph() {
            if !paragraphLines.isEmpty {
                result.append(.paragraph(paragraphLines.joined(separator: " ")))
                paragraphLines = []
            }
        }

        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                flushParagraph()
            } else if trimmed.hasPrefix("- ") {
                flushParagraph()
                result.append(.bullet(String(trimmed.dropFirst(2))))
            } else if trimmed.hasPrefix("• ") {
                flushParagraph()
                result.append(.bullet(String(trimmed.dropFirst(2))))
            } else {
                paragraphLines.append(trimmed)
            }
        }
        flushParagraph()
        return result
    }

    private enum Block: Hashable {
        case paragraph(String)
        case bullet(String)
    }
}

// MARK: - Timeline Item

private struct TimelineItem: Identifiable {
    let id = UUID()
    let timestamp: Date
    let timeString: String
    let label: String
    let color: Color

    /// Journal notes are the one timeline row with no counterpart on the chart —
    /// `EventMarkerType` deliberately has no `.note` case (adding one ripples
    /// into EntryGroupListOverlay and the Log; out of scope for DMNC-1485). So notes get one
    /// named role here rather than a bare token at the call site, and
    /// `DigestColorRoutingGuardTests` still catches any *event* row that tries
    /// to diverge from `EventMarkerType.color` again.
    ///
    /// Shares amberLight with `.correction` insulin — acceptable because notes
    /// carry a `[TAG]` prefix and prose, so the two rows never read alike.
    static let noteColor = AmberTheme.amberLight
}

private func buildTimelineItems(events: DailyDigestEvents) -> [TimelineItem] {
    let timeFormatter = DateFormatter()
    timeFormatter.dateFormat = "HH:mm"

    var items: [TimelineItem] = []

    for meal in events.meals {
        let carbs = meal.carbsGrams.map { "\(Int($0.rounded()))g" } ?? "?"
        items.append(TimelineItem(
            timestamp: meal.timestamp,
            timeString: timeFormatter.string(from: meal.timestamp),
            label: "\(meal.mealDescription) \(carbs)",
            color: EventMarkerType.meal.color
        ))
    }

    for ins in events.insulin {
        items.append(TimelineItem(
            timestamp: ins.starts,
            timeString: timeFormatter.string(from: ins.starts),
            label: "\(String(format: "%.1f", ins.units))U \(ins.type.description)",
            color: ins.type.markerType.color
        ))
    }

    for ex in events.exercise {
        items.append(TimelineItem(
            timestamp: ex.startTime,
            timeString: timeFormatter.string(from: ex.startTime),
            label: "\(ex.activityType) \(Int(ex.durationMinutes))min",
            color: EventMarkerType.exercise.color
        ))
    }

    for note in events.notes {
        let tag = note.tag.map { "[\($0.localizedDescription)] " } ?? ""
        items.append(TimelineItem(
            timestamp: note.timestamp,
            timeString: timeFormatter.string(from: note.timestamp),
            label: "\(tag)\(note.text)",
            color: TimelineItem.noteColor
        ))
    }

    return items.sorted { $0.timestamp < $1.timestamp }
}

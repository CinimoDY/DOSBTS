//
//  UnifiedFoodEntryView.swift
//  DOSBTSApp
//

import SwiftUI

/// Pure mapping of the hypo-filtered food entry sheet's structural decisions.
/// During a treatment cycle the MEAL button routes here (R8); a user with
/// zero hypo favourites and zero recents must still have a way to log carbs,
/// so the escape row is always present in filtered mode (DMNC-1028). The view
/// renders this; `HypoFilteredEntryModelTests` pins the no-dead-end guarantee.
struct HypoFilteredEntryModel: Equatable {
    /// "NO HYPO TREATMENTS CONFIGURED" — shown when filtering yields no chips.
    let showsEmptyHypoMessage: Bool
    /// "LOG OTHER FOOD" manual-entry escape row.
    let showsEscapeRow: Bool
    /// "OTHER FAVOURITES" section: every favourite not flagged as a hypo
    /// treatment, each a 1-tap treatment log (DMNC-1564).
    let showsOtherFavourites: Bool

    static func make(
        hypoFavoriteCount: Int,
        otherFavoriteCount: Int = 0,
        filterToHypoTreatments: Bool
    ) -> HypoFilteredEntryModel {
        HypoFilteredEntryModel(
            showsEmptyHypoMessage: filterToHypoTreatments && hypoFavoriteCount == 0,
            showsEscapeRow: filterToHypoTreatments,
            showsOtherFavourites: filterToHypoTreatments && otherFavoriteCount > 0
        )
    }
}

/// Pure "in-memory recents + DB search hits → displayed rows" mapping for the
/// food entry sheet's RECENT section (DMNC-1484).
///
/// The search box used to filter only `state.recentMealEntries`, so any food
/// older than the recents cap was unreachable by any means. A query of at least
/// `minQueryLength` characters now also hits the database; this model merges the
/// two sources and — critically — rejects results belonging to a *stale* query.
///
/// Stale rejection is load-bearing: `Store.dispatch` fires each middleware
/// publisher and never cancels in-flight work, so typing `ap` then `app` can
/// land the slower `ap` result last and paint the wrong rows. Every result
/// payload carries the query it answered (`MealHistoryResults.query`); anything
/// that doesn't match the current normalized query is ignored and the view stays
/// in its searching state.
///
/// Search is deliberately live in BOTH the normal and the hypo-filtered sheet:
/// the RECENT section is already identical in both modes, and suppressing search
/// during a treatment cycle would produce "No matches" for a food that
/// demonstrably exists — exactly the dead end this change exists to remove.
struct FoodHistorySearchModel: Equatable {
    /// Rows to render in the RECENT section, in display order.
    let rows: [MealEntry]
    /// A search is in flight: the query is long enough, but no result answering
    /// it has landed yet. `rows` still holds the in-memory matches meanwhile.
    let isSearching: Bool

    /// Same threshold as the ASK AI row, so history search and ASK AI appear
    /// together rather than out of phase.
    static let minQueryLength = 3
    /// Mirrors the ASK AI clamp.
    static let maxQueryLength = 500

    /// Trim + clamp. The VIEW calls this exactly once per query — at dispatch
    /// time and for the staleness comparison — and everything downstream echoes
    /// the result verbatim.
    ///
    /// Deliberately NOT idempotent-safe to re-apply: `prefix(maxQueryLength)` can
    /// leave trailing whitespace that a second `trimmingCharacters` would eat, so
    /// re-normalizing an already-normalized query can shorten it. Anything that
    /// re-normalized downstream would echo a key the view can never match, and
    /// the sheet would search forever (typing more cannot recover it, since
    /// appending does not change `prefix`). Pinned by
    /// `normalizedQueryIsNotIdempotent`.
    static func normalizedQuery(_ raw: String) -> String {
        String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxQueryLength))
    }

    static func make(
        query: String,
        recents: [MealEntry],
        results: MealHistoryResults?
    ) -> FoodHistorySearchModel {
        let normalized = normalizedQuery(query)

        guard !normalized.isEmpty else {
            return FoodHistorySearchModel(rows: recents, isSearching: false)
        }

        let local = recents.filter {
            $0.mealDescription.localizedCaseInsensitiveContains(normalized)
        }

        // Below the threshold the in-memory filter is the whole answer — no DB
        // round-trip, so nothing to wait for.
        guard normalized.count >= minQueryLength else {
            return FoodHistorySearchModel(rows: local, isSearching: false)
        }

        guard let results else {
            return FoodHistorySearchModel(rows: local, isSearching: true)
        }

        if results.query == normalized {
            return FoodHistorySearchModel(rows: merge(local: local, hits: results.entries), isSearching: false)
        }

        // Narrowing a query ("app" → "appl"): a contains-hit set for the longer
        // needle is a SUBSET of the shorter needle's, so the previous result can
        // be re-filtered in Swift and kept on screen while the fresh read is in
        // flight. Without this the rows collapse to the in-memory subset for
        // 250ms and then regrow — a visible flinch on every keystroke.
        // `isSearching` stays true because the old result was `limit`-capped and
        // may be missing rows the narrower query would have reached.
        if normalized.hasPrefix(results.query) {
            let narrowed = results.entries.filter {
                $0.mealDescription.localizedCaseInsensitiveContains(normalized)
            }
            return FoodHistorySearchModel(rows: merge(local: local, hits: narrowed), isSearching: true)
        }

        // Any other mismatch is a STALE result — an older, slower query landing
        // late. Ignore it entirely and keep waiting.
        return FoodHistorySearchModel(rows: local, isSearching: true)
    }

    /// Recents first, then DB hits that aren't already present. Recents win over
    /// duplicates: same food, fresher row. Dedupe on name, case-insensitively
    /// (`.lowercased()` folds non-ASCII too, unlike SQL's `COLLATE NOCASE`).
    private static func merge(local: [MealEntry], hits: [MealEntry]) -> [MealEntry] {
        var seen = Set(local.map { $0.mealDescription.lowercased() })
        var merged = local
        for entry in hits {
            let key = entry.mealDescription.lowercased()
            guard !seen.contains(key) else { continue }
            seen.insert(key)
            merged.append(entry)
        }
        return merged
    }
}

struct UnifiedFoodEntryView: View {
    @EnvironmentObject var store: DirectStore
    @EnvironmentObject var addedHighlighter: AddedEntryHighlighter
    @EnvironmentObject var loggedEntryToast: LoggedEntryToastController
    @EnvironmentObject var sheets: SheetCoordinator
    @Environment(\.dismiss) var dismiss

    var filterToHypoTreatments: Bool = false
    /// Hypo mode only: the time picked in the low prompt, used for what is logged here.
    var treatmentTakenAt: Date?
    /// Input from before a low prompt replaced this sheet.
    var kept: EntryDraft?

    @State private var didRestore = false
    @State private var keptMeal: ManualMealDraft?
    @State private var showingKeptMeal = false
    /// Handed to the plate once, then cleared so the next PHOTO starts empty.
    @State private var keptPlate: PlateDraft?
    @State private var searchText = ""
    @State private var showingFavoriteManagement = false
    @State private var quickExpanded = false
    @StateObject private var toast = LoggedMealToastController()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var relogMeal: MealEntry?
    @State private var showingAnalysis = false
    @State private var showingScanner = false
    /// PHOTO asked for by Siri: go on to the camera without another tap.
    @State private var opensCamera = false
    /// All matches instead of the first few. Only matters while searching.
    @State private var showsAllMatches = false
    @State private var searchDebounceTask: DispatchWorkItem?
    /// Bumped to force the mic down before SCAN/PHOTO push — `AVCaptureSession`
    /// and `AVAudioEngine` must never run at the same time (DMNC-1486 R1).
    @State private var dictationStopToken = 0
    /// Entry logged straight from a FAVOURITES chip. The chips sit ABOVE the RECENT
    /// list, so the follow-the-new-entry scroll below would push them off screen
    /// and force a scroll back up before the next tap — the exact opposite of
    /// what the chips are for (log several items in a row). Chip logs park their id
    /// here and the follow skips it; every other path (staging plate, recents
    /// hold-to-log, photo analysis) still follows as before.
    @State private var quickLoggedID: UUID?
    /// Last hold-logged source + entry (both FAVOURITES and RECENT); drives count mode only.
    @State private var lastQuickLog: (sourceKey: String, entryID: UUID, at: Date)?
    /// Count mode (DMNC-1562): second hold on the same source inside
    /// `QuantityCommit.rearmWindow` opens a stepper instead of a duplicate entry.
    @State private var countSession: QuantityCommitSession?
    @State private var countIdleTask: Task<Void, Never>?

    private var displayedFavorites: [FavoriteFood] {
        if filterToHypoTreatments {
            return store.state.favoriteFoodValues.filter(\.isHypoTreatment)
        }
        return store.state.favoriteFoodValues
    }

    /// Hypo mode only: favourites NOT flagged as hypo treatments (DMNC-1564).
    private var otherFavorites: [FavoriteFood] {
        store.state.favoriteFoodValues.filter { !$0.isHypoTreatment }
    }

    private var entryModel: HypoFilteredEntryModel {
        HypoFilteredEntryModel.make(
            hypoFavoriteCount: displayedFavorites.count,
            otherFavoriteCount: filterToHypoTreatments ? otherFavorites.count : 0,
            filterToHypoTreatments: filterToHypoTreatments
        )
    }

    private var searchModel: FoodHistorySearchModel {
        FoodHistorySearchModel.make(
            query: lookupText,
            recents: store.state.recentMealEntries,
            results: store.state.mealHistoryResults
        )
    }

    var body: some View {
        // Resolve the structural model once per render (it filters favourites).
        let model = entryModel
        // Same for the search model — it filters + merges two collections.
        let search = searchModel
        // NavigationStack, not NavigationView: navigationDestination modifiers
        // (relog + ASK AI) are silently ignored inside NavigationView.
        return NavigationStack {
            ScrollViewReader { scrollProxy in
            List {
                if filterToHypoTreatments {
                    if let treatmentTakenAt {
                        Text("Taken at \(treatmentTakenAt.toLocalTime())")
                            .font(DOSTypography.caption)
                            .foregroundStyle(AmberTheme.amber)
                    }
                    if model.showsEmptyHypoMessage {
                        Section {
                            DOSEmptyState(
                                title: "NO HYPO TREATMENTS CONFIGURED",
                                detail: "Tap any favourite or recent food below to log it as your treatment"
                            )
                        }
                    } else {
                        favoritesSection
                    }
                    if model.showsOtherFavourites {
                        otherFavoritesSection
                    }
                } else if !filteredFavorites.isEmpty {
                    favoritesSection
                }

                if !foodsAroundNow.isEmpty {
                    foodsAroundNowSection
                }

                recentsSection(search)

                if model.showsEscapeRow {
                    escapeSection
                } else {
                    notInListSection
                    askAISection
                }
            }
            .listStyle(.grouped)
            .scrollContentBackground(.hidden)
            .background(AmberTheme.dosBlack)
            // Pinned above the list, so it never scrolls away from the results.
            .safeAreaInset(edge: .top, spacing: 0) { inputField }
            // Follow the just-logged entry: once the reloaded recents contain
            // it, bring its (still glowing) row into view so the user sees
            // where the meal landed.
            .onChange(of: store.state.recentMealEntries) { _, recents in
                guard let id = addedHighlighter.highlightedID,
                      id != quickLoggedID,
                      recents.contains(where: { $0.id == id }) else { return }
                withAnimation(AnimationTokens.easeStandard) {
                    scrollProxy.scrollTo(id, anchor: .center)
                }
            }
            // Reaching past the in-memory recents into the full history
            // (DMNC-1484). Debounced so a burst of keystrokes costs one query.
            .onChange(of: searchText) { _, newValue in
                showsAllMatches = false
                debounceHistorySearch(newValue)
            }
            .dosNavigationTitle(filterToHypoTreatments ? "Hypo Treatment" : "Log Meal")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Done") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showingFavoriteManagement = true
                    } label: {
                        Image(systemName: "gear")
                            .foregroundStyle(AmberTheme.amberDark)
                    }
                }
            }
            .overlay(alignment: .bottom) {
                Group {
                    if let meal = toast.meal {
                        LoggedMealToast(meal: meal) {
                            if let undo = toast.undoAction {
                                undo()
                            } else {
                                store.dispatch(.deleteMealEntry(mealEntry: meal))
                            }
                            toast.dismiss()
                        }
                    }
                }
                .animation(AnimationTokens.easeStandard, value: toast.meal)
            }
            // No .navigationBarHidden: FoodPhotoAnalysisView's title + Cancel live
            // in the toolbar, which the parent NavigationStack's bar hosts.
            .navigationDestination(item: $relogMeal) { meal in
                FoodPhotoAnalysisView(relogMeal: meal, kept: keptPlate)
                    .environmentObject(store)
            }
            .navigationDestination(isPresented: $showingKeptMeal) {
                if let meal = keptMeal {
                    manualEntry(timestamp: meal.timestamp, description: meal.description, carbs: meal.carbsGrams)
                }
            }
            .onChange(of: relogMeal == nil && !showingAnalysis) { _, isPlateClosed in
                guard isPlateClosed else { return }
                keptPlate = nil
                opensCamera = false
                sheets.restoredFormClosed()
            }
            .onChange(of: showingKeptMeal) { _, isShowing in
                if !isShowing { sheets.restoredFormClosed() }
            }
            // PHOTO and ASK AI: the same plate, with or without a question sent.
            .navigationDestination(isPresented: $showingAnalysis) {
                FoodPhotoAnalysisView(kept: keptPlate, opensCamera: opensCamera)
                    .environmentObject(store)
            }
            .navigationDestination(isPresented: $showingScanner) {
                // No .navigationBarHidden here: BarcodeScannerView's Cancel lives
                // in the toolbar, which the parent NavigationStack's bar hosts.
                BarcodeScannerView()
                    .environmentObject(store)
            }
            }
        }
        .sheet(isPresented: $showingFavoriteManagement) {
            FavoriteManagementView()
                .environmentObject(store)
        }
        .onAppear {
            store.dispatch(.loadFavoriteFoodValues)
            store.dispatch(.loadRecentMealEntries)
            // A result that landed AFTER the last onDisappear is still resident
            // (the middleware publisher outlives the sheet), so a reopen with the
            // same query would paint cached rows before the fresh read. Drop it,
            // then re-arm if the field still holds a searchable query — on a
            // fresh sheet `searchText` is "" and this is a no-op.
            clearHistoryResults()
            restoreKept()
            debounceHistorySearch(searchText)
            takeFoodEntryRequest()
        }
        .onChange(of: store.state.foodEntryRequest) { _, _ in takeFoodEntryRequest() }
        .keepsDraft(\.foodSearch, searchText)
        // Re-arm after backgrounding. A debounce timer that fired while the scene
        // was inactive was swallowed by the middleware's `.active` guard, and the
        // middleware deliberately does not re-trigger on `.setAppState(.active)`
        // — so without this the sheet spins forever: `searchText` is unchanged,
        // so its `.onChange` never re-fires. Guarded on `isSearching` so a
        // healthy, already-answered query doesn't re-query on every foreground.
        .onChange(of: store.state.appState) { _, phase in
            guard phase == .active, searchModel.isSearching else { return }
            debounceHistorySearch(searchText)
        }
        // Attached to the NavigationStack, NOT the List: pushing a destination
        // (relog plate / ASK AI) tears the List down, and clearing results there
        // would leave a stale query searching forever when the user pops back.
        .onDisappear {
            countIdleTask?.cancel()
            countIdleTask = nil
            searchDebounceTask?.cancel()
            searchDebounceTask = nil
            clearHistoryResults()
        }
    }

    private func restoreKept() {
        guard !didRestore else { return }
        didRestore = true
        // An answer for a scanner that a prompt replaced belongs to no plate here.
        store.dispatch(.setFoodAnalysisResult(result: nil))
        guard let kept else { return }
        searchText = kept.foodSearch
        if let plate = kept.plate {
            keptPlate = plate
            if let meal = plate.relogMeal {
                relogMeal = meal
            } else {
                showingAnalysis = true
            }
        } else if let meal = kept.manualMeal {
            keptMeal = meal
            showingKeptMeal = true
        }
    }

    /// Starts where Siri was asked to. A form that is already open is left alone: it
    /// may hold food that isn't logged yet.
    private func takeFoodEntryRequest() {
        guard !filterToHypoTreatments, let request = store.state.foodEntryRequest else { return }
        store.dispatch(.setFoodEntryRequest(request: nil))

        let isFormOpen = showingAnalysis || showingScanner || showingKeptMeal || relogMeal != nil
        guard request.isCurrent(), !isFormOpen else { return }

        switch request.kind {
        case .photo:
            opensCamera = true
            openCamera($showingAnalysis)
        case .barcode:
            openCamera($showingScanner)
        case .estimate(let meal):
            searchText = meal
            askAI(FoodHistorySearchModel.normalizedQuery(meal))
        }
    }

    // MARK: - Favorites Section

    @ViewBuilder
    private var favoritesSection: some View {
        Section {
            if quickExpanded {
                // All favourites in a wrapping grid — the chevron promised it.
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 96, maximum: 160), spacing: DOSSpacing.xs, alignment: .leading)],
                    alignment: .leading,
                    spacing: DOSSpacing.xs
                ) {
                    ForEach(filteredFavorites) { favorite in
                        favoriteChip(favorite)
                    }
                }
                .padding(.vertical, DOSSpacing.xs)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: DOSSpacing.md, bottom: 0, trailing: DOSSpacing.md))
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: DOSSpacing.xs) {
                        ForEach(filteredFavorites.prefix(8)) { favorite in
                            favoriteChip(favorite)
                        }
                    }
                    .padding(.vertical, DOSSpacing.xs)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: DOSSpacing.md, bottom: 0, trailing: DOSSpacing.md))
            }

            if countSession?.fromFavorite == true {
                countRow
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: DOSSpacing.md, bottom: 0, trailing: DOSSpacing.md))
            }
        } header: {
            Button {
                withAnimation(AnimationTokens.easeSnap) {
                    quickExpanded.toggle()
                }
            } label: {
                HStack(spacing: DOSSpacing.xs) {
                    Text("FAVOURITES").dosHeader()
                    Image(systemName: "chevron.right")
                        .font(DOSTypography.mono(size: 9, weight: .semibold))
                        .foregroundStyle(AmberTheme.amber)
                        .rotationEffect(.degrees(quickExpanded ? 90 : 0))
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(quickExpanded ? "Collapse quick favourites" : "Show all quick favourites")
        }
    }

    /// Hypo mode only (DMNC-1564): non-hypo favourites as 1-tap treatment logs.
    /// Amber, not green — green stays the "flagged hypo treatment" cue. No hold
    /// gesture, no staging plate (DMNC-796 R4).
    @ViewBuilder
    private var otherFavoritesSection: some View {
        let others = filteredOtherFavorites
        if !others.isEmpty || searchText.isEmpty {
            Section {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 96, maximum: 160), spacing: DOSSpacing.xs, alignment: .leading)],
                    alignment: .leading,
                    spacing: DOSSpacing.xs
                ) {
                    ForEach(others) { favorite in
                        AmberChip(
                            label: favorite.chipLabel,
                            subtitle: favorite.carbsGrams.map { "\(Int($0.rounded()))g" },
                            variant: .quick
                        ) {
                            logHypoTreatment(favorite)
                        }
                    }
                }
                .padding(.vertical, DOSSpacing.xs)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: DOSSpacing.md, bottom: 0, trailing: DOSSpacing.md))
            } header: {
                Text("OTHER FAVOURITES").dosHeader()
            }
        }
    }

    @ViewBuilder
    private func favoriteChip(_ favorite: FavoriteFood) -> some View {
        if favorite.isHypoTreatment {
            // Hypo treatments stay 1-tap direct log with no hold gesture
            // (R4, KTD-7) — staging or holding during a hypo is wrong.
            AmberChip(
                label: favorite.chipLabel,
                subtitle: favorite.carbsGrams.map { "\(Int($0.rounded()))g" },
                variant: .quick,
                tint: AmberTheme.cgaGreen
            ) {
                if filterToHypoTreatments {
                    logHypoTreatment(favorite)
                } else {
                    logFavorite(favorite)
                }
            }
        } else {
            HoldToCommitProgress(
                onTap: { stageFavorite(favorite) },
                onCommit: { logFavorite(favorite) }
            ) {
                AmberChipLabel(
                    label: favorite.chipLabel,
                    subtitle: favorite.carbsGrams.map { "\(Int($0.rounded()))g" },
                    variant: .quick
                )
            }
        }
    }

    // MARK: - Recents Section

    @ViewBuilder
    private func recentsSection(_ search: FoodHistorySearchModel) -> some View {
        Section {
            if search.rows.isEmpty {
                if searchText.isEmpty {
                    Text("Log your first meal to see recents here")
                        .font(DOSTypography.bodySmall)
                        .foregroundStyle(AmberTheme.amber)
                } else if search.isSearching {
                    searchingRow
                } else {
                    Text("No matches for \"\(lookupText)\"")
                        .font(DOSTypography.bodySmall)
                        .foregroundStyle(AmberTheme.amber)
                }
            } else {
                ForEach(visibleRows(search)) { meal in
                    if filterToHypoTreatments {
                        // Hypo mode (DMNC-1564): plain 1-tap treatment log. No
                        // hold gesture, no staging plate, no count mode (R4).
                        Button {
                            logHypoTreatment(FavoriteFood.from(mealEntry: meal))
                        } label: {
                            MealItemRow(meal: meal, variant: .recent)
                        }
                        .buttonStyle(.plain)
                        .id(meal.id)
                        .dosAddedHighlight(addedHighlighter.highlightedID == meal.id)
                        .swipeActions(edge: .trailing) {
                            Button {
                                addToFavorites(meal)
                            } label: {
                                Label("Add to Favorites", systemImage: "star")
                            }
                            .tint(AmberTheme.amber)
                        }
                    } else {
                    // Tap stages, hold insta-logs. No context menu — it can't
                    // coexist with the hold recognizer (DMNC-796 KTD-3). The
                    // swipe affordance hangs off the hold wrapper, not inside
                    // the row, so it reliably reaches the List row.
                    pastMealRow(meal)
                        .id(meal.id)
                        .dosAddedHighlight(addedHighlighter.highlightedID == meal.id)

                    // Count mode (DMNC-1562): a sibling row, never nested inside the
                    // hold wrapper's Button — nested Buttons would fight for taps.
                    // Holding the meal row above still increments the count.
                    if showsCountRow(in: meal) {
                        countRow
                    }
                    }
                }

                if visibleRows(search).count < search.rows.count {
                    Button {
                        showsAllMatches = true
                    } label: {
                        Text("SHOW ALL \(search.rows.count)")
                            .font(DOSTypography.caption)
                            .foregroundStyle(AmberTheme.amberSoft)
                    }
                }

                // In-memory matches are already on screen; the history query is
                // still running and may append older foods below them.
                if search.isSearching {
                    searchingRow
                }
            }
        } header: {
            VStack(alignment: .leading, spacing: DOSSpacing.xs) {
                // Once, above the first rows that can be held.
                if !filterToHypoTreatments, foodsAroundNow.isEmpty, !search.rows.isEmpty {
                    holdHint
                }
                Text(searchText.isEmpty ? "RECENT" : "EATEN BEFORE").dosHeader()
            }
        }
        .listRowBackground(AmberTheme.dosBlack)
    }

    private func pastMealRow(_ meal: MealEntry) -> some View {
        HoldToCommitProgress(
            onTap: { openOnStagingPlate(meal) },
            onCommit: { logRecent(meal) }
        ) {
            MealItemRow(meal: meal, variant: .recent)
        }
        .swipeActions(edge: .trailing) {
            Button {
                addToFavorites(meal)
            } label: {
                Label("Add to Favorites", systemImage: "star")
            }
            .tint(AmberTheme.amber)
        }
    }

    /// Foods often logged around this time of day.
    private var foodsAroundNow: [MealEntry] {
        guard !filterToHypoTreatments, searchText.isEmpty else { return [] }
        return store.state.foodsAroundNow?.foods ?? []
    }

    private var foodsAroundNowSection: some View {
        Section {
            ForEach(foodsAroundNow) { meal in
                // The same meal can be under RECENT too, so it needs an id of its own.
                pastMealRow(meal).id("around-\(meal.id)")
            }
        } header: {
            VStack(alignment: .leading, spacing: DOSSpacing.xs) {
                holdHint
                Text("Often around \((store.state.foodsAroundNow?.hour ?? Date()).toLocalTime())").dosHeader()
            }
        }
        .listRowBackground(AmberTheme.dosBlack)
    }

    private var holdHint: some View {
        Text("Tap to check first. Hold to log now.")
            .font(DOSTypography.caption)
            .textCase(nil)
            .foregroundStyle(AmberTheme.amberSoft)
    }

    /// FiguresLoadingView, never a system spinner (StyleGuard rule 6).
    private var searchingRow: some View {
        HStack(spacing: DOSSpacing.xs) {
            FiguresLoadingView.inline
            Text("Searching history...")
                .font(DOSTypography.bodySmall)
                .foregroundStyle(AmberTheme.amberSoft)
        }
    }

    // MARK: - Escape Section (filtered mode only)

    /// DMNC-1028: guarantees a way out of the hypo-filtered sheet even with
    /// zero hypo favourites and zero recents. Manual entry only — PHOTO/ASK AI
    /// are deliberately kept out of the hypo flow.
    @ViewBuilder
    private var escapeSection: some View {
        Section {
            manualEntryLink(icon: "keyboard", title: "LOG OTHER FOOD")
        } header: {
            Text("OTHER").dosHeader()
        }
        .listRowBackground(AmberTheme.dosBlack)
    }

    /// Shared "type a meal + carbs" destination. Used by both the NOT IN THE
    /// LIST? section (MANUAL) and the filtered escape row (LOG OTHER FOOD).
    /// Whatever was typed into the field is carried over.
    @ViewBuilder
    private func manualEntryLink(icon: String, title: String) -> some View {
        NavigationLink {
            // No .navigationBarHidden here: AddMealView's Cancel/Add live in the
            // toolbar hosted by the parent NavigationStack's bar (post-#72). Hiding
            // it dropped those buttons — a dead-end mid-hypo from the escape row
            // this feature exists to prevent (DMNC-1028).
            manualEntry(
                timestamp: Date(),
                description: FoodQuickAdd.parse(searchText)?.name ?? lookupText,
                carbs: FoodQuickAdd.parse(searchText)?.carbs
            )
        } label: {
            HStack {
                Image(systemName: icon)
                    .font(DOSTypography.caption)
                Text(title)
                    .font(DOSTypography.bodySmall)
            }
            .foregroundStyle(AmberTheme.amber)
        }
        // Keep the visible label ("MANUAL" / "LOG OTHER FOOD") as the VoiceOver
        // label so the two rows stay distinguishable; the shared destination is
        // described as a hint, not an overriding label (DMNC-1028 review).
        .accessibilityHint("Log a meal by typing carbs")
    }

    private var sheetID: String {
        filterToHypoTreatments ? ActiveSheet.filteredFoodEntry(takenAt: nil).id : ActiveSheet.meal.id
    }

    /// The text in the field has done its job once something is logged from this
    /// sheet. It must not bring the sheet back as if the meal were still missing.
    private func loggedInPlace() {
        sheets.entryLogged(in: sheetID, sheetStaysOpen: true)
    }

    private func manualEntry(timestamp: Date, description: String, carbs: Double?) -> some View {
        AddMealView(timestamp: timestamp, mealDescription: description, carbsGrams: carbs) { time, description, carbs in
            sheets.entryLogged(in: sheetID)
            let mealEntry = MealEntry(timestamp: time, mealDescription: description, carbsGrams: carbs)
            store.dispatch(.addMealEntry(mealEntryValues: [mealEntry]))
            addedHighlighter.flash(mealEntry.id)
            DirectNotifications.shared.hapticNotification(.success)
            loggedEntryToast.stage(.meal(mealEntry))
            dismiss()
        }
    }

    // MARK: - Input field

    /// Voice, barcode and photo all sit inside the one field (DMNC-1784). In hypo
    /// mode it only searches: 1-tap logging needs nothing else (DMNC-796 R4).
    private var inputField: some View {
        FoodInputField(
            text: $searchText,
            prompt: filterToHypoTreatments ? "Search foods" : "e.g. popcorn 40",
            contextualStrings: filterToHypoTreatments ? nil : foodContextualStrings,
            dictationStopToken: dictationStopToken,
            onScan: filterToHypoTreatments ? nil : { openCamera($showingScanner) },
            onPhoto: filterToHypoTreatments || !aiAvailable ? nil : { openCamera($showingAnalysis) }
        )
        .padding(.horizontal, DOSSpacing.md)
        .padding(.vertical, DOSSpacing.xs)
        .background(AmberTheme.dosBlack)
    }

    /// The scanner starts its capture session during the push, so the mic has to
    /// come down first, not after.
    private func openCamera(_ destination: Binding<Bool>) {
        dictationStopToken += 1
        dismissKeyboard()
        destination.wrappedValue = true
    }

    private func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private var aiAvailable: Bool {
        store.state.claudeAPIKeyValid || store.state.aiConsentFoodPhoto
    }

    /// The typed text without a trailing amount; what favourites and history
    /// are searched for.
    private var lookupText: String {
        FoodQuickAdd.searchText(for: searchText)
    }

    /// While searching, long match lists are cut so the rows below stay in reach.
    private func visibleRows(_ search: FoodHistorySearchModel) -> [MealEntry] {
        guard !searchText.isEmpty, !showsAllMatches, !filterToHypoTreatments else { return search.rows }
        return Array(search.rows.prefix(5))
    }

    // MARK: - Not in the list

    private var notInListSection: some View {
        Section {
            if let quickAdd = FoodQuickAdd.parse(searchText) {
                Button {
                    logQuickAdd(quickAdd)
                } label: {
                    HStack {
                        Text("Add \"\(quickAdd.name)\"")
                            .lineLimit(1)
                        Spacer()
                        Text("\(quickAdd.carbsLabel) carbs")
                            .fixedSize()
                    }
                    .font(DOSTypography.bodySmall)
                    .foregroundStyle(AmberTheme.amber)
                }
                .accessibilityHint("Logs it now")
            }

            manualEntryLink(icon: "keyboard", title: "MANUAL")
        } header: {
            Text("NOT IN THE LIST?").dosHeader()
        }
        .listRowBackground(AmberTheme.dosBlack)
    }

    private func logQuickAdd(_ quickAdd: FoodQuickAdd) {
        let entry = MealEntry(timestamp: Date(), mealDescription: quickAdd.name, carbsGrams: quickAdd.carbs)
        exitCountMode()
        lastQuickLog = nil
        store.dispatch(.addMealEntry(mealEntryValues: [entry]))
        DirectNotifications.shared.hapticNotification(.success)
        toast.show(entry)
        addedHighlighter.flash(entry.id)
        dismissKeyboard()
        searchText = ""
        loggedInPlace()
    }

    // MARK: - AI estimate

    /// Last on purpose: it is the only row that costs money.
    @ViewBuilder
    private var askAISection: some View {
        let query = FoodHistorySearchModel.normalizedQuery(searchText)
        if aiAvailable, query.count >= FoodHistorySearchModel.minQueryLength {
            Section {
                if store.state.foodAnalysisLoading {
                    HStack {
                        FiguresLoadingView.inline
                        Text("Analyzing...")
                            .font(DOSTypography.bodySmall)
                            .foregroundStyle(AmberTheme.cgaCyan)
                    }
                } else {
                    // Deliberately NOT a NavigationLink: dispatching flips
                    // foodAnalysisLoading, which swaps this row out, and a link
                    // removed mid-push has its navigation cancelled. The
                    // navigationDestination on the List survives row rebuilds.
                    Button {
                        askAI(query)
                    } label: {
                        HStack {
                            Text("Estimate \"\(query.prefix(30))\"")
                                .lineLimit(1)
                            Spacer()
                            Text("ASK AI")
                                .fixedSize()
                        }
                        .font(DOSTypography.bodySmall)
                        .foregroundStyle(AmberTheme.cgaCyan)
                    }
                }
            } header: {
                Text("AI ESTIMATE (PAID)").dosHeader(AmberTheme.cgaCyan)
            }
            .listRowBackground(AmberTheme.dosBlack)
        }
    }

    private func askAI(_ query: String) {
        // Guard: only dispatch if not already loading/loaded. Consent gate
        // matters: without it the middleware swallows analyzeFoodText silently
        // and the loading flag would stick forever — the destination shows the
        // consent screen instead, and a re-tap after granting starts a real
        // analysis.
        if store.state.aiConsentFoodPhoto,
           !store.state.foodAnalysisLoading, store.state.foodAnalysisResult == nil {
            store.dispatch(.setFoodAnalysisLoading(isLoading: true))
            store.dispatch(.analyzeFoodText(query: query))
        }
        // The text stays in the field for when the user navigates back.
        dictationStopToken += 1
        dismissKeyboard()
        showingAnalysis = true
    }

    // MARK: - Recognition bias

    /// The single biggest quality lever in voice input (DMNC-1486 D5/R3).
    ///
    /// `SFSpeechRecognizer.contextualStrings` takes ~100 short phrases and
    /// weights them during decoding, so seeding it with the foods THIS user
    /// actually logs is what makes "Dextro Energy" and German food nouns come
    /// back spelled right instead of phonetically mangled. Keyboard dictation
    /// cannot do this at all — it is the reason an in-app mic exists.
    ///
    /// Favourites first (the foods worth one tap are the foods most likely to be
    /// spoken), then recents newest-first. Deduped with `lowercased()`, which
    /// folds non-ASCII — the SQL `LIKE`/`NOCASE` trap from DMNC-1484 applies to
    /// case folding generally, not just to search.
    private var foodContextualStrings: [String] {
        SpeechContextPhrases.make(
            store.state.favoriteFoodValues.map(\.mealDescription)
                + store.state.recentMealEntries.map(\.mealDescription)
        )
    }

    // MARK: - Filtering

    /// Favourites stay a purely local filter — the favourites list is small and
    /// fully in memory, so there is nothing further back to reach for.
    private var filteredOtherFavorites: [FavoriteFood] {
        guard !lookupText.isEmpty else { return otherFavorites }
        return otherFavorites.filter {
            $0.mealDescription.localizedCaseInsensitiveContains(lookupText)
        }
    }

    private var filteredFavorites: [FavoriteFood] {
        let base = filterToHypoTreatments ? displayedFavorites : store.state.favoriteFoodValues
        guard !lookupText.isEmpty else { return base }
        return base.filter {
            $0.mealDescription.localizedCaseInsensitiveContains(lookupText)
        }
    }

    // Recents are NO LONGER a purely local filter: past `minQueryLength`
    // characters the query also goes to the database via `.searchMealHistory`
    // and the two sources are merged by `FoodHistorySearchModel` (DMNC-1484).

    /// Debounced history search. Copies ChartView's proven `DispatchWorkItem`
    /// shape (`App/Views/Overview/ChartView.swift`): cancel the pending task on
    /// every keystroke, re-arm, fire once typing settles. 250ms suits a DB
    /// round-trip — ChartView's 100ms is tuned for local chart math.
    private func debounceHistorySearch(_ raw: String) {
        searchDebounceTask?.cancel()
        searchDebounceTask = nil

        let query = FoodHistorySearchModel.normalizedQuery(FoodQuickAdd.searchText(for: raw))
        guard query.count >= FoodHistorySearchModel.minQueryLength else {
            // Back under the threshold (including a cleared field): the
            // in-memory filter is authoritative again, so drop any result set
            // rather than let it resurface behind a shorter query.
            clearHistoryResults()
            return
        }

        // Capture the store itself, not the view struct, so the work item holds
        // exactly what it needs.
        let target = store
        let task = DispatchWorkItem { target.dispatch(.searchMealHistory(query: query)) }
        searchDebounceTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(250), execute: task)
    }

    private func clearHistoryResults() {
        guard store.state.mealHistoryResults != nil else { return }
        store.dispatch(.setMealHistoryResults(results: nil))
    }

    // MARK: - Actions

    private func logFavorite(_ favorite: FavoriteFood) {
        let mealEntry = favorite.toMealEntry()
        let key = QuantityCommit.sourceKey(for: mealEntry.mealDescription)
        // Hypo treatments stay strictly 1-tap: never enter count mode.
        if !favorite.isHypoTreatment, advanceCountMode(sourceKey: key, fromFavorite: true) { return }
        exitCountMode()
        store.dispatch(.addMealEntry(mealEntryValues: [mealEntry]))
        store.dispatch(.logFavoriteFood(favoriteFood: favorite))
        loggedInPlace()
        DirectNotifications.shared.hapticNotification(.success)
        toast.show(mealEntry)
        addedHighlighter.flash(mealEntry.id)
        // Stay put: the chip the user just tapped must still be under their
        // thumb for the next one.
        quickLoggedID = mealEntry.id
        // Hypo treatments never arm count mode.
        lastQuickLog = favorite.isHypoTreatment ? nil : (key, mealEntry.id, Date())
    }

    /// Hypo mode (DMNC-1564): every selectable food is logged AS the treatment
    /// via `.logHypoTreatment` — the only action that records a TreatmentEvent
    /// and starts the countdown. 1-tap only; never count mode or staging.
    /// The stored entry carries the toast entry's id, so UNDO deletes exactly
    /// that one. UNDO also ends the cycle this log started (DMNC-1565), or puts
    /// an earlier treatment that still needs its recheck back.
    private func logHypoTreatment(_ favorite: FavoriteFood) {
        let loggedAt = Date()
        let shown = favorite.toMealEntry(timestamp: treatmentTakenAt ?? loggedAt)
        let earlierExpiry = store.state.pendingRecheckExpiry
        let earlierLoggedAt = store.state.treatmentLoggedAt
        exitCountMode()
        store.dispatch(.logHypoTreatment(
            favorite: favorite,
            alarmFiredAt: store.state.alarmFiredAt ?? loggedAt,
            overrideTimestamp: treatmentTakenAt,
            mealEntryId: shown.id
        ))
        DirectNotifications.shared.hapticNotification(.success)
        toast.show(shown, undo: {
            store.dispatch(.deleteMealEntry(mealEntry: shown))
            if let earlierExpiry {
                store.dispatch(.resumeTreatmentCycle(loggedAt: earlierLoggedAt, expiry: earlierExpiry))
            } else {
                store.dispatch(.dismissTreatmentCycle)
            }
        })
        addedHighlighter.flash(shown.id)
        // Stay put; never follow the new entry (the chips must stay under thumb).
        quickLoggedID = shown.id
        lastQuickLog = nil
    }

    private func stageFavorite(_ favorite: FavoriteFood) {
        // lastUsed bumps at tap time even if the plate is discarded — it is
        // a sort heuristic, not medical data (DMNC-796 KTD-4).
        store.dispatch(.logFavoriteFood(favoriteFood: favorite))
        relogMeal = favorite.toMealEntry()
    }

    private func logRecent(_ meal: MealEntry) {
        let newEntry = FavoriteFood.from(mealEntry: meal).toMealEntry()
        let key = QuantityCommit.sourceKey(for: newEntry.mealDescription)
        if advanceCountMode(sourceKey: key, fromFavorite: false) { return }
        exitCountMode()
        store.dispatch(.addMealEntry(mealEntryValues: [newEntry]))
        loggedInPlace()
        DirectNotifications.shared.hapticNotification(.success)
        toast.show(newEntry)
        addedHighlighter.flash(newEntry.id)
        lastQuickLog = (key, newEntry.id, Date())
    }

    // MARK: - Count mode (DMNC-1562)

    /// Second hold on the same source inside the re-arm window, while the
    /// first entry still exists: open the stepper (count 2) or add one more.
    /// Returns true when the hold was consumed (no new entry is logged).
    private func advanceCountMode(sourceKey: String, fromFavorite: Bool) -> Bool {
        let entries = store.state.mealEntryValues
        // Stepper already open for this source: every hold increments, however
        // long ago the first log was (the window only governs entering).
        if var session = countSession, session.sourceKey == sourceKey {
            guard entries.contains(where: { $0.id == session.entryID }) else {
                // Base entry was UNDOne: leave count mode and log normally.
                exitCountMode()
                return false
            }
            session.count = QuantityCommit.clamped(session.count + 1)
            countSession = session
            lastQuickLog?.at = Date()
            DirectNotifications.shared.hapticNotification(.success)
            restartCountIdleTimer()
            return true
        }

        let hypoKeys = Set(store.state.favoriteFoodValues.filter(\.isHypoTreatment).map {
            QuantityCommit.sourceKey(for: $0.mealDescription)
        })
        guard QuantityCommit.shouldEnterCountMode(
                  lastLogged: lastQuickLog, tappedSourceKey: sourceKey, now: Date(), hypoSourceKeys: hypoKeys),
              let entryID = lastQuickLog?.entryID,
              let base = entries.first(where: { $0.id == entryID }),
              !QuantityCommit.isScaledDescription(base.mealDescription),
              !hypoKeys.contains(QuantityCommit.sourceKey(for: base.mealDescription)) else { return false }
        withAnimation(AnimationTokens.adapted(animation: AnimationTokens.easeStandard, reduceMotion: reduceMotion)) {
            countSession = QuantityCommitSession(
                sourceKey: sourceKey,
                entryID: entryID,
                baseEntry: base,
                fromFavorite: fromFavorite,
                count: QuantityCommit.countRange.lowerBound
            )
        }
        lastQuickLog?.at = Date()
        DirectNotifications.shared.hapticNotification(.success)
        restartCountIdleTimer()
        return true
    }

    private func showsCountRow(in meal: MealEntry) -> Bool {
        guard let session = countSession, !session.fromFavorite else { return false }
        return meal.id == session.entryID
    }

    private var countRow: some View {
        QuantityCommitRow(
            baseDescription: countSession?.baseEntry.mealDescription ?? "",
            baseCarbs: countSession?.baseEntry.carbsGrams,
            count: Binding(
                get: { countSession?.count ?? QuantityCommit.countRange.lowerBound },
                set: { newCount in
                    countSession?.count = QuantityCommit.clamped(newCount)
                    restartCountIdleTimer()
                }
            ),
            onAdd: commitCount,
            onCancel: exitCountMode
        )
    }

    private func commitCount() {
        guard let session = countSession else { return }
        // Undone while the stepper was open: an update would bring it back on screen only.
        guard store.state.mealEntryValues.contains(where: { $0.id == session.entryID }) else {
            exitCountMode()
            return
        }
        let base = session.baseEntry
        let scaledEntry = QuantityCommit.scaled(base, count: session.count)
        store.dispatch(.updateMealEntry(mealEntry: scaledEntry))
        loggedInPlace()
        DirectNotifications.shared.hapticNotification(.success)
        toast.show(scaledEntry, undo: { store.dispatch(.updateMealEntry(mealEntry: base)) })
        // The entry is now a scaled one; a further hold must log fresh.
        lastQuickLog = nil
        exitCountMode()
    }

    private func exitCountMode() {
        countIdleTask?.cancel()
        countIdleTask = nil
        withAnimation(AnimationTokens.adapted(animation: AnimationTokens.easeStandard, reduceMotion: reduceMotion)) {
            countSession = nil
        }
    }

    private func restartCountIdleTimer() {
        countIdleTask?.cancel()
        countIdleTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(QuantityCommit.idleTimeout))
            guard !Task.isCancelled else { return }
            exitCountMode()
        }
    }

    private func openOnStagingPlate(_ meal: MealEntry) {
        relogMeal = meal
    }

    private func addToFavorites(_ meal: MealEntry) {
        store.dispatch(.addFavoriteFoodValues(favoriteFoodValues: [FavoriteFood.from(mealEntry: meal)]))
    }
}

// MARK: - FavoriteManagementView

struct FavoriteManagementView: View {
    @EnvironmentObject var store: DirectStore
    @Environment(\.dismiss) var dismiss

    @State private var editingFavorite: FavoriteFood?

    var body: some View {
        NavigationStack {
            List {
                if store.state.favoriteFoodValues.isEmpty {
                    Text("No favorites yet. Swipe left on a recent meal to add it.")
                        .font(DOSTypography.bodySmall)
                        .foregroundStyle(AmberTheme.amber)
                } else {
                    ForEach(store.state.favoriteFoodValues) { favorite in
                        Button {
                            editingFavorite = favorite
                        } label: {
                            HStack {
                                if favorite.isHypoTreatment {
                                    Image(systemName: "cross.case")
                                        .font(DOSTypography.caption)
                                        .foregroundStyle(AmberTheme.cgaGreen)
                                        .frame(height: 16)
                                } else {
                                    Image(systemName: "star.fill")
                                        .font(DOSTypography.caption)
                                        .foregroundStyle(AmberTheme.amber)
                                        .frame(height: 16)
                                }

                                Text(favorite.mealDescription)
                                    .font(DOSTypography.bodySmall)
                                    .foregroundStyle(AmberTheme.amber)

                                Spacer()

                                if let carbs = favorite.carbsGrams {
                                    Text("\(Int(carbs.rounded()))g")
                                        .font(DOSTypography.caption)
                                        .foregroundStyle(AmberTheme.amber)
                                }
                            }
                        }
                    }
                    .onDelete { offsets in
                        let favorites = store.state.favoriteFoodValues
                        offsets.forEach { index in
                            store.dispatch(.deleteFavoriteFood(favoriteFood: favorites[index]))
                        }
                    }
                    .onMove { source, destination in
                        moveFavorites(from: source, to: destination)
                    }
                }
            }
            .listStyle(.grouped)
            .scrollContentBackground(.hidden)
            .background(AmberTheme.dosBlack)
            .dosNavigationTitle("Favorites")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Done") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    EditButton()
                }
            }
            .sheet(item: $editingFavorite) { favorite in
                EditFavoriteView(favorite: favorite)
                    .environmentObject(store)
            }
        }
    }

    private func moveFavorites(from source: IndexSet, to destination: Int) {
        var favorites = store.state.favoriteFoodValues
        favorites.move(fromOffsets: source, toOffset: destination)

        let reordered = favorites.enumerated().map { index, favorite in
            FavoriteFood(
                id: favorite.id,
                mealDescription: favorite.mealDescription,
                carbsGrams: favorite.carbsGrams,
                proteinGrams: favorite.proteinGrams,
                fatGrams: favorite.fatGrams,
                calories: favorite.calories,
                fiberGrams: favorite.fiberGrams,
                sortOrder: index,
                isHypoTreatment: favorite.isHypoTreatment,
                lastUsed: favorite.lastUsed,
                shortLabel: favorite.shortLabel
            )
        }
        store.dispatch(.reorderFavoriteFoods(favoriteFoodValues: reordered))
    }
}

// MARK: - EditFavoriteView

struct EditFavoriteView: View {
    @EnvironmentObject var store: DirectStore
    @Environment(\.dismiss) var dismiss

    let favorite: FavoriteFood

    @State private var mealDescription: String = ""
    @State private var shortLabel: String = ""
    @State private var carbsGrams: Double?
    @State private var proteinGrams: Double?
    @State private var fatGrams: Double?
    @State private var calories: Double?
    @State private var fiberGrams: Double?
    @State private var isHypoTreatment: Bool = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("Description")
                        TextField("", text: $mealDescription)
                            .multilineTextAlignment(.trailing)
                    }
                    HStack {
                        Text("Short label")
                        TextField("Optional — e.g. \"milk\"", text: $shortLabel)
                            .multilineTextAlignment(.trailing)
                    }
                    HStack {
                        Text("Carbs (g)")
                        DecimalField(value: $carbsGrams)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    HStack {
                        Text("Protein (g)")
                        DecimalField(value: $proteinGrams)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    HStack {
                        Text("Fat (g)")
                        DecimalField(value: $fatGrams)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    HStack {
                        Text("Calories")
                        DecimalField(value: $calories)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    HStack {
                        Text("Fiber (g)")
                        DecimalField(value: $fiberGrams)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                }

                Section {
                    Toggle("Hypo Treatment", isOn: $isHypoTreatment)
                }
            }
            .dosNavigationTitle("Edit Favorite")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Save") {
                        let trimmed = mealDescription.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        let clampedDescription = String(trimmed.prefix(200))
                        let clampedCarbs = carbsGrams.flatMap { $0 >= 0 && $0 <= 1000 ? $0 : nil }
                        let clampedProtein = proteinGrams.flatMap { $0 >= 0 && $0 <= 1000 ? $0 : nil }
                        let clampedFat = fatGrams.flatMap { $0 >= 0 && $0 <= 1000 ? $0 : nil }
                        let clampedCalories = calories.flatMap { $0 >= 0 && $0 <= 10000 ? $0 : nil }
                        let clampedFiber = fiberGrams.flatMap { $0 >= 0 && $0 <= 1000 ? $0 : nil }

                        let updated = FavoriteFood(
                            id: favorite.id,
                            mealDescription: clampedDescription,
                            carbsGrams: clampedCarbs,
                            proteinGrams: clampedProtein,
                            fatGrams: clampedFat,
                            calories: clampedCalories,
                            fiberGrams: clampedFiber,
                            sortOrder: favorite.sortOrder,
                            isHypoTreatment: isHypoTreatment,
                            lastUsed: favorite.lastUsed,
                            shortLabel: shortLabel
                        )
                        store.dispatch(.updateFavoriteFood(favoriteFood: updated))
                        dismiss()
                    }
                }
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel", role: .cancel) {
                        dismiss()
                    }
                }
            }
            .onAppear {
                mealDescription = favorite.mealDescription
                shortLabel = favorite.shortLabel ?? ""
                carbsGrams = favorite.carbsGrams
                proteinGrams = favorite.proteinGrams
                fatGrams = favorite.fatGrams
                calories = favorite.calories
                fiberGrams = favorite.fiberGrams
                isHypoTreatment = favorite.isHypoTreatment
            }
        }
    }
}


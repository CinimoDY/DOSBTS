//
//  FoodPhotoAnalysisView.swift
//  DOSBTS
//

import PhotosUI
import SwiftUI

// MARK: - FoodPhotoAnalysisView

struct FoodPhotoAnalysisView: View {
    // MARK: Internal

    @EnvironmentObject var store: DirectStore
    @EnvironmentObject var addedHighlighter: AddedEntryHighlighter
    @EnvironmentObject var sheets: SheetCoordinator
    @Environment(\.dismiss) var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Relog mode: hydrates staging plate from this past meal, preserves `analysisSessionId`, skips correction tracking.
    var relogMeal: MealEntry?
    /// The plate as it was before a low prompt replaced the sheet.
    var kept: PlateDraft?
    /// Opened by Siri for a photo.
    var opensCamera = false

    var body: some View {
        // Pushed onto the caller's NavigationStack in every path (PHOTO / ASK AI /
        // relog / scan-success). No inner navigation container — a nested
        // NavigationStack drops the title + Cancel toolbar (see
        // docs/solutions/ui-bugs/navigationbarhidden-drops-toolbar-on-navigationstack-push.md).
        formContent
    }

    private var formContent: some View {
        Form {
            Group {
                if !store.state.aiConsentFoodPhoto, relogMeal == nil {
                    consentSection
                } else if store.state.foodAnalysisLoading {
                    loadingSection
                } else if let result = store.state.foodAnalysisResult {
                    resultsSection(result)
                } else if let error = store.state.foodAnalysisError {
                    errorSection(error)
                } else if relogMeal != nil {
                    loadingSection // brief placeholder until hydrateRelogIfNeeded() runs on onAppear
                } else {
                    photoPickerSection
                }
            }
            .listRowBackground(AmberTheme.dosBlack)
            .listRowSeparatorTint(AmberTheme.borderFaint)
        }
        .scrollContentBackground(.hidden)
        .background(AmberTheme.dosBlack.ignoresSafeArea())
        .onAppear {
            restoreKept()
            hydrateRelogIfNeeded()
        }
        .keepsDraft(\.plate, draft)
        .navigationDestination(isPresented: Binding(
            get: { scanTargetID != nil },
            set: { active in if !active { scanTargetID = nil } }
        )) {
            // Guard by stable UUID so a concurrent deletion can't push a blank screen
            if let itemID = scanTargetID, stagedItems.contains(where: { $0.id == itemID }) {
                ItemBarcodeScannerView { scannedEstimate in
                    if let scannedItem = scannedEstimate.items.first {
                        // Update in-place (preserve ID so ForEach doesn't re-render)
                        applyReplacement(
                            itemID: itemID,
                            name: scannedItem.name,
                            carbsG: scannedItem.carbsG,
                            servingG: parseBaseServingG(scannedItem.servingSize),
                            source: .barcode,
                            nutrients: scannedItem.nutrients
                        )
                    }
                }
            }
        }
        // SCAN ITEM: append a scanned product as a new row (DMNC-1561). Never
        // BarcodeScannerView here — it overwrites foodAnalysisResult (the plate).
        .navigationDestination(isPresented: $scanAddRequested) {
            ItemBarcodeScannerView(overlayTitle: "Scan barcode to add item") { scannedEstimate in
                if let scannedItem = scannedEstimate.items.first {
                    appendScannedItem(scannedItem)
                }
            }
        }
        // Item-scoped ASK AI from the REPLACE panel lands here: merge the first
        // returned item into that ONE row (keep its id), never the whole plate.
        .onChange(of: store.state.foodItemAnalysisResult?.id) { _, _ in
            mergeItemAnalysisResult()
        }
        .dosNavigationTitle("AI Meal Analysis")
        // Pushed onto the caller's NavigationStack: suppress the system back
        // button so the explicit Cancel is the sole leading control.
        .navigationBarBackButtonHidden(true)
        // Protect an analyzed/staged meal (result, edited portions, follow-ups)
        // from a stray swipe-down that would tear down the whole Log Meal sheet —
        // Cancel / Log Meal use programmatic dismiss() and are unaffected. Empty
        // entry states (consent / photo picker) stay swipe-dismissible.
        .interactiveDismissDisabled(store.state.foodAnalysisResult != nil || !stagedItems.isEmpty)
        .toolbar {
            SheetCloseItem {
                store.dispatch(.setFoodAnalysisResult(result: nil))
                store.dispatch(.setFoodAnalysisLoading(isLoading: false))
                dismiss()
            }
        }
        .onChange(of: store.state.foodAnalysisLoading) { _, isLoading in
            if !isLoading, store.state.foodAnalysisResult != nil {
                DirectNotifications.shared.hapticNotification(.success)
            }
        }
        .onDisappear {
            // scanTargetID is set synchronously on tap, before onDisappear fires during a push —
            // unlike isItemScanActive (set in the destination's onAppear, which is too late).
            guard scanTargetID == nil, !scanAddRequested else { return }
            // Clear stale state when view is truly popped (back swipe or cancel)
            stopProgressTimer()
            sheets.keep(\.plate, nil)
            store.dispatch(.setFoodAnalysisResult(result: nil))
            store.dispatch(.setFoodAnalysisLoading(isLoading: false))
            stagedItems = []
            editDescription = ""
            followUpHistory = []
            followUpText = ""
            followUpRoundsUsed = 0
            isFollowingUp = false
            followUpError = nil
            portionMultiplier = 1.0
            customPortionText = ""
            replacingItemID = nil
            store.dispatch(.resetFoodItemAnalysis)
            store.dispatch(.setPlateItemSearchResults(results: nil))
        }
    }

    // MARK: Private

    @State private var selectedItem: Any?
    @State private var showCamera = false
    @State private var didOpenCamera = false
    @State private var showConsentSheet = false
    // Staging plate state
    @State private var stagedItems: [EditableFoodItem] = []
    @State private var editDescription = ""
    @State private var editTimestamp = Date()
    @State private var didHydrateRelog = false
    @State private var didRestoreKept = false
    /// The plate came back after its first fill: an empty one was emptied by the user.
    @State private var isRestoredFilled = false
    @FocusState private var focusedItemID: UUID?

    // Inline item barcode scan — UUID guards onDisappear from clearing during push
    @State private var scanTargetID: UUID?
    // SCAN ITEM (append) — set synchronously on tap, so it guards onDisappear too
    @State private var scanAddRequested = false
    // Row whose inline REPLACE panel is open (at most one)
    @State private var replacingItemID: UUID?
    /// Bumped before any push to a barcode scanner: every mic on the plate must
    /// be down before AVCaptureSession starts (voice design doc R1).
    @State private var dictationStopToken = 0

    // Portion scaling state
    @State private var portionMultiplier: Double = 1.0
    @State private var customPortionText = ""

    // Conversational follow-up state
    @State private var followUpHistory: [ConversationTurn] = []
    @State private var followUpText = ""
    @State private var isFollowingUp = false
    @State private var followUpError: String?
    @State private var followUpRoundsUsed = 0

    // Progress animation
    @State private var analysisPhase = 0
    @State private var progressTimer: Timer?
    /// The small copy kept with the meal.
    @State private var photo: Data?
    /// The photo while it is being looked at, coarse to sharp.
    @State private var photoSteps: [UIImage] = []

    private let analysisPhases = [
        "Identifying foods...",
        "Estimating portions...",
        "Calculating nutrition...",
        "Finalizing results...",
    ]

    // Auto-computed totals from staged items
    // Show scaled carbs in the banner (base × multiplier)
    private var computedCarbs: Double {
        stagedItems.reduce(0) { $0 + $1.carbsG } * portionMultiplier
    }

    /// Recognition bias for the CLARIFY mic: the foods already on the plate are
    /// exactly the nouns a clarification is most likely to name ("the OAT MILK
    /// was a big glass"). Cheap, and it needs no store access.
    private var followUpContextualStrings: [String] {
        stagedItems.map(\.name)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// Recognition bias for the REPLACE panel's mic: the foods on the plate,
    /// then favourites, then recents (`SpeechContextPhrases`, shared with the
    /// Log Meal sheet's mic).
    private var replaceContextualStrings: [String] {
        SpeechContextPhrases.make(
            stagedItems.map(\.name)
                + store.state.favoriteFoodValues.map(\.mealDescription)
                + store.state.recentMealEntries.map(\.mealDescription)
        )
    }

    // Whether the portion picker should show (single-item barcode result with known serving)
    private var showPortionPicker: Bool {
        guard stagedItems.count == 1, let base = stagedItems.first?.baseServingG else { return false }
        return base > 0
    }

    private var consentSection: some View {
        Section {
            VStack(spacing: 12) {
                Image(systemName: "camera.viewfinder")
                    .font(DOSTypography.mono(size: 48))
                    .foregroundStyle(AmberTheme.amber)

                Text("AI-powered food analysis requires sending your photo and food preferences to Anthropic (Claude AI).")
                    .font(DOSTypography.body)
                    .multilineTextAlignment(.center)

                Button("Set Up AI Analysis") {
                    showConsentSheet = true
                }
                .buttonStyle(.dosPrimary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
        }
        .sheet(isPresented: $showConsentSheet) {
            AIConsentView {
                store.dispatch(.setAIConsentFoodPhoto(enabled: true))
            }
        }
    }

    // MARK: - Loading with progress phases

    private var loadingSection: some View {
        Section {
            VStack(spacing: DOSSpacing.md) {
                if photoSteps.isEmpty {
                    FiguresLoadingView(dotSize: DOSSpacing.xs, spacing: DOSSpacing.xxs)
                } else {
                    MealPhotoView(image: photoSteps[min(analysisPhase, photoSteps.count - 1)], isCoarse: analysisPhase < photoSteps.count - 1)
                }

                Text(analysisPhases[analysisPhase])
                    .font(DOSTypography.body)
                    .foregroundStyle(AmberTheme.amber)
                    .animation(AnimationTokens.adapted(animation: AnimationTokens.easeStandard, reduceMotion: reduceMotion), value: analysisPhase)

                dosProgressBar
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
            .onAppear { startProgressTimer() }
            .onDisappear { stopProgressTimer() }
        }
    }

    private var dosProgressBar: some View {
        let filled = analysisPhase + 1
        let total = analysisPhases.count
        let bar = String(repeating: "=", count: filled * 3) + String(repeating: " ", count: (total - filled) * 3)
        return Text("[\(bar)]")
            .font(DOSTypography.caption)
            .foregroundStyle(AmberTheme.amberSoft)
    }

    private func startProgressTimer() {
        analysisPhase = 0
        progressTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { _ in
            if analysisPhase < analysisPhases.count - 1 {
                analysisPhase += 1
            }
        }
    }

    private func stopProgressTimer() {
        progressTimer?.invalidate()
        progressTimer = nil
    }

    // MARK: - Photo picker

    private var photoPickerSection: some View {
        Section(
            content: {
                photosPickerButton

                Button(action: { showCamera = true }) {
                    Label("Take Photo", systemImage: "camera")
                }
                .sheet(isPresented: $showCamera) {
                    CameraView { image in
                        analyzeImage(image)
                    }
                }
                .onAppear {
                    guard opensCamera, !didOpenCamera else { return }
                    didOpenCamera = true
                    showCamera = true
                }
            },
            header: {
                Label {
                    Text("Food photo")
                } icon: {
                    AppleIcon().frame(width: 16, height: 16)
                }
                .dosHeader()
            },
            footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Take a photo of your meal to estimate nutritional content using Claude AI.")
                    if store.state.thumbCalibrationMM != nil {
                        Text("Hold your thumb next to the food for better portion accuracy.")
                            .foregroundStyle(AmberTheme.cgaGreen)
                    }
                    if store.state.claudeAPIKeyValid {
                        Text("Estimated cost: typically less than $0.01 per analysis")
                            .foregroundStyle(AmberTheme.amber)
                    } else {
                        Text("Set up your API key in Settings first.")
                            .foregroundStyle(AmberTheme.cgaRed)
                    }
                }
            }
        )
    }

    private var photosPickerButton: some View {
        PhotosPicker(selection: Binding(
            get: { selectedItem as? PhotosPickerItem },
            set: { selectedItem = $0 }
        ), matching: .images) {
            Label("Choose from Library", systemImage: "photo")
        }
        .onChange(of: selectedItem as? PhotosPickerItem) { _, item in
            guard let item = item else { return }
            handlePhotoSelection(item)
        }
    }

    // MARK: - Error

    private func errorSection(_ error: String) -> some View {
        Section {
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle")
                    .font(DOSTypography.mono(size: 36))
                    .foregroundStyle(AmberTheme.cgaRed)

                Text(error)
                    .font(DOSTypography.body)
                    .foregroundStyle(AmberTheme.cgaRed)
                    .multilineTextAlignment(.center)

                Button("Try Again") {
                    // setFoodAnalysisLoading(false) reducer nils out both error and result
                    store.dispatch(.setFoodAnalysisLoading(isLoading: false))
                }
                .foregroundStyle(AmberTheme.amber)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
        }
    }

    // MARK: - Staging Plate Results

    private func resultsSection(_ result: NutritionEstimate) -> some View {
        Group {
            // Empty results guard
            if result.items.isEmpty {
                Section {
                    VStack(spacing: 12) {
                        Image(systemName: "questionmark.circle")
                            .font(DOSTypography.mono(size: 36))
                            .foregroundStyle(AmberTheme.amber)

                        Text("Couldn't identify any foods. Try being more specific or use manual entry.")
                            .font(DOSTypography.body)
                            .foregroundStyle(AmberTheme.amber)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                }
            }

            // Nutrition banner — auto-computed from plate items
            Section(
                content: {
                    HStack {
                        Text("\(Int(computedCarbs.rounded()))g C")
                            .font(DOSTypography.body)
                            .foregroundStyle(AmberTheme.amber)
                        Spacer()
                        Text("from \(stagedItems.count) items")
                            .font(DOSTypography.caption)
                            .foregroundStyle(AmberTheme.amber)
                    }
                },
                header: {
                    Label("Nutrition", systemImage: "chart.bar").dosHeader()
                }
            )
            .onAppear {
                populateStagedItems(from: result)
            }
            .onChange(of: isFollowingUp && store.state.foodAnalysisRequestID == nil) { _, isAnswered in
                // Its text can equal the previous one, so watch the request. Together with
                // `isFollowingUp`, because a request can fail before its ID is ever rendered.
                guard isAnswered else { return }
                if let error = store.state.foodAnalysisError {
                    isFollowingUp = false
                    followUpError = error
                } else if let newResult = store.state.foodAnalysisResult {
                    replaceWithFollowUpResult(newResult)
                }
            }

            // Portion picker — single-item barcode results with known serving
            if showPortionPicker {
                Section(
                    content: {
                        // Preset chips
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: DOSSpacing.sm) {
                                ForEach(store.state.servingPresets) { preset in
                                    Button {
                                        if let base = stagedItems.first?.baseServingG, base > 0 {
                                            portionMultiplier = min(preset.amountML / base, 20)
                                        }
                                    } label: {
                                        Text(preset.label)
                                            .font(DOSTypography.caption)
                                            .padding(.horizontal, DOSSpacing.sm)
                                            .padding(.vertical, 4)
                                            .background(
                                                Rectangle()
                                                    .stroke(AmberTheme.amberDark, lineWidth: 1)
                                            )
                                    }
                                    .foregroundStyle(AmberTheme.amber)
                                }
                            }
                        }

                        // Custom amount entry
                        HStack {
                            TextField("Custom (g/ml)", text: $customPortionText)
                                .font(DOSTypography.caption)
                                .keyboardType(.decimalPad)
                                .frame(width: 120)

                            Button("Apply") {
                                if let custom = StepperField.parseEditorValue(customPortionText),
                                   let base = stagedItems.first?.baseServingG,
                                   base > 0, custom > 0 {
                                    portionMultiplier = min(max(custom / base, 0.1), 20)
                                }
                            }
                            .font(DOSTypography.caption)
                            .foregroundStyle(AmberTheme.amber)

                            Spacer()

                            Text("×\(String(format: "%.1f", portionMultiplier))")
                                .font(DOSTypography.body)
                                .foregroundStyle(AmberTheme.amber)
                        }
                    },
                    header: {
                        Label("Portion", systemImage: "scalemass").dosHeader()
                    }
                )
            }

            // Meal details
            Section(
                content: {
                    HStack {
                        Text("Description")
                        TextField("", text: $editDescription)
                            .multilineTextAlignment(.trailing)
                    }

                    HStack {
                        DOSDateField(title: "Time", selection: $editTimestamp)
                    }
                },
                header: {
                    Label {
                        Text("Meal")
                    } icon: {
                        AppleIcon().frame(width: 16, height: 16)
                    }
                    .dosHeader()
                }
            )

            // Staging plate — editable food items
            Section(
                content: {
                    ForEach($stagedItems) { $item in
                        let itemID = item.id
                        VStack(alignment: .leading, spacing: DOSSpacing.xs) {
                            StagingPlateRowView(
                                item: $item,
                                onBarcodeRescan: { _ in
                                    dictationStopToken += 1
                                    scanTargetID = itemID
                                },
                                onReplace: { _ in
                                    replacingItemID = replacingItemID == itemID ? nil : itemID
                                },
                                isReplacing: replacingItemID == itemID,
                                isExpanded: item.isExpanded,
                                onToggleExpand: {
                                    withAnimation(AnimationTokens.easeStandard) { item.isExpanded.toggle() }
                                }
                            )
                            if item.isExpanded, replacingItemID == itemID {
                                ItemReplacePanel(
                                    itemID: itemID,
                                    contextualStrings: replaceContextualStrings,
                                    dictationStopToken: dictationStopToken,
                                    onPick: { candidate in
                                        applyReplacement(
                                            itemID: itemID,
                                            name: candidate.name,
                                            carbsG: candidate.carbsG,
                                            servingG: candidate.servingG,
                                            source: candidate.source == .typed ? .manual : .history,
                                            nutrients: candidate.nutrients
                                        )
                                        replacingItemID = nil
                                    },
                                    onClose: { replacingItemID = nil }
                                )
                            }
                        }
                    }
                    .onDelete { offsets in
                        focusedItemID = nil
                        if let replacing = replacingItemID,
                           offsets.contains(where: { stagedItems[$0].id == replacing }) {
                            replacingItemID = nil
                        }
                        stagedItems.remove(atOffsets: offsets)
                    }

                    // Two triggers in one Form row: .plain keeps each tap to
                    // its own button (a default-style Form row fires them all).
                    HStack(spacing: DOSSpacing.lg) {
                        Button(action: addItem) {
                            Label("Add Item", systemImage: "plus")
                                .font(DOSTypography.body)
                                .foregroundStyle(AmberTheme.amber)
                        }
                        .buttonStyle(.plain)

                        Button {
                            dictationStopToken += 1
                            scanAddRequested = true
                        } label: {
                            Label("Scan Item", systemImage: "barcode.viewfinder")
                                .font(DOSTypography.body)
                                .foregroundStyle(AmberTheme.amber)
                        }
                        .buttonStyle(.plain)

                        Spacer()
                    }
                },
                header: {
                    Label("Food items — tap to edit", systemImage: "list.bullet").dosHeader()
                }
            )

            // Inline clarification — text-path only (rawAssistantJSON != nil), confidence not high, rounds < 3
            if result.confidence != .high && followUpRoundsUsed < 3 && result.rawAssistantJSON != nil {
                Section(
                    content: {
                        if isFollowingUp {
                            HStack {
                                FiguresLoadingView.inline
                                Text("Updating estimate...")
                                    .font(DOSTypography.caption)
                                    .foregroundStyle(AmberTheme.amber)
                            }
                        } else {
                            Text("Can you be more specific? (e.g. portion size, brand, cooking method)")
                                .font(DOSTypography.caption)
                                .foregroundStyle(AmberTheme.amber)

                            if let error = followUpError {
                                Text(error)
                                    .font(DOSTypography.caption)
                                    .foregroundStyle(AmberTheme.cgaRed)
                            }

                            HStack {
                                TextField("e.g. about 10 almonds", text: $followUpText)
                                    .font(DOSTypography.body)
                                    .textFieldStyle(.roundedBorder)

                                Button("Send") {
                                    sendFollowUp(result: result)
                                }
                                .foregroundStyle(AmberTheme.amber)
                                .disabled(followUpText.trimmingCharacters(in: .whitespacesAndNewlines).count < 2)
                            }

                            // Voice clarification (DMNC-1486, option C). Fills the
                            // field only — SEND stays the single dispatch, with the
                            // 3-round / 6000-char caps untouched.
                            DictationControl(
                                contextualStrings: followUpContextualStrings,
                                stopToken: dictationStopToken
                            ) { transcript in
                                followUpText = transcript
                            }
                        }
                    },
                    header: {
                        Label("Clarify", systemImage: "questionmark.bubble").dosHeader()
                    }
                )
            } else if followUpRoundsUsed >= 3 {
                Section {
                    Text("Best estimate after clarification.")
                        .font(DOSTypography.caption)
                        .foregroundStyle(AmberTheme.amber)
                }
            }

            // Confidence
            Section(
                content: {
                    confidenceRow(result.confidence)

                    if let notes = result.confidenceNotes {
                        Text(notes)
                            .font(DOSTypography.caption)
                            .foregroundStyle(AmberTheme.amber)
                    }
                },
                header: {
                    Label("Confidence", systemImage: "gauge").dosHeader()
                },
                footer: {
                    // One quiet line beside the estimate, not a section of its own.
                    Text("AI estimates can be wrong. Check them before you dose.")
                        .font(DOSTypography.caption)
                        .foregroundStyle(AmberTheme.amberSoft)
                }
            )

            Section {
                Button(action: saveAnalysis) {
                    HStack {
                        Spacer()
                        Text("Log Meal")
                            .font(DOSTypography.body)
                        Spacer()
                    }
                }
                .foregroundStyle(AmberTheme.amber)
            }
        }
    }

    private func populateStagedItems(from result: NutritionEstimate) {
        guard stagedItems.isEmpty, !isRestoredFilled else { return }
        editDescription = result.description
        // Relog rows come from the user's own past meal; everything else here
        // is an estimate (AI, or a whole-plate barcode scan — the plate can't
        // tell those apart, and provenance never changes the carb math).
        let source: ItemSource = relogMeal != nil ? .history : .ai
        stagedItems = result.items.enumerated().map { index, item in
            EditableFoodItem.make(
                name: item.name,
                carbsG: item.carbsG,
                servingG: parseBaseServingG(item.servingSize),
                originalIndex: index,
                source: source,
                nutrients: item.nutrients
            )
        }
        portionMultiplier = 1.0
    }

    private func parseBaseServingG(_ servingSize: String?) -> Double? {
        EditableFoodItem.servingGrams(from: servingSize)
    }

    private func sendFollowUp(result: NutritionEstimate) {
        guard !isFollowingUp else { return } // double-tap guard
        let answer = String(followUpText.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        guard answer.count >= 2 else { return }

        // Build conversation history if this is the first follow-up
        if followUpHistory.isEmpty, let rawJSON = result.rawAssistantJSON {
            // Sanitize editDescription (user may have edited it)
            let sanitizedDesc = editDescription
                .replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
            followUpHistory.append(ConversationTurn(role: "user", content: String(sanitizedDesc.prefix(500))))
            followUpHistory.append(ConversationTurn(role: "assistant", content: rawJSON))
        } else if let rawJSON = result.rawAssistantJSON {
            // Subsequent rounds: append the latest assistant response
            followUpHistory.append(ConversationTurn(role: "assistant", content: rawJSON))
        }

        // Check history cap before dispatching (not in service — avoids unrecoverable error)
        let totalChars = followUpHistory.reduce(0) { $0 + $1.content.count } + answer.count
        if totalChars > 6000 {
            followUpError = "Conversation too long. Log the current estimate or start over."
            return
        }

        // View owns history — append user answer here, service replays verbatim
        followUpHistory.append(ConversationTurn(role: "user", content: answer))

        isFollowingUp = true
        followUpError = nil
        followUpText = ""

        // Dispatch follow-up — do NOT dispatch setFoodAnalysisLoading (keeps staging plate visible)
        store.dispatch(.analyzeFoodText(query: answer, history: followUpHistory))
    }

    private func replaceWithFollowUpResult(_ result: NutritionEstimate) {
        editDescription = result.description
        // The follow-up result becomes foodAnalysisResult, so it is the new
        // baseline that corrections are attributed against.
        let newItems = result.items.enumerated().map { index, item in
            EditableFoodItem.make(name: item.name, carbsG: item.carbsG, servingG: nil, originalIndex: index, source: .ai, nutrients: item.nutrients)
        }
        stagedItems = newItems
        portionMultiplier = 1.0 // follow-up result is already the correct portion
        customPortionText = ""
        isFollowingUp = false
        followUpRoundsUsed += 1
    }

    private func addItem() {
        let newItem = EditableFoodItem(name: "", carbsG: 0, isExpanded: true)
        stagedItems.append(newItem)
        // A ×N chosen for the previous single-barcode item must not keep
        // scaling the whole plate once a second item exists (same rule as
        // replace / scan-add).
        resetPortionScaling()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            focusedItemID = newItem.id
        }
    }

    /// Rewrites one row in place — the id (so ForEach keeps the row), expansion
    /// and `originalIndex` (so corrections stay attributed) survive; everything
    /// else comes from `EditableFoodItem.make` (DMNC-1561). The old portion
    /// fields described the OLD food, so they are replaced, or cleared when the
    /// new source knows no serving (a stale `carbsPerG` would rescale the new
    /// carbs on the next amount edit).
    private func applyReplacement(itemID: UUID, name: String, carbsG: Double, servingG: Double?, source: ItemSource, nutrients: FoodNutrients?) {
        guard let index = stagedItems.firstIndex(where: { $0.id == itemID }) else { return }
        let old = stagedItems[index]
        var replacement = EditableFoodItem.make(
            name: name, carbsG: carbsG, servingG: servingG, originalIndex: old.originalIndex, source: source,
            nutrients: nutrients
        )
        replacement.id = old.id
        replacement.isExpanded = old.isExpanded
        stagedItems[index] = replacement
        resetPortionScaling()
    }

    /// SCAN ITEM result: a new row built like the replace path, with no
    /// original to attribute against.
    private func appendScannedItem(_ scannedItem: NutritionItem) {
        stagedItems.append(EditableFoodItem.make(
            name: scannedItem.name,
            carbsG: scannedItem.carbsG,
            servingG: parseBaseServingG(scannedItem.servingSize),
            originalIndex: nil,
            source: .barcode,
            nutrients: scannedItem.nutrients
        ))
        resetPortionScaling()
    }

    /// The ×N portion picker scales the WHOLE plate and is only shown for a
    /// single item with a known serving. After the plate's food changes, an
    /// ×N chosen for the old food must not silently keep scaling the new one
    /// (the picker may vanish while the multiplier lingers in the total).
    private func resetPortionScaling() {
        portionMultiplier = 1.0
        customPortionText = ""
    }

    private func mergeItemAnalysisResult() {
        guard let result = store.state.foodItemAnalysisResult else { return }
        // The middleware turns an empty answer into a row error, so nil here
        // only means "nothing to merge".
        if let replacement = result.estimate.singleRowReplacement {
            applyReplacement(
                itemID: result.itemID,
                name: replacement.name,
                carbsG: replacement.carbsG,
                servingG: replacement.servingG,
                source: .ai,
                nutrients: replacement.nutrients
            )
        }
        if replacingItemID == result.itemID {
            replacingItemID = nil
        }
        store.dispatch(.resetFoodItemAnalysis)
    }

    private func confidenceRow(_ confidence: NutritionEstimate.Confidence) -> some View {
        HStack {
            Text("Level")
            Spacer()
            switch confidence {
            case .high:
                Text("High")
                    .foregroundStyle(AmberTheme.cgaGreen)
            case .medium:
                Text("Medium")
                    .foregroundStyle(AmberTheme.amber)
            case .low:
                Text("Low")
                    .foregroundStyle(AmberTheme.cgaRed)
            }
        }
    }

    // MARK: - Actions

    private func handlePhotoSelection(_ item: PhotosPickerItem) {
        Task {
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data)
            else { return }
            analyzeImage(image)
        }
    }

    private func analyzeImage(_ image: UIImage) {
        store.dispatch(.setFoodAnalysisLoading(isLoading: true))

        Task.detached {
            guard let imageData = image.preparedForVisionAPI() else {
                await MainActor.run {
                    store.dispatch(.setFoodAnalysisError(error: LocalizedString("Failed to prepare image.")))
                }
                return
            }
            // Drawn anew, so the place it was taken is not in it.
            let copy = image.preparedForVisionAPI(maxDimension: MealPhotos.maxDimension)
            let steps = copy.flatMap(UIImage.init(data:)).map(MealPhotoView.steps) ?? []

            await MainActor.run {
                // Cancelled while the photo was being prepared.
                guard store.state.foodAnalysisLoading else { return }
                photo = copy
                photoSteps = steps
                store.dispatch(.analyzeFood(imageData: imageData))
            }
        }
    }

    private func saveAnalysis() {
        let trimmed = editDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let clampedDescription = String(trimmed.prefix(200))

        func clamp(_ value: Double?) -> Double? {
            value.flatMap { $0 >= 0 && $0 <= 10000 ? $0 : nil }
        }

        // For relog mode: preserve the original analysisSessionId (so the new
        // entry stays linked to the same PersonalFood cluster) and skip
        // correction tracking — the user is repeating a known meal with a
        // tweaked portion, not correcting an AI estimate.
        let sessionId: UUID?
        let corrections: [FoodCorrection]
        if let original = relogMeal {
            sessionId = original.analysisSessionId
            corrections = []
        } else {
            // View creates the MealEntry (UUID ownership per learning)
            sessionId = UUID()
            corrections = computeCorrections()
        }

        let nutrients = EditableFoodItem.plateNutrients(
            of: stagedItems, multiplier: portionMultiplier, repeating: relogMeal,
            stagedFrom: store.state.foodAnalysisResult?.items ?? []
        )
        let meal = MealEntry(
            id: UUID(),
            timestamp: editTimestamp,
            mealDescription: clampedDescription,
            carbsGrams: clamp(relogMeal == nil ? computedCarbs : CombinedEntryEditView.savedCarbs(original: relogMeal?.carbsGrams, total: computedCarbs, edited: false)),
            proteinGrams: clamp(nutrients.proteinG),
            fatGrams: clamp(nutrients.fatG),
            calories: clamp(nutrients.calories),
            fiberGrams: clamp(nutrients.fiberG),
            sugarGrams: clamp(nutrients.sugarG),
            analysisSessionId: sessionId,
            foods: stagedItems.count > 1 ? stagedItems.map { MealFood(name: $0.name, carbsG: $0.carbsG * portionMultiplier) } : nil
        )

        // Single dispatch — middleware chains to .addMealEntry
        store.dispatch(.saveMealWithCorrections(meal: meal, corrections: corrections, photo: photo))
        sheets.entryLogged(in: ActiveSheet.meal.id, sheetStaysOpen: true)
        store.dispatch(.setFoodAnalysisResult(result: nil))
        addedHighlighter.flash(meal.id)
        dismiss()
    }

    private var draft: PlateDraft? {
        store.state.foodAnalysisResult.map { result in
            // A clarification still waiting for its answer goes back into the field. Its
            // send added 3 turns the first time, 2 after that (`sendFollowUp`).
            let unanswered = isFollowingUp ? followUpHistory.last?.content : nil
            let history = unanswered == nil ? followUpHistory : Array(followUpHistory.dropLast(followUpHistory.count == 3 ? 3 : 2))
            return PlateDraft(
                result: result, relogMeal: relogMeal, items: stagedItems,
                description: editDescription, timestamp: editTimestamp,
                portionMultiplier: portionMultiplier, customPortionText: customPortionText,
                followUpHistory: history, followUpText: unanswered ?? followUpText, followUpRoundsUsed: followUpRoundsUsed,
                photo: photo
            )
        }
    }

    private func restoreKept() {
        guard let kept, !didRestoreKept else { return }
        didRestoreKept = true
        didHydrateRelog = true
        isRestoredFilled = !kept.items.isEmpty || !kept.description.isEmpty
        stagedItems = kept.items
        editDescription = kept.description
        editTimestamp = kept.timestamp
        portionMultiplier = kept.portionMultiplier
        customPortionText = kept.customPortionText
        followUpHistory = kept.followUpHistory
        followUpText = kept.followUpText
        followUpRoundsUsed = kept.followUpRoundsUsed
        photo = kept.photo
        store.dispatch(.setFoodAnalysisResult(result: kept.result))
    }

    private func hydrateRelogIfNeeded() {
        guard let meal = relogMeal, !didHydrateRelog else { return }
        didHydrateRelog = true
        editTimestamp = Date() // log "now", not the original meal time
        let estimate = meal.toNutritionEstimate(personalFoods: store.state.personalFoodValues)
        store.dispatch(.setFoodAnalysisResult(result: estimate))
    }

    // MARK: - Correction Computation

    private func computeCorrections() -> [FoodCorrection] {
        guard let original = store.state.foodAnalysisResult else { return [] }
        // Matched by originalIndex, not position (DMNC-1561) — pinned in
        // StagingPlateRowTests.
        return StagingPlateCorrections.compute(original: original.items, staged: stagedItems)
    }
}

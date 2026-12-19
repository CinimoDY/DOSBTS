# DOSBTS (formerly GlucoseDirect)

Continuous glucose monitoring (CGM) app for iOS with a DOS amber CGA aesthetic. Connects to Libre sensors via Bluetooth/NFC and displays real-time glucose data.

## Build Commands

```bash
# Build the app
xcodebuild -project DOSBTS.xcodeproj -scheme DOSBTSApp -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' -configuration Debug build

# Build the widget
xcodebuild -project DOSBTS.xcodeproj -scheme DOSBTSWidget -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' -configuration Debug build
```

After an Xcode update: simulator builds fail until `xcodebuild -downloadPlatform iOS` runs (and a wedged CoreSimulator may need `killall -9 com.apple.CoreSimulator.CoreSimulatorService`). A "CoreSimulator is out of date" error is a different case (system framework older than Xcode's): it disables simulator builds only — `./deploy.sh` (device archive) still works, and asset/icon changes can be validated with `xcrun actool` directly. See `docs/solutions/build-errors/xcode-update-simulator-destinations-missing.md`.

No package manager (SPM/CocoaPods) - all dependencies are vendored or first-party.

## Architecture: Redux-like (Store/Action/Reducer/Middleware)

Based on [Daniel Bernal's Redux-like SwiftUI architecture](https://danielbernal.co/redux-like-architecture-with-swiftui-basics/).

**Core types** (all in `Library/`):
- `Store<State, Action>` — `Library/Extensions/State.swift` — Observable store, dispatches actions through reducer then middlewares
- `DirectState` protocol — `Library/DirectState.swift` — All app state properties
- `DirectAction` enum — `Library/DirectAction.swift` — All possible actions
- `DirectReducer` — `Library/DirectReducer.swift` — Pure state mutations
- `DirectStore` typealias — `Library/DirectStore.swift` — `Store<DirectState, DirectAction>`

**Data flow:**
```
View dispatches Action -> Store.dispatch() -> Reducer mutates State
                                           -> Middlewares receive (State, Action)
                                           -> Middlewares emit new Actions via Combine publishers
```

**Middlewares** are defined in `App/Modules/` — each module file contains middleware functions (not classes). They return `AnyPublisher<DirectAction, DirectError>?`. There is no `Middleware` folder; look for `func ...Middleware` patterns.

**State persistence:** `AppState` (`App/AppState.swift`) implements `DirectState` and persists most properties to `UserDefaults`.

**Architecture gotchas:**
- **Reducer runs BEFORE middlewares** — `Store.dispatch()` calls `reducer(&state, action)` first, then passes the *new* state to middlewares. Don't guard on state that the reducer just changed for the same action flow.
- **`fileSystemSynchronized` Xcode project** — new Swift files under `App/`, `Library/`, or `Widgets/` are auto-picked up; no manual pbxproj edits needed. Per-target exclusions live in `PBXFileSystemSynchronizedBuildFileExceptionSet` (currently excludes widget resources + `Extensions/Float.swift` from the widget target, and `Info.plist` from both app/widget auto-inclusion). Adding a new test file requires an explicit entry in `DOSBTSTests` group + `PBXSourcesBuildPhase` — the tests are NOT auto-synced.
- **Two middleware arrays** in `App.swift` (device + simulator) — both must be updated when adding middleware
- **Deployment target is iOS 26.0** — bumped from 15.0 in DMNC-769 to match DOOMBTS and adopt iOS 17+ APIs (new `onChange(of:_:)` two-arg form, etc.). Legacy `if #available(iOS 15.x/16.x/17.x, *)` guards were swept in DMNC-776/777/778 (PR #23) — none remain.
- **`UIApplication.shared` is `NS_EXTENSION_UNAVAILABLE`** — code using it must live under `App/`, never shared `Library/`. See `App/Extensions/UIScreen.swift` for the iOS 26 scene-lookup pattern + `docs/solutions/best-practices/ios-26-uiscreen-main-migration-20260422.md` for the full migration subtleties.
- **Deploy to TestFlight:** `./deploy.sh` (uses ASC API key). `ExportOptions.plist` uses automatic signing. **Before anything else, verify there's something to ship:** if nothing user-visible has landed since the last `chore: bump build` commit and `[Unreleased]` is empty, stop and report — don't bump (deploy runs at Builds 109 and 125 were aborted after discovering exactly this). **`deploy.sh` does NOT auto-bump** — manually change `CURRENT_PROJECT_VERSION` in pbxproj (4 occurrences) and promote `[Unreleased]` → `[Build N]` in `CHANGELOG.md` (see CHANGELOG section below) **before** running the script. If a connected iPhone is passcode-locked, archive will fail — unlock or disconnect it. Provisioning profiles are per-macOS-account; if deploying from a new account, archive once from Xcode first to generate them. **Build numbers:** ASC auto-manages them, so re-uploading an already-shipped `CURRENT_PROJECT_VERSION` is silently renumbered (drifting git from TestFlight). `deploy.sh` now runs an ASC pre-flight that aborts before archiving if the local build is already on TestFlight; the next build should be `max(local, TestFlight latest) + 1`. `scripts/asc-release-notes.sh` matches the just-uploaded build by recency (not by number) since the ASC number can differ. See `docs/solutions/best-practices/asc-auto-managed-build-numbers-drift-20260621.md`. **ASC API 403 `REQUIRED_AGREEMENTS_MISSING_OR_EXPIRED`** aborts the pre-flight before archiving (other query failures still only WARN) — accept the pending agreement/declaration in App Store Connect (not only developer.apple.com) and recheck `/v1/builds` before deploying; see `docs/solutions/workflow-issues/asc-api-403-required-agreements-missing.md`.
  - **Always-on changelog (DMNC-1147):** `deploy.sh` auto-runs `cp CHANGELOG.md Library/Resources/CHANGELOG.md` **before archiving** (so the in-app "What's New" reflects the shipped build) — this is why the `[Unreleased] → [Build N]` promotion must happen first. After upload it runs `scripts/asc-release-notes.sh` (fail-soft) to derive the build's TestFlight "What to Test" from the latest `[Build N]` block and push it via the ASC API. Set `ASC_APP_ID` (numeric app id) in your env to enable the notes push; `ASC_KEY_PATH`/`ASC_KEY_ID`/`ASC_ISSUER_ID` default to the upload credentials. The notes step opens `$EDITOR` for review (with a `FOCUS THIS BUILD` / `KNOWN ISSUES` scaffold) before pushing, and never writes back to `CHANGELOG.md`; **headless runs (no TTY, no `EDITOR`) skip the review and push the changelog-derived body without the scaffold** — set `EDITOR` to a scripted rewrite to curate notes non-interactively (see `docs/solutions/logic-errors/asc-release-notes-headless-editor-hang.md`). Re-runnable standalone: `./scripts/asc-release-notes.sh`. **Back-to-back deploys <30 min apart race the notes matcher** (recency window 1800s): the new build's notes can land on the previous build — telltale output line "ASC build number (N-1) differs from CHANGELOG (N)". Before re-deploying, check the latest TestFlight build's `uploadedDate` is >30 min old. `deploy.sh` leaves the refreshed `Library/Resources/CHANGELOG.md` uncommitted — commit it after a successful upload (`chore: sync bundled changelog for Build N`).
- **SwiftUI nested sheets are unreliable** — never present a `.sheet` from within a view that is itself presented as a `.sheet`. Use `NavigationLink` (push) instead. This applies to all iOS versions, not just iOS 15. See `docs/solutions/ui-bugs/swiftui-nested-sheets-present-wrong-view-20260316.md`.
- **Cross-middleware listening** — multiple middlewares can handle the same action (e.g., `.addMealEntry` triggers both `mealEntryStoreMiddleware` and `favoriteFoodStoreMiddleware`). Comment these cross-dependencies for maintainability.
- **Data load guards** — all DataStore middlewares guard `state.appState == .active` before loading. The `.active` state is set in `ContentView.onAppear`. If adding new data store middlewares, follow this pattern: handle `.setAppState(.active)` to trigger initial load, and guard `.active` in the load action handler. See `docs/solutions/logic-errors/appstate-inactive-blocks-data-loading-20260317.md`.
- **`sensorGlucoseValues` is screen data** — loaded only while `.active`, and it holds the selected past day. Alarms, widgets and anything else that must be right in the background read `recentSensorGlucose` (transient, last 6 h, filled by the reducer; `Library/Content/RecentGlucose.swift`) or `latestSensorGlucose`. `smoothedMinuteChange(of:)` counts only the last 20 min.
- **Number entry uses `DecimalField` or `StepperField`**, never `TextField(value:format:)`: that one commits only on submit or focus loss, so a button tapped straight after typing reads the old number.
- **Single presentation root: `SheetCoordinator`** — ALL sheets (insulin, meal, blood glucose, treatment modal/recheck, filtered entry, chart-marker overlay/edit) present through `App/Views/SheetCoordinator.swift`, hosted by ContentView's one `.sheet(item:)` (content in `RootSheetContent.swift`). Safety presents (treatment modal/recheck) PREEMPT the active sheet and dispatch `.selectView(overview)`; ordinary presents pend; duplicates (same case id) no-op; `SheetCoordinator.treatmentPresent(...)` is the one treatment decision (recheck wins; the recheck branch is not staleness-gated) and presents the prompt only while `isTreatmentPromptCurrent(...)` (`Library/Content/AlarmProfile.swift`) holds — a reading below `alarmLow` younger than 15 min, or a still-falling predictive prompt; a non-current prompt is dropped via `.clearStaleTreatmentPrompt` (DMNC-1560). `.treatmentCycleStillLow` sets only `recheckDispatched`. Never add a local `.sheet` for these flows — that recreates the sibling-sheet bug class. Use `dismissThenPresent` for dismiss-then-present sequencing (not `asyncAfter`).
- **Unsaved input survives a low prompt** — entry views report their input with `.keepsDraft(\.field, value)` (`App/Views/EntryDraft.swift`); `presentSafety` keeps it and `sheetDidDismiss` reopens that sheet with `restoredDraft`. In memory only. A view that logs its entry must call `sheets.entryLogged(in:)` with its sheet's id, or the logged dose could come back. A new entry field belongs in its draft struct.
- **Settings is a drill-down hub** — `SettingsView` is 6 NavigationLink category rows; section views (e.g. `AlarmSettingsView`) are bare-`Section` providers composed into category `List`s under `App/Views/Settings/`. `SettingsConnectionsView` doubles as the Integrations index. Dependent controls dim (`.disabled` + `.opacity`) instead of hiding; capability/consent-gated sections (AI, Bellman, Calibration) stay conditional — DMNC-794.
- **Overview header alignment** — `GlucoseView` and `SensorLineView` hang off two edges at `DOSSpacing.md`: readings and status leading, IOB and buttons trailing. Nothing is centred. The glucose unit is shown once, beside the reading; the label above the chart shows the zoom.
- **Overview layout order** — hero glucose → sensor line → treatment banner (if active) → chart (with report type selector). The INSULIN/MEAL buttons are NOT on Overview anymore — they live in the persistent bottom bar (below). ChartView has a `@State selectedReportType` enum switching between GLUCOSE (chart), TIME IN RANGE (TAR/TIR/TBR bars), and STATISTICS (AVG/SD/CV/GMI). The chart content is extracted into a `GlucoseChartContent` computed property; chart height derives from available space via `ChartLaneBudget` — never size it from `UIScreen` (see docs/solutions/ui-bugs/swiftui-vstack-overflow-sinks-safeareainset.md).
- **Persistent bar + strip (all tabs)** — `GlucoseStatusBar` (INSULIN/MEAL ghost buttons) mounts per tab via `safeAreaInset(edge: .bottom)`, NOT `tabViewBottomAccessory` (its glass capsule fights DOS theming — docs/solutions/best-practices/ios-26-liquid-glass-theming-gotchas.md). MEAL routes `treatmentCycleActive ? .filteredFoodEntry : .meal` (R8). **Hold-count stepper (DMNC-1562):** a second hold on the same favourite/recent within `QuantityCommit.rearmWindow` (15 s) opens `QuantityCommitRow` as a sibling list row (never nested inside the hold wrapper's Button); ADD rewrites the already-logged entry via `.updateMealEntry` as one `"N× name"` entry with macros × N (pure `Library/Content/QuantityCommit.swift`); scaled entries and hypo favourites are refused as a base; `FavoriteStore` reloads recents and `AppleHealthExport` replaces samples on `.updateMealEntry`. `GlucoseTopBar` is a slim glucose strip above the page title on Log/Settings/Digest; `GlucoseFramedTab` wraps NavigationStack tabs with both. Staleness tiers shared via `Library/Content/GlucoseStaleness.swift` (5 min yellow / 15 min red) — hero and strip must never diverge.
- **CGA root defaults + nav titles** — App.swift applies `.tint(amber)`, `.foregroundStyle(amber)`, `.fontDesign(.monospaced)` at the root: unstyled text renders amber mono ("no real white"). iOS 26 ignores `UINavigationBar.appearance()` title attributes — style titles with `dosNavigationTitle` (principal toolbar item, `App/DesignSystem/Modifiers/DOSModifiers.swift`), never `.navigationTitle` alone. `navigationDestination` is silently IGNORED inside legacy `NavigationView` — use `NavigationStack` (sweep complete as of DMNC-1027).
- **Food analysis has three input paths** — `analyzeFood(imageData:)` for photos, `analyzeFoodText(query:history:)` for NL text (with optional multi-turn follow-up), and `analyzeFoodBarcode(code:)` for barcode scanning (Open Food Facts). All three answer through `.receiveFoodAnalysis(requestID:answer:)`, which the reducer drops unless it matches `foodAnalysisRequestID` (a cancelled request still delivers); they share `foodAnalysisResult/Loading/Error` state and reuse `FoodPhotoAnalysisView` as the staging plate. Photo and text paths require `aiConsentFoodPhoto` consent gate; barcode path does NOT (OFF is free). Text path supports conversational follow-up (up to 3 rounds) when confidence is low — follow-up state lives in `@State` (not Redux), staging plate stays visible during follow-up loading. **Per-item correction (DMNC-1561, Build 139):** an expanded plate row has a REPLACE panel (`Components/ItemReplacePanel.swift`) — typed or dictated query → `FoodItemCandidateRanker` over favourites / PersonalFood / meal history (in-memory + `.searchPlateItems` DB search keyed by query) → rewrite in place; an item-scoped `.analyzeFoodItem(itemID:query:)` → `.setFoodItemAnalysisResult` touches only that row and never `foodAnalysisResult`; SCAN ITEM appends via `ItemBarcodeScannerView(overlayTitle:)`. `EditableFoodItem` carries `originalIndex` + `source`; corrections are matched by `originalIndex` (`StagingPlateCorrections`), never by position. Every plate mic has a `stopToken` bumped before a scanner push. Replace / scan-add / Add Item reset `portionMultiplier`.
- **Treatment workflow (Rule of 15)** — `TreatmentCycleMiddleware` orchestrates guided hypo treatment: alarm fires → `.showTreatmentPrompt` → user logs treatment → 15-min countdown → recheck glucose → stabilised or treat again. Two UI surfaces: UNNotificationAction buttons (background/lock screen) and TreatmentModalView (foreground). Alarm suppression during countdown (sound-only, banners continue) with critical-low safety floor (`alarmLow - 15 mg/dL` breaks through). Treatment cycle state persists to UserDefaults (survives app kill). TreatmentEvent stored in GRDB, read by Hypo Recap. The countdown runs from when the user ate: `treatmentRecheckExpiry` (`AlarmProfile.swift`) = min(eatenAt, now) + wait, used for both expiry and mute; while a cycle is active it counts from the later eaten time. `.startTreatmentCycle` only schedules the recheck notification (60 s if the wait is already over); never judge there. An overdue treatment is judged by `.recheckOverdueTreatment`, which ContentView sends from the sheet's `onDismiss` and on foreground when no sheet is up, or by the next reading. Only readings from after the wait count (`isFromAfterWait`). UNDO restores `pendingRecheckExpiry`, which can be in the past. A judged cycle ends with the next non-low reading (middleware), not only through the banner; a still-low verdict in the background keeps the notification. `treatmentCycleSnoozeUntil` is separate from `alarmSnoozeUntil` — GlucoseNotification checks both. Configurable wait time via `hypoTreatmentWaitMinutes` (default 15). TreatmentBannerView has 4 states: countdown, rechecking, stale data, recovered (auto-dismiss 5s). **Hypo picker (DMNC-1564):** the prompt's CHOOSE FOOD… button opens `UnifiedFoodEntryView(filterToHypoTreatments: true)` where every food (hypo favourites, OTHER FAVOURITES, recents, history search) logs with one tap via `.logHypoTreatment` — no staging plate, no hold, no count mode in that mode; `.logHypoTreatment` is the only action that creates a `TreatmentEvent` and starts the countdown.
- **Hypo Recap** — Log tab → Hypo Recap. Pure `Library/Content/HypoRecap.swift`; `.loadHypoLows` → `hypoRecapMiddleware` (one asyncRead, always 90 days, the view narrows to 30) → transient `hypoLows` (nil = loading). Joins TreatmentEvent to MealEntry, so undone treatments drop out. Descriptive only; medians need 3 lows.
- **Low prompt + snooze** — the low alarm emits `.showTreatmentPrompt` once per low: `treatmentPromptedForLow` (transient) is cleared at `alarmLow + 10`, by `.clearStaleTreatmentPrompt`, or when a cycle ends above the threshold. A pending/open hypo food list is never replaced (`isChoosingTreatment`). Every alarm output asks `isSnoozed(alarm:glucoseValue:)`, never the shorter form: a critical low breaks through any snooze once `criticalLowQuietUntil` (5 min) has passed, and the autosnooze that follows must not shorten the user's snooze.
- **`AppStore.current`** — the store for code SwiftUI doesn't hand it to (app delegate, Siri intents). Observers on `@UIApplicationDelegateAdaptor` never run. Siri intents write to the database themselves, then dispatch `.export…StoredOutsideStore`, which only Apple Health and Nightscout handle.
- **Predictive low alarm** — GlucoseNotification middleware extrapolates glucose trajectory using smoothed `minuteChange` (avg of 3 readings) projected 20 min forward. Fires "Trending Low" notification with `predictiveLowAlarm` UNNotificationCategory ("EAT NOW" button) when predicted to cross `alarmLow`. CRITICAL: does NOT trigger autosnooze — actual low alarm fires independently. Does NOT fire when `treatmentCycleActive` (prevents snooze cascade). Once-per-episode dedup via `predictiveLowAlarmFired` flag, cleared at `alarmLow + 10` or on actual low. Chart shows dashed projection line with red cross marker at predicted threshold crossing. Toggle: `showPredictiveLowAlarm` (default on).
- **Day/night alarm profiles** — Two threshold + volume profiles switched on a fixed user-configured time window (default 22:00→07:00, configurable in Settings → Alarms & Alerts). `state.alarmHigh / alarmLow / alarmVolume` on `DirectState` are `{ get }`-only **computed accessors** that resolve via `state.activeAlarmProfile`; the actual storage lives in six per-profile + four schedule properties (`dayAlarmHigh`, `nightAlarmHigh`, `nightStartHour`, etc.). Day setters dual-write to legacy `alarmHigh / alarmLow / alarmVolume` UserDefaults keys for safe rollback to a pre-feature build; night setters single-write. Migration in `AppState.init` is once-per-install (gate: `hasMigratedAlarmProfiles`) and copies legacy values into both profiles or seeds defaults (180/80/0.2). Treatment cycle, snooze, predictive low, and critical-low breakthrough (`isCriticalLow` helper in `Library/Content/AlarmProfile.swift`) all read the active profile transparently — no cycle pinning. **Accepted boundary-flip behavior:** a hypo cycle started under day rules can declare "recovered" against a more permissive night threshold if the boundary crosses mid-cycle; the predictive-low flag's clear-zone (`alarmLow + 10`) similarly flips. Pinned in `BoundaryFlipBehaviorTests`. The Settings warning rows for "night more permissive than day" discourage the user-config side of this; the deeper threshold-locking refactor is tracked as DMNC-895 for if/when a real-world user reports the failure mode. Sensor end-of-life warnings use `max(dayAlarmVolume, nightAlarmVolume)` so a silenced night never suppresses an overnight failure. Cross-target sync: `AppGroupSharing.writeAlarmProfileData(state:)` mirrors schedule + per-profile thresholds to `UserDefaults.shared` on `.startup`, `.addSensorGlucose`, and each non-volume per-profile setter (volume excluded — slider drag would burn the ActivityKit push budget without user-visible benefit). Live Activity ContentState carries 8 optional schedule + per-profile fields plus the legacy day-anchored `alarmLow / alarmHigh` for pre-upgrade in-flight activities. **Render-time resolution gotcha:** Home Screen widget pre-resolves entries at `getTimeline` build time, so a single-entry timeline can show stale thresholds for up to the reload window past a boundary; `GlucoseUpdateProvider` emits a second timeline entry at the next boundary via `nextAlarmProfileBoundary(...)`. Live Activity is naturally correct via `effectiveAlarmThresholds(at:)` called from the view body. See `docs/solutions/best-practices/widgetkit-timeline-time-of-day-boundary-entries-20260503.md`.
- **Chart markers** — Meal/insulin entries grouped by 15-min `timegroup`; rendering lives in the **Event marker lane** (below), not in-chart. Tapping a group opens detail sheet with individual items (swipe-to-delete, tap-to-edit). Meal edit sheet has Delete button (`deleteCallback`). Insulin tap shows `confirmationDialog` with Delete option.
- **Stale data indicator** — GlucoseView shows "X MIN AGO" warning when latest reading is >5 min old. Yellow (`cgaYellow`) text for 5-14 min, red for 15+ — one function, `AmberTheme.stalenessColor`, shared by hero and strip; the widget timestamp mirrors it. Prevents dosing decisions on silently stale data.
- **Tight-control streak celebration** — `tightControlStreakMiddleware` (`App/Modules/TightControlStreak/`) watches `.addSensorGlucose`/`.setSensorGlucoseValues` and a **pure** `TightControlStreakDetector` (band 80–120 mg/dL, 2h continuous, gap = `max(2×interval, 12min)`, hysteresis re-arm = 2 readings beyond ±5 mg/dL) to fire a one-time "TIGHT CONTROL" celebration. A persisted dedup marker (last-celebrated streak start) makes launch-replay idempotent — no double-fire. Middleware is pure (emits a `withFeedback` flag); the `TightControlToast` controller in ContentView owns sound (`achievement.aiff`) / haptic / VoiceOver, gated to visual-only during night-profile hours and respecting Reduce Motion. Deferred toast: streaks earned while backgrounded present consolidated ("×N") on next `.setAppState(.active)` (the SOLE pending-drain trigger; `.addSensorGlucose`/`.setSensorGlucoseValues` detect-and-present). Lifetime count on the STATISTICS card; Settings → Alarms & Alerts toggle (`showCelebrations`, default on). Registered in BOTH App.swift arrays. DMNC-772 (Build 105).
- **Insulin-on-Board (IOB)** — `IOBCalculator.swift` implements OpenAPS oref0 Maksimovic exponential decay model. `InsulinPreset` enum (rapidActing peak 75m/DIA 6h, ultraRapid peak 55m/DIA 6h) with separate basal DIA (2-24h). IOB computed on-read from `iobDeliveries` (loaded by `IOBMiddleware`), which covers the live 24 h chart plus a selected past day, each with an insulin-duration lead-in (`InsulinDelivery.iobRequest`). It is not a list of active doses; always go through `computeIOB`. Hero display (GlucoseView) with 60s refresh timer, split display toggle (BOLUS = meal, snack and correction; BASAL = basal only, although the property is named `correctionBasalIOB`). Chart AreaMark overlay (cgaCyan/amberDark). Stacking warning in AddInsulinView (amber, correction bolus only, reactive to picker). IOB on TreatmentBannerView (countdown/rechecking states, second line). `InsulinSettingsView` with preset picker, basal DIA stepper, split toggle. Future deliveries excluded from IOB (not yet delivered). Zero threshold: 0.05U.
- **Meal impact overlay** — Tap single meal markers to see 2-hour post-meal glucose delta (color-coded green/amber/red), confounder detection (`detectMealConfounders` in `Library/Content/MealConfounders.swift`, the one clean-meal rule: correction bolus or other food within 2 h before or after, exercise in the 2 h after), and PersonalFood rolling glycemic average. `MealImpactStore` middleware computes impacts on dual triggers (retroactive on app activation + real-time on new glucose readings). `analysisSessionId` links AI-analyzed meals to PersonalFood glycemic scores.
- **Ratio Lab** — ICR/ISF workbench under Settings → Insulin → "Ratios" (`function` icon; the row shows `REF 1:X` once a reference is set). It *teaches the method* and never emits dosing commands (DMNC-1291 track). Pure estimator `Library/Content/RatioEstimator.swift` (500 rule ICR = 500/TDD, 1800 rule ISF = 1800/TDD, empirical ICR = median carbs÷bolus over clean meals; all sample-size-gated at 5 days / 5 meals, spread = P25–P75; `getRatioEvidence()` works out `isClean` again on every load, since stored rows can be wrong) — pinned by `RatioEstimatorTests`. On-demand load (cold path, NOT app-activation): `RatioLabView.onAppear → .loadRatioEvidence → ratioLabMiddleware (guard .active) → DataStore.getRatioEvidence()` (ONE asyncRead) → `.setRatioEvidence`. State: `ratioEvidence: RatioEvidence?` **transient** (3-file), `confirmedICR: Double?` **persisted** (4-file, optional-Double accessor). **There is no `ratioEvidenceLoading` flag** — `RatioLabView` treats `ratioEvidence == nil` as loading (`FiguresLoadingView.inline`); a re-opened screen shows the previous in-memory evidence until the fresh `.setRatioEvidence` lands (no flash-of-empty on re-entry). `RatioLabView` (`App/Views/Settings/RatioLabView.swift`) is a plain `ScrollView` (not a `List`): explainer `.dosCard(.info)`/`.dosHeader(cgaCyan)` → ESTIMATES grid (3 × `StatCard`, gated cards show `—` + `n/5` counter, ISF card converts to mmol/L per `state.glucoseUnit`) → `REFERENCE ESTIMATES — NOT DOSE ADVICE` caption → `COLLECTING EVIDENCE n/5` line (empty state) → REFERENCE row (`SET 1:X AS REFERENCE`/`CLEAR` → `.setConfirmedICR`, empirical-then-500-rule) → EVIDENCE table (bespoke `RatioEvidenceRow`, newest-first; excluded meals dimmed to amberSoft with a teaching tag replacing the ratio — `NO BOLUS`/`ENDED +54`/`HYPO`/`LOW START`/`SMALL MEAL` etc., the exclusions ARE the lesson) → `CleanExperimentCard` checklist (always present) → safety footer. **Safety hard rules:** no imperative dosing language, no carbs-in→units-out field (deliberately never a bolus calculator), every number ships with N/spread, both fixed disclaimers present. Reference ratio is display-only in V1; surfacing it in AddInsulinView is a separate user-gated V2 decision. Full spec: `docs/plans/2026-07-03-ratio-lab-plan.md`.
- **Carb bars (DMNC-1783)** — meals hang as bars under the curve in `CarbBarLaneView`, not in the marker lane. Pure layout in `Library/Content/CarbBarLayout.swift`: bars merge only when they touch, labels merge when they would collide, both through `consolidateByOverlap`. `ChartTimeAxis` (`EventMarker.swift`) is the one time → x mapping for chart lanes. One tap gesture per lane picks the nearest meal. A meal without carbs shows `?g` (`EventMarker.isUnquantified`), never `0g`. `ChartLaneBudget` (same file) shares out the height: when space is short the carb bars go first, then the chips, never the curve. `.chartXScale(domain:)` and a fixed plot width keep the curve on the lanes' axis (`ChartTimeAxis.range`). Doses and meals outside the visible range show at the edge marked `earlier` / `later` (`splitByRange`), so none goes missing; a shared label with unknown carbs reads `40g+?`.
- **Usual range band + Chart Lab** — optional p25–p75 band behind the main chart (`showUsualRange`, default off). `usualRangeMiddleware` reads 30 days through `getClinicReportData` only while the setting is on (when switched on, or on foreground once the evidence is over an hour old) → transient `usualRange`; pure logic in `Library/Content/UsualRange.swift`, hours with under 5 days are left out, and it never runs past the newest reading (not a forecast). Chart Lab has only the NIGHT tab; MEAL SWEEP (`LabSweepView`) opens from Food Impact. A stored tab that no longer exists falls back to `.glucose`.
- **Event marker lane** — Dedicated 60pt lane above the glucose chart for insulin and exercise (meals are the carb bars above). `chipRows` still supports a meal row. Icons per type (`apple.logo`/`AppleIcon` meals, `syringe.fill` bolus + correction, `syringe` outline basal, `figure.run` exercise). Overlap-based consolidation (`consolidateByOverlap`) merges chips whose estimated widths would collide. Each chip stacks **at most 3 rows in the locked order insulin → meal → exercise**: all insulin sub-types (meal/snack bolus, correction, basal) collapse into a **single insulin row** as colored segments, each keeping its color + suffix (`5U` bolus / `2Uc` correction / `10Ub` basal) — this guarantees the ≤3-row / 60pt budget and preserves the correction distinction (DMNC-715). Scored meals get a `★` prefix. Row-building is extracted into a testable `ConsolidatedMarkerGroup.chipRows(isScored:)` (`Library/Content/EventMarker.swift`); `MarkerChipRowTests` pins the 3-row invariant + segment labels. `EventMarkerLaneView` is a self-contained view receiving pre-computed `ConsolidatedMarkerGroup` data and tap callbacks. Tapping a chip or a carb bar opens `EntryGroupListOverlay` for that group.
- **One food input (DMNC-1784)** — `Components/FoodInputField.swift` is the only food text field, shared by Log Meal (pinned with `safeAreaInset(edge: .top)`, not `.searchable`) and `ItemReplacePanel`. MIC / SCAN / PHOTO are buttons inside it; it fills text and never dispatches. Section order in Log Meal: FAVOURITES → RECENT / EATEN BEFORE (first 5 while searching) → NOT IN THE LIST? → AI ESTIMATE (PAID). `Library/Content/FoodQuickAdd.swift` reads "popcorn 40" as name + carbs; history and favourites are searched for the name, the AI gets the whole text. `DictationControl(micToken:)` is the host-drawn mic mode. Hypo mode gets the field without mic, camera, quick add or AI.
- **Food history search (DMNC-1484 lane A1)** — the Log Meal search box reaches the whole `MealEntry` table, not just loaded recents. `searchMealEntries(matching:limit:)` (`FavoriteStore.swift`) runs the name-dedupe query **unfiltered** and filters in Swift with `localizedCaseInsensitiveContains` — deliberately NOT SQL `LIKE`, because SQLite folds ASCII only and would silently miss `äpfel`/`Äpfel` (see `docs/solutions/logic-errors/sqlite-like-folds-ascii-only-non-ascii-search-misses-20260809.md`). Don't "optimise" it back into a `LIKE`. Transient `mealHistoryResults` state follows the `ratioEvidence` 3-file template; **the result payload carries the query it answered** because `Store.dispatch` never cancels in-flight publishers, so a slower older search can land last. Debounced 250ms via `ChartView`'s `DispatchWorkItem` shape, re-armed on return to `.active` (a debounce timer CAN fire while the scene is inactive — unlike `onAppear` loads). Gated on the same trimmed-≥3 predicate as the ASK AI row. Recents cap is 50. Lane A2 (PersonalFood → catalog, per-food portion presets) is still open.
- **Journal notes (DMNC-1485)** — timestamp + free text + one optional `JournalNoteTag` (SICK/STRESSED/SLUGGISH/OTHER), captured from the Log tab and the Digest screen, both via `SheetCoordinator.journalNote`. Fed into `buildDigestPrompt`'s `<events>` block as `NOTE:` lines, **`suffix(5)`** (newest — the evening note is the one that explains a nocturnal excursion) and `sanitizeUserText`-escaped. **Notes are the app's highest prompt-injection surface:** `sanitizeUserText` escapes `& < > { } "`, flattens all Unicode newlines and strips control characters — the braces/quotes matter because `DigestInsight.parse` takes everything between the first `{` and last `}`, so an unescaped note could forge an insight with fabricated `tips`. `<recent_days>` replays the parsed `headline`, not raw stored JSON. Consent is `aiConsentDailyDigestV2` — bumped from the unversioned key so users re-affirm once now that free text is sent; old key left unread for rollback. `.addJournalNote` refreshes `dailyDigestEvents` via a **targeted** `getDailyEvents`, never `.loadDailyDigest` (which drops an insight older than 4 h and then fires a paid Claude call).
- **Daily Digest tab** — Fourth tab (Overview > Lists > Settings > Digest) showing daily glucose summary. `DailyDigestMiddleware` computes stats from raw GRDB data (glucose, meals, insulin, exercise) and generates AI insight via Claude Haiku with full context + 7-day cross-day history. `DailyDigest` model persisted to GRDB for history browsing. Date navigation for past days. Every load recounts the day and `DailyDigest.current(fresh:stored:)` picks: today keeps an insight younger than 4 h, a past day keeps its stored row unless readings or entries came in later. Stats, events and insights for a day other than the one shown are dropped. Separate `aiConsentDailyDigest` consent toggle. Events loaded into `dailyDigestEvents` state for timeline display. `DigestView` has date nav bar, 2x3 stats grid (color-coded), AI insight card (cyan border), and chronological event timeline. The insight is structured JSON (`Library/Content/DigestInsight.swift`: headline/grade/facts/tips/cheer) stored in the existing `aiInsight` string column and rendered as a DOS infographic with a staged reveal; unparseable/legacy rows fall back to plain-text rendering.
- **Digest food day + week grid** — `.loadDigestFood(date:)` → `digestFoodMiddleware` (one asyncRead, both App.swift arrays) → `.setDigestFood(food:events:)` → transient `digestFood`, which also refreshes the CARBS/INSULIN cards and the timeline. Never refresh through `.loadDailyDigest` or `.setDailyDigestEvents` (both can start a paid AI call; the first destroys today's stored insight). `FoodDay` adds a coverage check (20-minute maximum gap) on top of `ResponseKernel`. Pure logic in `Library/Content/FoodDay.swift` and `FoodWeek.swift`; the rise comes from `ResponseKernel`, and unlogged carbs stay nil, never 0. `buildDigestPrompt` and `digestSystemPrompt` take `glucoseUnit`; any new glucose number in the prompt goes through the local `glucose()` helper.
- **Clinic Report export (DMNC-1304)** — Settings → Glucose & Display → "Clinic Report" generates a clinician-readable summary (PDF primary, CSV fallback) over a selectable 14/30/90-day period, shared via the system share sheet. Pure model + math in `Library/Content/ClinicReport.swift` (`ClinicReportBuilder`: always-24-entry hourly pattern, hypo-episode run-splitting, event counts, percentile — unit-tested). `ClinicReportStore.getClinicReportData(days:)` is ONE `asyncRead` (no writes); `clinicReportMiddleware` (`App/Modules/Report/`, registered in BOTH App.swift arrays) `Publishers.Zip`s it with `getSensorGlucoseStatistics(days:, lowerLimit: 70, upperLimit: 180)` — **the consensus TIR band, NOT the user's alarm profile** (a clinician expects standard 70–180 or the report is non-comparable) — then either writes CSV via the shared `createFile`/`writeFile` or renders a DOS-styled A4 PDF on the **MainActor** via `ImageRenderer` → CGContext (`ClinicReportPage`; the codebase's FIRST PDF — keep any `ImageRenderer`/PDF-context code under `App/`, never `Library/`). Emits `.sendFile(fileURL:)` — the Log middleware's `SendService` owns share-sheet presentation, never build your own. `.generateClinicReport(days:format:)` mirrors the export actions' `appIsBusy` reducer pattern; the middleware's `.catch` clears `appIsBusy` on failure. Pseudonymous by design (no name/DOB), reference-only, consensus dates ISO `yyyy-MM-dd`. `getSensorGlucoseStatistics` is fileprivate — exposed module-wide via the thin `clinicGlucoseStatistics` wrapper in `SensorGlucoseStore.swift`. Render seam pinned by `ClinicReportRenderSeamTests` (asserts a valid non-empty `%PDF`).
- **Alarm sounds** — files in `Library/Resources/` must stay `.aiff` with PCM, IMA4, µLaw or aLaw audio under 30 s, or iOS plays its default sound instead (`AlarmSoundFileTests`).
- **Always-on changelog (DMNC-1147)** — `CHANGELOG.md` is the single authored source for both an in-app "What's New" and TestFlight release notes (no second changelog, no per-build authoring). **Parser:** `Library/Content/Changelog.swift` — pure `ChangelogParser.parse(_:)` → `[ChangelogBuild]` (newest-first; `[Unreleased]` excluded; range headers like `35–48` keep their label, sort by first int), stripping developer metadata (`— DMNC-NNN, PR #NN` and the multi-issue / chained `— A — B` / trailing-word / period variants — **iterative** strip that never eats an embedded prose em-dash) and the `{tour:<key>}` deep-link marker. `ChangelogParser.bundled()` reads the committed `Library/Resources/CHANGELOG.md` copy via `FrameworkBundle.main` (excluded from the widget target). **In-app:** `App/Views/WhatsNew/WhatsNewView.swift` renders builds as DOS patch-notes cards (`PATCH NOTES · BUILD N` banner, CGA-coded section labels: green Added / amber Changed / cyan Fixed / red Removed, the digest's `stagedReveal` cascade lifted to `DOSModifiers.swift`). Auto-sheet (`SheetCoordinator.whatsNew`, capped to 3 + `SHOW ALL`, links active) presents once per update via `ContentView.presentWhatsNewIfNeeded()` — pure decision in `WhatsNewPresenter.shouldPresent` (fresh-install sentinel `lastSeenBuild == 0` records silently; suppressed while `treatmentCycleActive || showTreatmentPrompt || recheckDispatched`, deferring without advancing). `lastSeenBuild` advances **at present time**, not dismiss (so the deep-link dismiss path can't strand it). The permanent history lives in Settings → System & About → "What's New" (`AboutView`, links inactive). Deep links (`Library/Content/ChangelogDestination.swift`, closed key set) dismiss-then-navigate at tab / Settings-category granularity — the net-new Settings-category push uses the transient (non-persisted) `selectedSettingsCategory` + `navigationDestination(item:)` in `SettingsView`. **Deploy:** see the Deploy bullet above (`deploy.sh` refresh + `scripts/asc-release-notes.sh` ASC push, shell cleaning reproduces the parser's KTD2 grammar).
- **GRDB deadlock: never write inside asyncRead** — `DatabaseQueue` serializes all access. Calling `dbQueue.write` from inside a `dbQueue.asyncRead` callback deadlocks (read holds queue, write waits for queue). Always return data via the Future promise and do writes separately. See `docs/solutions/logic-errors/grdb-write-inside-asyncread-deadlock-20260420.md`.
- **Combine Future-to-async bridge: guard double-resume** — When bridging a `Future` to async/await via `withCheckedThrowingContinuation`, the `receiveValue` and `receiveCompletion` callbacks both fire (Future emits one value then completes). Must use a `resumed` flag to call `continuation.resume` exactly once. See `docs/solutions/logic-errors/combine-future-async-bridge-double-resume-20260420.md`.
- **Widgets consume `AmberTheme`/`DOSTypography` directly** — `Library/` is compiled into the widget target via `fileSystemSynchronized`, so all design tokens are available without mirroring. `Widgets/WidgetDesignSystem.swift` holds only widget-scale type roles (`WidgetFonts` — e.g. glucoseHero 44/52 vs app 60), the `phosphorGlow` modifier, and `DataStaleness` colour extensions. No `WidgetColors` shim exists. Pure logic types (`SparklineBuilder`, `DataStaleness`) live in `Library/Content/SparklineBuilder.swift` (both targets) for testability.
- **Widget shared data via App Group** — `AppGroupSharing` middleware writes TIR, IOB, last meal, and sparkline to `UserDefaults.shared` (App Group suite) on each glucose update. IOB is shared as doses (`sharedIOBDoses`), never as a number, so it decays at render time; nil = unknown and nothing is shown. It is cleared on every action in `DirectAction.changesIOBDoses` and set again by `.setIOBDeliveries`. Doses saved outside the store (Siri) must call `shareDoseStoredOutsideStore`. Widget data writes dispatch to background queue.
- **Live Activity data flows through ContentState** — never read `UserDefaults.shared` directly in Live Activity views. All data (glucose, IOB, sparkline) must pass through `SensorGlucoseActivityAttributes.ContentState` via `ActivityGlucoseService.getStatus()`. Direct UserDefaults reads bypass ActivityKit's sync mechanism and serve stale data on lock screen/rehydration. Build content only via `ContentState.activityContent`, which sets `staleDate`.
- **Nightscout insulin** goes through `NightscoutInsulinSync`, one request at a time. An edit looks up all copies, PUTs by ObjectID or else POSTs, reads back, then deletes the other copies. Never rely on a POST to overwrite (newer servers also compare the amount), and never send a plain `find[created_at]=` (servers throw; use `$gte`/`$lte`). `.restoreInsulinDelivery` uploads too; glucose restores don't. Meals are not uploaded. Log only status codes, never replies or URLs.
- **Imported meals** — `MealEntry.isImported` (id = HealthKit UUID) is never exported back to Health. Pass it on in every id-preserving init.
- **Snapshot testing** — XCTest target `DOSBTSTests` with 350+ tests covering SheetCoordinator present/preempt semantics + treatment decision matrix, GlucoseStatusBar R7b state mapping + R8 routing, GlucoseStaleness tiers, MealItemRow display model, DigestInsight parsing, caption-contrast pins, design-token + animation-token value pins (`DesignTokenPinTests`/`AnimationTokensTests`), event-marker chip-row 3-row-invariant layout (`MarkerChipRowTests`), design-system source-scan guards (`StyleGuardTests` — reads `.swift` off disk and fails on banned `.font(.system(`/system Dynamic Type, `.foregroundColor`, `Color.black`, `cornerRadius`, `ProgressView()`, inline animation curves, and raw `Color(red:)` outside `AmberTheme`; DMNC-1222), IOB calculation engine, IOB reducer state, treatment cycle lifecycle, predictive alarm flags, alarm snooze auto-clear, treatment prompt state, MealImpact model, MealImpact reducer, delta thresholds, rolling average math, analysisSessionId linkage, PersonalFood glycemic fields, DailyDigest model/reducer, GlucoseStatistics computed properties, SensorGlucose clamping/minuteChange, SensorTrend slope classification, CustomCalibration regression, Sensor lifecycle, alarm thresholds, connection state, and glucose unit switching. Swift Testing framework (`@Test`, `#expect`). Run with Cmd+U on simulator. Tests are UserDefaults-isolated: `AppState(defaults:)` accepts an injected store, and `makeTestDefaults()` (DirectReducerTests.swift) hands every test a fresh suite — never construct `AppState()` bare in tests or pollution flakes return.

## Project Structure

```
App/
  App.swift                    # @main DOSBTSApp entry point
  AppState.swift               # DirectState implementation (UserDefaults-backed)
  DesignSystem/
    Components/DOSButtonStyle.swift  # App-only button styles
    Modifiers/DOSModifiers.swift     # App-only view modifiers
  Modules/                     # Feature middlewares
    SensorConnector/           # BLE/NFC sensor connections
      SensorConnector.swift    # Main middleware + glucose filtering
      SensorBluetoothConnection.swift
      LibreConnection/         # Libre 2, LibreLink, LibreLinkUp
      BubbleConnection/        # Bubble transmitter
      VirtualConnection/       # Simulator testing
    DataStore/                 # GRDB-based persistence
    Nightscout/                # Nightscout upload
    AppleExport/               # HealthKit & Calendar export
    GlucoseNotification/       # Glucose alerts
    ConnectionNotification/
    ExpiringNotification/
    BellmanAlarm/
    ReadAloud/
    WidgetCenter/
    ScreenLock/
    TreatmentCycle/            # Hypo treatment workflow (Rule of 15)
    Claude/                    # AI food photo analysis (Claude Haiku)
    IOB/                       # Insulin-on-Board decay model middleware
    MealImpact/                # Meal impact overlay computation middleware
    DailyDigest/               # Daily digest stats + AI insight middleware
    Report/                    # Clinic report PDF/CSV export middleware (DMNC-1304)
    Log/
    Debug/
  Views/
    OverviewView.swift         # Main glucose display
    DigestView.swift           # Daily digest tab (stats grid, AI card, timeline)
    SettingsView.swift         # Settings hub — 6 category rows, each pushes a category screen
    CalibrationsView.swift
    ListsView.swift
    Overview/                  # Chart, sensor, connection subviews
    Settings/                  # Category screens (Alarms & Alerts, Glucose & Display, Insulin, Sensor & Connection, Integrations, System & About) + section-provider views
    SharedViews/               # Reusable components
    AddViews/                  # Meal entry, photo analysis, insulin, blood glucose, calibration
Widgets/
  Widgets.swift                  # @main WidgetBundle
  WidgetDesignSystem.swift       # Widget-local colors, fonts, phosphor glow
  GlucoseWidget.swift            # Home screen (small/medium/large) + lock screen widgets
  GlucoseActivityWidget.swift    # Live Activity + Dynamic Island
  SensorWidget.swift             # Lock screen sensor lifetime gauge
  TransmitterWidget.swift        # Lock screen transmitter battery gauge
Library/
  Extensions/State.swift       # Store class, Reducer/Middleware typealiases
  DirectState.swift            # State protocol
  DirectAction.swift           # Action enum
  DirectReducer.swift          # Reducer function
  DirectStore.swift            # DirectStore typealias
  DirectNotifications.swift
  Content/                     # Domain models (Sensor, SensorGlucose, BloodGlucose, etc.)
  DesignSystem/                # Shared design tokens (both targets)
    AmberTheme.swift           # CGA amber color tokens
    DOSTypography.swift        # SF Mono font styles
    DOSSpacing.swift           # 8px grid spacing
  Extensions/                  # Swift type extensions
```

## Sensor Connection Protocol

All sensor connections implement `SensorConnectionProtocol` (`Library/Content/SensorConnection.swift`):
```swift
protocol SensorConnectionProtocol {
    var subject: PassthroughSubject<DirectAction, DirectError>? { get }
    func pairConnection()
    func connectConnection(sensor: Sensor, sensorInterval: Int)
    func disconnectConnection()
    func getConfiguration(sensor: Sensor) -> [SensorConnectionConfigurationOption]
}
```

Connections emit `DirectAction`s through a `PassthroughSubject`. Available connections:
- `Libre2Connection` — Direct Libre 2 via NFC+BLE
- `LibreLinkConnection` — LibreLink companion
- `LibreLinkUpConnection` — LibreLinkUp cloud API
- `BubbleConnection` — Bubble transmitter via BLE
- `VirtualConnection` — Simulated data for testing

**Background relaunch:** `SensorBluetoothConnection` opts in to CoreBluetooth state restoration (one restore identifier per connection class), so iOS relaunches the app for the next reading after it was removed from memory or crashed — not after a force quit (TN3115).
- On such a launch `appState` is `.inactive`: alarms must not be guarded on `.active`, and a Live Activity can't be requested (`adoptRunningActivity` keeps the old one).
- `isRestoredLinkStreaming` is true only while the restored link still notifies. It skips the Libre 2 unlock, so reset it wherever a link can end.
- `getConfiguration(sensor:)` runs inside the reducer. It must never create a connection.
- The loss of signal alarm is a dead-man's switch: always pending, restarted by every reading (`ConnectionLostAlarm.change`). A state in which a connected sensor sends no readings must clear or restart it.

## Design System: DOS Amber CGA

Source: eiDotter design system. Shared tokens in `Library/DesignSystem/` (`AmberTheme.swift`, `DOSTypography.swift`, `DOSSpacing.swift`). Shared surface chrome in `Library/DesignSystem/Modifiers/DOSSurfaces.swift`. App-only components in `App/DesignSystem/` (`Components/DOSButtonStyle.swift`, `Modifiers/DOSModifiers.swift`).

**Surface chrome (`.dosCard` / `.dosHeader`, DMNC-1216)** — `DOSSurfaces.swift` (both targets) is the ONE place for card panels and section headers; never hand-roll `overlay(Rectangle().stroke(...)) + background`. `.dosCard(_ variant:stroke:padding:)` has four `DOSCardVariant`s — `.panel` (cardBackground #1A1000 / amberDark — no greys, DMNC-1663), `.info` (clear/cgaCyan, AI framing), `.stat` (surfaceTint/borderSubtle, StatCard), `.toast` (scrimHeavy/amber, toasts + treatment banner). `stroke:` overrides the variant stroke for stateful borders; `padding: nil` defers padding to the caller. `.dosHeader(_ color:)` is the canonical section header (12pt semibold mono, 1.2 tracking, uppercase, no glow; amberSoft default / amber emphasis / cgaCyan AI). Variant fill/stroke are pinned in `DesignTokenPinTests`. System `Section` headers (`header: {` trailing closures wrapping `Label`/`Text` — 48 sites across 21 files under `App/Views/`, incl. Settings, Statistics, and entry sheets) all render through `.dosHeader()` too, enforced by `StyleGuardTests.rule9_sectionHeadersUseDosHeader`.

Key colors:
- **Primary amber:** `#ffb000` (P3 phosphor 602nm)
- **Dim text:** `#b87c1a` → `AmberTheme.amberSoft` (DOS-86 textDim; ≈5.9:1, AA)
- **Dim amber:** `#9a5700` (decoration: borders, strokes — not text) → `AmberTheme.amberDark`
- **Bright amber:** `#fdca9f` (highlights) → `AmberTheme.amberLight` (NOT amberBright)
- **Background:** `#000000` (pure black)
- **No greys:** one phosphor + CGA signals; disabled = `amberDark`, raised surface = `cardBackground` #1A1000. `DesignTokenPinTests.noNeutralGreys` guards it.
- **Success/Low:** `#55ff55` (CGA green) → `AmberTheme.cgaGreen`
- **Error/High:** `#ff5555` (CGA red) → `AmberTheme.cgaRed`
- **Warning:** `#ffff55` (CGA yellow) → `AmberTheme.cgaYellow` (stale-data tier; DOS-86 `warning`)
- **Info:** `#55ffff` (CGA cyan) → `AmberTheme.cgaCyan`
- **Semantic tiers (pre-blended):** `borderFaint/Subtle/Strong` (amberDark @0.3/0.4/0.6), `textFaint` (amberDark @0.7, decoration only — not text), `surfaceTint` (amber @0.04), `scrim` (black @0.7), `scrimHeavy` (black @0.95), `inkOnAmber` (dosBlack) — for a fixed one-off dim, use a tier, not `.opacity()` on a palette token in a view (a few animated/parametric `amber.opacity(…)` sites are sanctioned — see docs/design-system.md → Enforcement)

Typography API (`DOSTypography`): `displayMedium` (28pt bold), `numeral` (24pt semibold), `bodyLarge` (20pt), `body` (17pt), `bodySmall` (15pt), `caption` (12pt), `button` (17pt semibold), `label` (11pt medium), `microLabel` (10pt medium), `tabBar` (10pt medium — tab semantics only), `micro` (9pt), `glucoseHero` (60pt bold), `mono(size:weight:)`. No `headline` or `title` members. Sizes 13/14/18/20/22 and heroes 36–64 use `mono(size:weight:)`.

Rules:
- All text uses monospace fonts (`DOSTypography`)
- Intended differences from DOS-86: pure black screen, bright cyan info, SF Mono (DMNC-1665) — don't "fix" them.
- Sharp corners preferred (DOS aesthetic)
- Dark theme only (`.preferredColorScheme(.dark)`)
- 8px grid spacing
- SF Symbols have inconsistent intrinsic sizes — use `.frame(height:)` on icons when pixel-perfect alignment matters
- Fast, snappy animations (linear, short duration)

**Prototype-Driven Design Workflow** (provisional — full docs in `docs/design-system.md`):
- **Dense/new screens**: use a Figma frame as the exact design source-of-truth. Frame URL → live MCP read (`mcp__claude_ai_Figma__get_design_context`) → implement → verify by screenshot.
- **Small/incremental changes**: prose description is fine — no frame required.
- **No-MCP fallback**: implement from the committed PNG snapshot + companion spec in `docs/design-frames/` (see `docs/design-frames/README.md`).
- **Token consumption flow**: PORT (existing `AmberTheme` token) → SKIP (system-handled) → EVALUATE (new: add to `AmberTheme.swift`, update `DesignTokenPinTests.swift`, document here). Never copy raw hex — **guard-enforced**: `StyleGuardTests` (rule 8) fails `Cmd+U` on any raw `Color(red:)` outside `AmberTheme.swift`, and rules 1–7 lock the rest of the design-system conventions (see docs/design-system.md → Enforcement).
- **Platform constraints** (check before implementing any frame): `dosNavigationTitle` for nav bar titles; `safeAreaInset(edge: .bottom)` for persistent bars; no nested `.sheet` inside a sheet; no real white; `DOSTypography` members only; `NavigationStack` not `NavigationView`.

## Adding New State Properties

**For UserDefaults-backed settings** (toggles, preferences), add in 4 files:
1. `Library/DirectState.swift` — protocol declaration
2. `App/AppState.swift` — property with `didSet` + init from UserDefaults
3. `Library/Extensions/UserDefaults.swift` — `Keys` enum case + computed property
4. `Library/DirectReducer.swift` — reducer case

**For GRDB-backed data** (arrays loaded from database like `mealEntryValues`, `favoriteFoodValues`), add in 3 files — skip UserDefaults:
1. `Library/DirectState.swift` — protocol declaration
2. `App/AppState.swift` — property with default `= []` (no `didSet`, no UserDefaults)
3. `Library/DirectReducer.swift` — reducer case for the `set` action

Don't forget `Library/DirectAction.swift` if a new action is needed.

## Adding New Files to Xcode Project

The project uses Xcode's `fileSystemSynchronized` build system (DMNC-768). New `.swift` files placed anywhere under `App/`, `Library/`, or `Widgets/` are picked up automatically — no pbxproj edits needed.

Exceptions:
- **Tests** are NOT auto-synced. New files under `DOSBTSTests/` must be added to the `DOSBTSTests` group and `PBXSourcesBuildPhase` in `project.pbxproj` manually.
- **Widget-only exclusions.** The `DOSBTSWidget` target excludes `Library/Extensions/Float.swift` and all files in `Library/Resources/` (audio + `sensor.png`). If you add a new file under `Library/Resources/` that the widget should NOT include, add it to `E8217F012F97F9B800ACCE52 /* PBXFileSystemSynchronizedBuildFileExceptionSet */` in `project.pbxproj`.
- **Info.plist** is excluded from auto-inclusion (uses explicit `INFOPLIST_FILE` build setting).

## Adding GRDB Table Columns

Use `DatabaseMigrator` in the store's `create...Table()` method (see `SensorGlucoseStore.swift` for pattern):
```swift
var migrator = DatabaseMigrator()
migrator.registerMigration("description") { db in
    try db.alter(table: MyModel.Table) { t in
        t.add(column: MyModel.Columns.newColumn.name, .double)
    }
}
try migrator.migrate(dbQueue)
```
Also add the column to the `Columns` enum in `DataStore.swift`.

## Development Rules

Key constraints from `docs/development-rules.md`:
- **No force unwrapping** (`!`) — use guard/let, optional chaining, nil coalescing, or `URL(staticString:)` (`Library/Extensions/URL.swift`) for static URL literals
- **Async/await** for new code, no completion handlers
- **HealthKit is source of truth** for health data
- **Privacy by design** — no PII in logs/metadata
- **Offline-first** — core functionality works without network
- **No secrets in Redux actions** — never put API keys or tokens in action associated values; use Keychain as a side channel
- Conventional commits: `type(scope): subject` (feat, fix, docs, style, refactor, test, chore)

## CHANGELOG

- Every user-visible change goes under `## [Unreleased]` in `CHANGELOG.md` as part of the same PR that ships the change. "User-visible" = ships in the app binary and a user can observe it (new feature, bug fix, copy change, visible layout change). Internal-only changes (refactors, tooling, CI, compound learnings, developer docs) don't need an entry.
- When bumping `CURRENT_PROJECT_VERSION` for TestFlight, promote the `[Unreleased]` block to `## [Build N] — YYYY-MM-DD` and add a new empty `[Unreleased]` above it.
- Date is the TestFlight upload date, not the commit date. Use `git log` or App Store Connect to verify if in doubt.
- Group entries under `Added` / `Changed` / `Fixed` / `Removed` per [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Append ` — DMNC-NNN, PR #NN` when the entry has a tracking issue and/or PR; otherwise just the description.
- **Things to test:** start an entry with `{test}` when it still needs a look on a real phone (new features by default). What's New shows a TEST tag, the TestFlight notes a `TEST:` prefix (DMNC-1804). Remove the mark once Dom confirms it.
- **Deploy-time cross-check:** before promoting `[Unreleased]`, list PRs merged since the last `chore: bump build` commit and backfill any missing user-visible entries (PR #55/DMNC-1039 slipped through and was caught this way at Build 102).
- **Split-cycle rule:** if a feature merges before the `CURRENT_PROJECT_VERSION` bump but ships only after the next bump, move its entry to the correct `[Build N]` at promotion time.
- **Yanked builds:** if a TestFlight build is withdrawn, leave its `[Build N]` block in place and add a `**Yanked.**` header line with the reason. Promote the next `CURRENT_PROJECT_VERSION` bump as normal.

## Docs

Additional documentation in `docs/`:
- `design-system.md` — Full design system spec
- `plans/` — Plans, most of them shipped; check the CHANGELOG before building from one
- `architecture.md`, `requirements.md`, `technology-stack.md`, `project-structure.md`, `ui-mockups.md`, `apple-watch-architecture.md` — outdated: written for EatThisDie, the app planned before this fork. They don't describe this code.
- `solutions/` — Documented solutions to past problems (bugs, best practices, workflow patterns), organized by category with YAML frontmatter (`module`, `tags`, `problem_type`). Relevant when implementing or debugging in documented areas.

`CONCEPTS.md` (repo root) — shared domain vocabulary (entities, named processes, status concepts); relevant when orienting to the codebase or discussing domain terms.

# Food absorption on the chart, correct times, sleep and Siri insulin

Tracking: DMNC-1888 (idea and decisions, verbatim). Related: DMNC-1502 (absorption model).
Status: Phase 1 is in Build 167, phase 2 is built for Build 168. Phase 3 is built for Build 170. Phase 4 is built for Build 172; comparing it with real glucose curves is open. No sub-issues yet.

## Decided by Dom (2026-12-22)

- Carbs still being absorbed hang from the top of the plot, a mirror of the insulin curve. The labels stay at the top.
- Logging a meal plays a short animation: a block drops in and settles into its shape.
- Every meal uses the same 3 hours to start with. Absorption by type of food comes later, but the data for it is collected now.
- Only the user corrects times, one entry at a time.
- Entries can be corrected for 48 hours, then they are locked. They can still be deleted.
- Insulin is logged by asking Siri.

## Proposed, not yet confirmed

- Insulin is not read from Apple Health. Siri logs into DOSBTS directly, which avoids counting a dose twice.
- The 48 hours count from the entry's own time, not from when it was logged. A new time must also lie within the last 48 hours.
- The lock covers every field (amount, type, time, name), for meals and insulin.

## Phase 1: correct data (built, Build 167)

As built: a late dose has its own Siri intent (`LogLateInsulinIntent`), because Siri only asks for required values. The shortcut list is now full at 10. The staging plate also dropped protein, fat, calories and fibre of new meals; they are saved since this build, so Phase 4 has no data from before it.

1. `CombinedEntryEditView`: meal and insulin each get their own time. Today they share one, so correcting one moves both.
2. 48-hour lock as a pure rule in `Library/Content/`, with tests on both sides of the limit. The editor is read-only past it and says why; delete stays. UNDO right after a delete must still work for old entries. Check that no other path changes an old entry: `.updateMealEntry` is also used by the count stepper.
3. Sugar: new optional column by `DatabaseMigrator`, filled from Open Food Facts and the AI estimate, exported to Health as `dietarySugar`. That is a new Health permission: `requestAuthorization` will prompt once, and the export must keep working if sugar alone is refused. Unknown stays nil, never 0.
4. Siri `AddInsulinIntent`:
   - Ask for the type when it isn't said. Today it silently logs a snack bolus, so a 20 U basal dose would count as 20 U of rapid insulin on board.
   - Read units and type back and ask before saving, as `LogMealWithInsulinIntent` does.
   - Optional time ("when did you take it?"), so a dose can be logged late. Same 48-hour limit, never in the future.

## Phase 2: chart (built, Build 168)

As built: the scale is fixed at 100 g for 30% of the plot height and only stretches when more than that is left at once. Heart rate was in the strip in Build 168; Dom wanted it back in the plot on the glucose axis, so it is there again. Sleep uses the dim amber, because the palette's blue already means basal.

1. Pure absorption model in `Library/Content/`, tested like `IOBCalculator`: 3 hours, remaining grams at a time, summed over meals. Meals without carbs give no shape and keep their `?g` label.
2. The shape hangs from the top of the plot on its own fixed scale and must never change the glucose axis (`ChartScale`). It is drawn under the glucose line. Check a day with glucose near 300, where the two meet.
3. Carb labels move to the top and keep the merging and tap behaviour of `MealLaneView`; the bars under the chart go.
4. Exercise moves from the top of the plot to a context strip under the chart, with sleep (a line with small Zs) and, if its overlay is on, heart rate. The strip takes the meal lane's height in `ChartLaneBudget`.
5. Sleep is read from Health for the visible range. `LabHealthKitService.fetchSleep` exists for the NIGHT tab. Missing data draws nothing: "no data" is not "awake".
6. Drop animation only for a meal just logged, using `AnimationTokens`; none with Reduce Motion.
7. The shape is labelled as an estimate. No dosing language.

## Phase 3: more from Health (built, Build 170)

As built: only deletions that Health reports count, a missing sample never removes a meal. Nutrients that can't be matched to one food stay unknown. Reading fibre and sugar is a new permission, asked for when the Apple Health settings are opened.

1. Import protein, fat, fibre, sugar and calories with the carbs of a meal from another app.
2. Follow corrections and deletions made in Health within the 48 hours. A corrected sample arrives with a new UUID, so it must replace the old meal, not add a second one.

## Phase 4: type of food (speeds built, Build 172)

As built: three speeds (`AbsorptionSpeed`), after the classes of the Loop app (30 min, 3 h, 5 h). Fast is 1 h, because Loop's 30 minutes are meant for treating a low. Slow means at least 300 kcal from fat and protein, fast means at least 80% sugar and at most 3 g each of fat, protein and fibre. Those limits are our own choice, not taken from a study. Unknown values keep 3 h.

Open: the comparison with the glucose curves. Nutrients are only saved since Build 167, so there are too few clean meals to learn from yet, and insulin hides much of the effect.

Vary the duration by fat, protein, fibre and sugar, and compare it with the glucose curves of clean meals (`detectMealConfounders`). Keep the 3 hours wherever the data doesn't show a better fit.

## Needs a real phone

Siri wording and the read-back, the Health permission prompt, sleep data, legibility of the hanging shape at 3 h and 24 h.

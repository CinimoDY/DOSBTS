# Coding standards

Rules code in this repository follows. Each is a defect class that has already shipped or been caught here and that no lint rule or test target checks. Design-token and style rules are enforced by `StyleGuardTests`, so they are not repeated here. Detail lives in the linked solution records under `docs/solutions/`.

## Persistence (GRDB)

- Never write to the database from inside an `asyncRead` callback. `DatabaseQueue` serializes access, so the write waits for the read that holds the queue and the app deadlocks. Return the data through the `Future` and write separately. See `logic-errors/grdb-write-inside-asyncread-deadlock-20260420.md`.
- Every `Future` must complete on every path, including when `dbQueue` is nil. A dangling `Future` hangs its subscriber for good. See `logic-errors/grdb-future-nil-dbqueue-hangs-subscriber-20260318.md`.
- When a loader pairs two kinds of rows (a meal with its bolus), fetch each over a window at least as wide as the widest consumer of the pair. A narrower window returns nothing, with no error. See `logic-errors/grdb-mismatched-fetch-windows-silent-zero-result-20260704.md`.
- Do not search user text with SQL `LIKE` or `COLLATE NOCASE`. SQLite folds ASCII only, so non-ASCII names silently miss. Filter in Swift with `localizedCaseInsensitiveContains`. See `logic-errors/sqlite-like-folds-ascii-only-non-ascii-search-misses-20260809.md`.

## Combine and async bridges

- When bridging a `Future` to async/await, resume the continuation exactly once. Both the value and the completion callbacks fire. See `logic-errors/combine-future-async-bridge-double-resume-20260420.md`.

## Redux middleware

- A middleware runs after the reducer, on the new state. A guard that reads state the reducer sets for the same action blocks its own work. A guard that reads state set by a later action in the same emitted chain sees the old value. Guard on state that is already set when the action arrives. See `logic-errors/middleware-race-condition-guard-blocks-api-call-Claude-20260313.md` and `logic-errors/middleware-chain-sequential-action-race-treatmentcycle-20260704.md`.
- A middleware publisher that loads data for a view must not end in a bare `.failure`. The store logs and drops it, so a view that treats "state is nil" as loading spins forever. Catch the failure, log it, and emit the empty or safe value. See `logic-errors/middleware-failure-swallowed-nil-as-loading-spins-20260704.md`.
- Undo and restore paths must use dedicated `restore*` actions that only the data store handles. Re-dispatching an `add*` action fires alarms, read-aloud, exports and treatment logic for a historical value. See `logic-errors/redux-undo-live-event-action-fires-middleware-side-effects.md` and `logic-errors/redux-undo-uuid-mismatch-middleware-creates-object-20260315.md`.
- A persisted "show X" flag must be re-checked against current state by every presenter before it shows X. Otherwise a prompt outlives its cause (the stale LOW GLUCOSE prompt). See `logic-errors/persisted-intent-flag-needs-currency-gate-stale-treatment-prompt-20261012.md`.

## Background and widgets

- Work that must happen while the app is backgrounded must not depend on SwiftUI `.onChange`, which does not fire for a backgrounded scene. See `logic-errors/swiftui-onchange-dormant-when-backgrounded-20260424.md`.
- Widget timelines resolve at build time. Content that depends on the time of day needs an extra timeline entry at each boundary. See `best-practices/widgetkit-timeline-time-of-day-boundary-entries-20260503.md`.

## Insulin on board

- Do not integrate segmented basal infusion for IOB. It extends the observable tail to about twice the insulin duration. Use point-dose decay. See `logic-errors/basal-iob-segmented-infusion-extends-tail-past-dia-20260505.md`.

## Secrets and prompts

- Escape user-entered strings before they go into an AI prompt. An unescaped string can forge structure the parser trusts. See `security-issues/xml-injection-ai-prompt-context-20260318.md`.
- Never put API keys or tokens in action associated values. Use the Keychain as a side channel. See `security-issues/redux-action-secret-leakage-keychain-side-channel.md`.

## Maintaining this file

A defect class enters this file only when it appeared in a review finding the author fixed, a fix commit, a cleanup that removed it across the codebase, or a solution record, and no check covers it. State the class as a condition in a few sentences that stay true without naming volatile numbers or symbols, and group rules by area. Retire a rule when a check starts enforcing it or the code it guarded is gone.

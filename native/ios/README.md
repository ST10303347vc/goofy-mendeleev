# Goofy for iPhone and iPad

A standalone SwiftUI iOS 16+ app for the Goofy desktop tracker’s local workflow.
Open `GoofyNative.xcodeproj`, select **GoofyNative**, choose an iPhone simulator
or your signed device, and Run. The shared scheme deliberately runs **without
attaching the debugger** (`PosixSpawn`, empty debugger identifier). Device
installation needs your signing team. No deployment or release is configured.

The app supports:

- Tasks and arbitrarily nested steps, notes, priority, daily/weekly repeat,
  completion, reopening, editing and confirmed deletion.
- Manual Build habit check-ins, undo, local-calendar streaks and deletion.
- Manual dated weight measurements in kg or lb, editable history, neutral week/month/year trends and an optional target for gain, loss or maintenance.
- Manual 150 ml water logging with the desktop's bottle/tier point boundaries.
- A daily reflection up to 2,000 characters, dated activity receipts, point
  changes, archive search, and JSON backup export and restore through the system file picker.
- Light appearance and Dynamic Type. The dashboard follows the sharp,
  monochrome panels of Goofy's Mac and Windows light theme.

The compact dashboard card shows day, date, clock, personal points progress
and year progress over subtle elapsed-day shading. Tap the card to open a
centered square popup with all three progress bars, including fitness toward 189 completed local workouts this
year. Its top-menu button remains independent. Fitness excludes plans, recovery
days, duplicates and other years.
The next-workout line shows its name and date. Sessions with exercises open a
centered content-sized prescription panel. Ordinary built-in plans fit the
mini, while long plans and large text can scroll. Progress, workout and water
popups have sharp edges, a close button and VoiceOver escape.
Their backdrop blocks home actions while open. Coach-led boxing and
summary-only plans remain static. Home does not expand into exercise details.
Swipe the priority surface to browse open priorities, including nested steps.
Tap it to see all tasks. Body contains workout planning, muscle recovery
and water logging. Journal and Archive are in the top menu. The bottom-right
plus opens Add and AI. The water meter sits beneath Body and above the plus.
Tap the drop to log the established 150 ml increment. Hold it for centered
Week/calendar-Month history and the established logging control, including at
the daily cap. A named accessibility action opens details without holding. Selected priority notes and actual step titles with
completion indicators share one swipeable priority surface with one All tasks action. Home fits the mini
without scrolling at default text size. Accessibility text can overflow.

Body opens as a full screen with a centered title and square Home control. Workouts opens from the anatomy header and provides Muscles access. Weight is available through its compact row even when fitness is hidden. The centered Weight popup shows trends with a labeled gold goal line, a gold Goal control for viewing and editing, and a square plus for logging. Measurement history opens in a separate scrollable centered popup. Its centered square editor keeps drafts while an inline system date wheel opens; only overflow scrolls. Weight and targets are independent of points, activity receipts, HealthKit, widgets and AI summaries. They are included in the protected local tracker and readable JSON backups. Old iPhone stores default to no measurements or target. Erasing the archive retains weight; deleting individual measurements removes them from the current tracker, while Erase all data also removes targets and internal recovery copies. External exports remain under your control.

## iOS widgets and live workouts

Goofy includes two Home Screen widgets, Your progress and Body & water.
Both offer medium and large sizes. The fitness preference changes the bars
in the app and widget without changing records. Tap a panel to open its
details. On iOS 17 and later the vertical water meter logs 150 mL directly.
Undo uses the same tracker rules. On iOS 16, open Water to log inside Goofy.

Both targets need the App Group group.com.goofy.tracker.ios. Register the
extension com.goofy.tracker.ios.widgets and provision both bundle IDs with
the same group before installing on hardware. Only a display summary is
shared. WidgetKit controls the actual refresh cadence. Lock Screen workout
activities are opt-in on iOS 16.2 and later and appear on Dynamic Island
where available. Live rest can continue away from the app. Active work
pauses when leaving, and a completed background rest waits for Resume.
Rest-end alerts are separately opt-in local notifications. There is no push service.

The weekly workout template uses the starting week of the desktop plan in
`packages/core/src/scoring/training.ts`. Players can schedule and log local
sessions. The phone does not import desktop training history or advance loads.

Ask AI uses Apple's on-device model when available on iOS 26 or later.
Local summaries and task drafts also work without the model. Saving a draft
requires confirmation. No desktop AI credentials or cloud service are used.

## Point and date behavior

The Swift implementation ports the relevant rules from `backend/main.py`
(`task_point_value`, `update_task_fields`, `change_task`, `update_ancestors`,
`reset_repeating_tasks`, `habit_payload`, `check_in_habit`, `reflection`) and
`backend/hydration.py` (`log_water` with `stop_at_best=True`).

| Action | Existing desktop rule used here |
| --- | --- |
| Complete a standalone root task | +2 points |
| Complete a step, or a task with steps | +1 point per item |
| Finish all direct steps | Parent becomes completed and earns its 1 point |
| Reopen a completed item | Refund its saved award, balance floored at zero |
| Complete/reopen a parent | Apply that state to all descendants and recompute ancestors |
| Add a step to a completed task | Recompute parent and refund its original saved award |
| Delete a task | Retain earned points, remove linked receipts and recompute surviving ancestors |
| Daily/weekly reset | Reopen due task trees without refunding earlier points |
| Build habit check-in/undo | No points; explicit desired state makes retries idempotent |
| Water tap | +150 ml, +1 point per full 1,500 ml bottle, stop at 4,500 ml |

Water uses neutral bottle numbers and offers Undo. Muscle recovery windows
are estimates. The tracker uses Gregorian dates and saves its time zone.
Weekly repeats follow ISO weeks. An earlier clock date permits reading and
export while guarding day-based writes. Started workouts can retain their
original date after midnight.

Start opens a full-screen automatic workout for structured exercises. The
foreground timer pauses on interruptions. Saved sessions reopen paused.
Timed sets are estimates until reviewed. A confirmed workout log is separate
from saving counts and does not award task points.

## Separate data and boundaries

- App identity: **com.goofy.tracker.ios**, display name **Goofy**.
- Sandbox path: `Library/Application Support/Goofy iPhone/tracker-v1.json`.
- `Core/` is a Foundation-only Swift package named **GoofyCore**, unrelated to
  Limit Break's XP, avatars or `LimitBreakCore` package.
- Schema 2 migrates the previous tracker in place. The existing root path
  now references immutable activity chunks. Export through the app to create
  a portable backup. Copying the root file alone is insufficient.
- Restore validates an iOS export before replacing the active tracker.
  Recovery copies and external exports can retain prior data. See the bundled
  privacy policy for retention and erasure.
- Desktop data, accounts, synchronization, shopping rewards and Quit habit
  automation remain outside the iPhone implementation.
- Local signing settings belong in the ignored LocalSigning.xcconfig.
  Set GOOFY_APP_TEAM for the app and DEVELOPMENT_TEAM for project defaults.
- `PrivacyInfo.xcprivacy` declares no tracking or collected data. There are no
  analytics or network clients and no UserDefaults usage in this app.

## Build and check

Use Xcode's developer directory if the system currently selects Command Line Tools:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path native/ios/Core
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project native/ios/GoofyNative.xcodeproj -scheme GoofyNative -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/goofy-ios-build build CODE_SIGNING_ALLOWED=NO
```

The original app icon uses an ink serif G and an indigo dot on ivory, matching Today.
Its source is `Tools/GenerateIcon.swift`; regenerate locally without external assets:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift native/ios/Tools/GenerateIcon.swift
```

The checked-in Xcode project is ready to open. `project.yml` records its source
configuration; regenerate **only this new project** with
`xcodegen generate --spec native/ios/project.yml` when target configuration changes.

Core tests cover nested/standalone rewards, idempotency, saved-award refunds,
deletion, daily and ISO-week repeats, water boundaries/cap/day reset, Build habit
streaks/undo, persistence, reflection limits, atomic failure and corrupt/future
file preservation. The UI test exercises actual task entry/completion,
termination/relaunch, reopening, water, habit check-in/undo and reflection/archive.

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project native/ios/GoofyNative.xcodeproj -scheme GoofyNative -destination 'platform=iOS Simulator,name=Goofy iPhone Preview' -derivedDataPath /tmp/goofy-ios-build test CODE_SIGNING_ALLOWED=NO
```

UI tests pass a fresh UUID in the DEBUG-only `-goofy-ui-testing` launch argument.
Only a UUID-named file under `Library/Caches/Goofy UI Tests/` can be selected;
the normal Application Support store is never reset or replaced by tests. A
relaunch with that test UUID checks persistence. Test flags are absent in Release.

Simulator checks do not establish physical-device accessibility, hardware
behavior, installation/upgrade recovery or App Store release readiness. The
current UI keeps all history in memory; very large archives need later paging.

## Local checkpoint — 6 December 2026

Owner: UI executor. Branch `native-platform-migration`, base `8cab2bb`.
Scope: compact home progress card, independent menu, progress detail and native
workout-prescription sheet. Existing data, point rules and signing preserved.
Exit criterion: simulator build and mini UI checks pass, with exported Workout A
home, prescription and progress screenshots. Source and local simulator proof
remain separate from device installation and release.

Verified locally: 19 core tests passed. The mini suite passed the manual,
persistence, priority, AI and workout-log workflows. Its popup/progress case
passed a focused rerun after correcting the test's query for SwiftUI's contained
accessibility node. The app source did not need a behavior change for that query.
Evidence: `/tmp/goofy-compact-final.xcresult` (three passing flows),
`/tmp/goofy-compact-popup-proof.xcresult` (popup/progress pass), and
`/tmp/goofy-compact-core.log`. Exported screenshots:
`/tmp/goofy-compact-workout-a-mini.png`,
`/tmp/goofy-compact-workout-popup-mini.png`,
`/tmp/goofy-compact-progress-mini.png`.
The final universal simulator build passed (`/tmp/goofy-compact-delivery-build.log`).
Diff checks and project lint passed. No commit, physical-device installation or
release was performed.

## Centered popup checkpoint — 6 December 2026

Owner: UI executor. Branch `native-platform-migration`, base `8cab2bb`.
Scope: sharp centered progress, workout and water popups, home water meter below
Body, and selected-priority detail. Reuse existing hydration actions and preserve
scoring, stores, signing, accessibility overflow and combined Add/AI control.
Exit criterion: mini popup/logging/action scenarios and simulator build pass,
with exported home and popup screenshots.

Final proof: four focused mini scenarios passed together with zero failures in
110.8 seconds (`/tmp/goofy-centered-verified.xcresult`). These cover water meter
placement, centered modal/background blocking, ten hydration increments and one
point, Add/AI options, nested priority swiping and all tasks, actual notes and
checked/open child steps, and centered workout/progress content. An initial
water assertion was corrected to tolerate localized digit grouping.
The universal simulator build passed (`/tmp/goofy-centered-delivery-build.log`).
Scoring and persistence source were unchanged in this iteration. Screenshots:
`/tmp/goofy-centered-priority-mini.png`, `/tmp/goofy-centered-water-mini.png`,
`/tmp/goofy-centered-progress-mini.png`, `/tmp/goofy-centered-workout-mini.png`.
The home water meter uses accessibility identifier `dashboardWaterMeter`.
The settled hydration screenshot was refreshed in a passing focused run
(`/tmp/goofy-centered-water-still.xcresult`). Diff checks and project lint pass.
Existing signing and bundle settings match the preserved pre-edit snapshot.
No source landing or release is authorized by this local proof.

## Water-rise and prescription checkpoint — 6 December 2026

Owner: UI executor. Branch `native-platform-migration`, base `8cab2bb`.
Scope: continuous blue home rise from zero to 4,500 ml across translucent cards,
44-point drop control with exclusive tap/hold actions and active bottle number,
calendar-month history, semantic progress colors, and content-sized prescription
rows. Home keeps its fixed mini layout. Prescriptions retain all source details,
with dose bold and reserve/rest secondary. Ordinary A/B plans should show all
seven exercises without scrolling. Long plans and large text retain bounded
scrolling. Scoring, persistence and signing are preserved.
Exit criterion: mini tests prove single 150 ml taps, hold without extra logging,
cap access, month bounds and last exercises, with review screenshots.

Final mini proof passed: two focused scenarios, zero failures, 126.2 seconds
(`/tmp/goofy-water-rise-verified.xcresult`). They verify exact single increments,
long-hold access without logging before and at the cap, continuous bottle-boundary
state, 31-day calendar-month bounds, all seven A/B exercises visible without a
scroll view, semantic progress content, and reaching movement 30 in a bounded
scrolling popup. Test setup was corrected to scroll the outer long-plan form
without querying a confirmation button hidden behind the keyboard.
Screenshots: `/tmp/goofy-water-rise-first150-mini.png`,
`/tmp/goofy-water-rise-1500-mini.png`, `/tmp/goofy-water-rise-3000-mini.png`,
`/tmp/goofy-water-rise-full-mini.png`, `/tmp/goofy-water-rise-month-mini.png`,
`/tmp/goofy-water-rise-workout-a-mini.png`, `/tmp/goofy-water-rise-workout-b-mini.png`,
`/tmp/goofy-water-rise-progress-mini.png`, `/tmp/goofy-water-rise-overflow-mini.png`.
The hold hint has calculated contrast 8.94:1 against the fully filled backdrop.
The FAB uses vector strokes to keep its plus visible during background updates.
Final simulator build evidence: `/tmp/goofy-water-rise-delivery-build.log`. This scope authorizes no source push or deployment.

## Workout card checkpoint — 6 December 2026

Owner: UI executor. Branch `native-platform-migration`, base `8cab2bb`.
Scope: workout popup only. Replace the two-column prescription table with sharp
rectangular exercise cards separated by 6-point gaps. Each card gives its name
full width, followed by bold dose and quieter reserve/rest cues. Text wraps
naturally at its Dynamic Type size. The existing content-fit popup and bounded
overflow fallback remain in place. Other dashboard behavior, scoring, stores,
signing and existing edits are unchanged.
Exit criterion: targeted mini test proves both seven-exercise sessions fit at
default size, their last exercises remain visible, and the 30-exercise fallback
can reach its last card. Export Workout B for review.

Targeted mini test passed: one case, zero failures, 58.7 seconds
(`/tmp/goofy-workout-cards-ui.xcresult`). Both seven-card A/B sessions have no
scroll view and their last exercise is hittable. The 30-card plan uses bounded
scrolling and its last card can be reached. Exported and visually checked:
`/tmp/goofy-workout-cards-b-mini.png` (also A and overflow alongside it).
Final universal simulator build: `/tmp/goofy-workout-cards-delivery-build.log`.
Only the workout helper, its screenshot names in the existing test, and this
checkpoint changed. No source push or deployment was performed.
This scope authorizes no source push or deployment.

## Exercise tracking checkpoint — 6 December 2026

Owner: UI executor. Branch `native-platform-migration`, base `8cab2bb`.
Scope: structured catalogue set targets, occurrence/session/exercise persistence,
set counter taps, swipe-right completion, persistent header Undo, and one deferred
Complete all review. Free-text and legacy unstructured plans get no guessed set
counts. Future sessions remain explicit previews until their scheduled local day.
No tracking action awards points, logs a workout, or marks muscles automatically.
Bulk cancellation writes nothing. Confirmation uses the existing review and
atomically saves truthful tracked counts with an idempotent workout receipt.
Exit criterion: core persistence/undo/repeat/backward-decoding/atomic-write tests,
mini relaunch/swipe/bulk cancel-confirm, and A/B fit or bounded long-plan proof.
Verified locally: all 25 core tests passed (`/tmp/goofy-set-core.log`). Six focused
tracking tests cover durable Undo order, occurrence/session isolation, future
rejection, pure bulk drafts, atomic/idempotent receipts, failed-write rollback,
free-text no inference and old planned canonical A snapshots. Exact legacy A/B
session IDs recover targets only for matching exercise IDs and full prescriptions.
Custom IDs or modified prescriptions are never inferred.

Mini fit/overflow case passed 62.0 seconds in `/tmp/goofy-sets-ui.xcresult`.
The relaunch/swipe/Undo/bulk-cancel/confirmation/receipt case passed 49.7 seconds
in `/tmp/goofy-sets-tracking-verified.xcresult`. An initial test cleanup lost the
Archive's old Done target during navigation; the persistence check now relaunches
directly from the receipt screen. Both focused cases have passing proof. Counts
stay local and tracking itself leaves points, muscles and workout logs unchanged.
The bulk action commits only at explicit confirmation, with no duplicate receipt.

Selectors: `workoutSets-<exerciseID>`, `workoutExercise-<exerciseID>`,
`undoWorkoutExercise`, `completeAllWorkout`, existing `confirmWorkoutLog`.
Screenshots: `/tmp/goofy-sets-b-mini.png`, `/tmp/goofy-sets-swipe-mini.png`.
Final build evidence: `/tmp/goofy-sets-delivery-build.log`.
No push, deployment or signing changes were performed.

## Pending-exercise presentation checkpoint — 6 December 2026

Owner: UI executor. Branch `native-platform-migration`, base `8cab2bb`.
Scope: workout cards use system semibold names, regular monospaced counts/reps
and quiet cues. Completed cards leave the pending list immediately after a swipe
or final set tap. Filtering preserves catalogue order, so Undo restores the
original position. The footer still counts all exercises and offers explicit
review. All-complete state retains Undo and logging access without auto logging.
No core, scoring or persistence changes are part of this refinement.
Exit criterion: mini proof of both triggers, relaunch, original-order Undo,
all-complete state, explicit confirmation and A/B fit.

Final mini proof passed together: two cases, zero failures, 132.7 seconds
(`/tmp/goofy-pending-ui.xcresult`). Both A/B sessions still fit without scrolling;
the 30-card fallback reaches its last card. Tracking proof checks swipe and last
set removal, persistence of the hidden state after relaunch, Undo restoring the
original relative position, all-complete Undo/review access, no automatic log,
and the existing explicit confirmation/receipt workflow.
Screenshots: `/tmp/goofy-pending-b-mini.png`, `/tmp/goofy-pending-hidden-mini.png`,
`/tmp/goofy-pending-complete-mini.png`. Final universal simulator build evidence:
`/tmp/goofy-pending-delivery-build.log`. Only dashboard presentation, relevant UI
tests and this checkpoint changed.
No push or deployment is authorized.

## Name/count row checkpoint — 6 December 2026

Owner: UI executor. Branch `native-platform-migration`, base `8cab2bb`.
Scope: workout rows show only the system semibold exercise name and regular
monospaced sets remaining. Rows center their content vertically with 12-point
horizontal and 8-point vertical padding, retaining 44-point counter targets.
No reps, reserve/rest, custom prescription or repeated per-row instruction is
rendered. Unspecified targets show an accessible dash without guessing counts.
Underlying prescriptions, counters, custom swipe action, Undo, persistence,
review and logging are unchanged. Start-button work belongs to the parent.
Exit criterion: mini checks absence, A/B fit, custom swipe/Undo, 30-row fallback,
tracking persistence and completion/review regression.

Final targeted mini proof passed together: two cases, zero failures, 129.7 seconds
(`/tmp/goofy-name-count-ui.xcresult`). Checks prove removed details are absent,
A/B seven-row fit, 44-point targets, unknown custom counts without inference,
custom swipe/Undo and 30-row scrolling, plus relaunch, completion removal,
original-order Undo, all-complete state, bulk cancel/confirmation and receipts.
Exported/inspected: `/tmp/goofy-name-count-b-mini.png`,
`/tmp/goofy-name-count-custom-mini.png`. Final universal simulator build evidence:
`/tmp/goofy-name-count-delivery-build.log`. Only workout row presentation,
relevant UI tests and this checkpoint changed. No Start button was added.
No other application changes, push or deployment are authorized.

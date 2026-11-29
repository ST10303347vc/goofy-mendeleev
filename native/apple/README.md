# Native Apple development preview

`iOS/LimitBreakNative.xcodeproj` contains an iPhone SwiftUI application target
(iOS 16+), using the adjacent `LimitBreakCore` Swift package. Open the project in
Xcode 15 or later, choose the `LimitBreakNative` scheme and an iPhone simulator,
and run. A physical device requires selecting your development team in Signing
& Capabilities. No team, credentials, or distribution provisioning is checked in.

The development bundle ID is **com.limitbreak.nativepreview**. It deliberately
installs separately from the existing Tasks and Challenge identities. This is an
offline development app, not a replacement release or feature-parity claim.

## Implemented

- Create and edit tasks with a title and difficulty 1–10, list pending/completed
  tasks, complete once, reopen (reversing the award), and delete open tasks.
  Native controls support Dynamic Type, system colors,
  VoiceOver labels, and text status in addition to the completion icon.
- Mobile `calcXpFromDifficulty` base task reward: `5 + clamp(difficulty, 1, 10) * 8`.
  The existing Tasks app's general tasks distribute rounded shares across four
  pillars; pillar/global XP, level progression, chapters, and achievements are
  **not** implemented here. The preview explicitly reports local task XP only.
- One versioned JSON snapshot stores tasks, immutable reward, completion timestamp,
  and awarded XP. A main-actor single writer serializes operations. Atomic file
  replacement commits completion and reward together; memory updates after a
  successful write. Repeated completion is a no-op after restart as well.
- The app sandbox's Application Support/LimitBreakNativePreview/tasks-v1.json is
  independent of the existing SQLite databases. Unknown schema versions and
  corrupt files block edits and remain untouched; retry is available. There is
  no automatic reset, import, cloud synchronization, or multi-process writer.

Task dates are absolute Foundation `Date` instants, displayed in the device's locale
and time zone. Tasks have no daily reset or recurrence.
No existing bundle identifier, SQLite file, or existing application is changed.
No app icons, store packaging, or release migration are supplied yet.

## Workouts and Challenge

The Workouts tab creates and edits exercise routines with sets and reps. Active
sessions save progress after each set and resume after restart; completed sessions
retain their original routine in a history. The separate `workouts-v1.json`
does not import the original mobile data. Guided rest timers, workout XP, and
the original exercise library have not been ported.

The Challenge tab starts a 15-day UTC challenge with the four existing core
quests, their rewards and the mobile avatar level thresholds. Each daily quest
can be completed once and history survives restarts in `challenge-v1.json`.
This is separate from task and habit XP; the original challenge's reading,
skill trees, global/pillar progression, existing data import and reset are not
implemented. Days and cutoff use UTC consistently, which may differ from the
original's local calendar behavior around time zones and daylight saving.

## Verification on macOS

From the repository root:

```sh
swift test --package-path native/apple
xcodebuild -project native/apple/iOS/LimitBreakNative.xcodeproj \
  -scheme LimitBreakNative -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

Package tests cover XP fixtures, creation/restart, repeated completion, validation,
write failures (including completion rollback), and preservation of unsupported
or corrupt files. The package tests and simulator build passed on the macOS
GitHub runner. Simulator interaction, signing, device accessibility, and UI
integration remain unverified.

Before accepting this slice on a Mac, run the commands above and verify:

1. Blank title cannot be saved; difficulty 1, 5, 10 previews 13, 45, 85 XP.
2. Create two tasks offline; relaunch and confirm both remain.
3. Complete a task; its reward appears exactly once, and its status and XP survive
   terminating and relaunching the app. The completed row has no completion button.
4. Exercise VoiceOver, maximum accessibility text size, dark mode, landscape,
   and a small iPhone screen. Verify every task title and action stays reachable.
5. With a copy of simulator app data, introduce invalid JSON or schema version 99;
   verify the load error, disabled Add action, and unchanged file after Retry.

Existing mobile source reviewed: `apps/limit-break/apps/mobile/stores/useStore.ts`
(`addCustomTask`, `completeCustomTask`) and shared `calcXpFromDifficulty`.
Backup/import/rollback testing against representative existing databases and the
remaining mobile features are required before replacing either shipped app.

## Daily habit slice

The Habits tab supports creating and listing daily habits and checking in once
per UTC day. Blank titles are rejected, difficulty is clamped to 1–10, consecutive
UTC days increase the streak, and a missed day resets the next check-in to day 1.
Each check-in awards `floor(baseXP * (1 + (streak - 1) * 0.35))`. This is the
existing mobile implementation's **uncapped linear multiplier**; its source
comment describing an exponential bonus capped at 2.5x does not match its code.
No cap is introduced here. `native/fixtures/mobile-habit-xp.csv` is also checked
by the Swift tests.

Habits use the separate versioned `habits-v1.json` in the same preview-only
Application Support directory. Existing `tasks-v1.json` bytes/schema are preserved.
Each habit's append-only check-in ledger records the UTC day, timestamp, streak,
and earned XP together in one atomic save. Repeated taps/relaunches do not award
twice; failed saves do not update memory. Snapshot loading validates unique habit
IDs and strictly increasing days, streaks, and reward values. Unsupported versions,
corrupt JSON, and invalid rewards block habit edits without resetting files; the
Tasks tab remains independently usable.

Intentional differences and limits:

- The original mobile app computes today's key in UTC but computes yesterday by
  subtracting a day in the device's local calendar before converting to UTC.
  This preview consistently uses Gregorian UTC days, including across DST changes.
- A check-in dated before the most recent recorded UTC day is rejected with a
  device-clock message. This prevents replay/backdating after a clock rollback;
  the mobile app only checks equality with its last date. Device time remains
  trusted; this is not protection against deliberately changing the clock forward.
- Earned habit XP is local preview accounting. General-pillar rounding, pillar
  assignment, global levels, achievements, failing/skipping a habit, editing,
  deleting, reminders, import, and synchronization remain unimplemented.
- The screen refreshes day-based actions every 30 seconds while open and when
  foregrounded; actual check-in validation always uses the current instant.

Additional authored tests cover UTC midnight, offset dates, consecutive days across
the European spring DST change, missed days, repeated check-ins after restart,
clock rollback, completion/create write failures, preservation of existing tasks,
and invalid-reward/unknown-schema/corrupt-file rejection. They require the Mac CI
toolchain to execute; none were run on Windows.

On a Mac, also verify habit creation/check-in offline, a single reward after
relaunch and repeated taps, the UTC day-reset explanation, next-day check-in,
missed-day reset, clock rollback feedback, and independent task access when the
habit file is corrupt. Exercise VoiceOver, large text, dark mode and landscape in
both tabs and creation sheets before accepting the slice.

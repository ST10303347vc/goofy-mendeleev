# Goofy for iPhone — first native slice

A standalone SwiftUI iOS 16+ app for the Goofy desktop tracker's manual workflow.
Open `GoofyNative.xcodeproj`, select **GoofyNative**, choose an iPhone simulator
or your signed device, and Run. The shared scheme deliberately runs **without
attaching the debugger** (`PosixSpawn`, empty debugger identifier). Device
installation needs your signing team. No deployment or release is configured.

The app supports:

- Tasks and arbitrarily nested steps, notes, priority, daily/weekly repeat,
  completion, reopening, editing and confirmed deletion.
- Manual Build habit check-ins, undo, local-calendar streaks and deletion.
- Manual 150 ml water logging with the desktop's bottle/tier point boundaries.
- A daily reflection up to 2,000 characters, dated activity receipts, point
  changes, archive search, and JSON backup export through the system file picker.
- System light/dark appearance and Dynamic Type. The paper, ink and indigo
  palette follows `frontend/styles.css`.

Today shows open priorities (or the next open tasks), water and Build habits.
Tasks organizes the full list and its steps. Archive retains dated actions even
when tasks or habits are deleted. This version starts empty: no example records
or fabricated progress are inserted.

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
| Delete a task | Retain earned points and history; recompute surviving ancestors |
| Daily/weekly reset | Reopen due task trees without refunding earlier points |
| Build habit check-in/undo | No points; explicit desired state makes retries idempotent |
| Water tap | +150 ml, +1 point per full 1,500 ml bottle, stop at 4,500 ml |

Water uses the desktop labels **Minimum**, **Better**, **Best** for its three
tracker tiers. These describe the existing point system. There is no automatic
water sensing, prompting, health integration or prescribed intake plan.

Days use the device's local calendar and time zone. Weekly repeats follow ISO
weeks (Monday boundary, including ISO week-year transitions). Foregrounding and
a 30-second active timer refresh day-based state; every mutation refreshes inside
its own transaction too. A clock date before the last saved day blocks changes
until the clock is corrected. Reflection editing checks the day again before
saving across midnight. Repeat resets and manually completed cycles remain
visible in Archive.

## Separate data and boundaries

- App identity: **com.goofy.tracker.ios**, display name **Goofy**.
- Sandbox path: `Library/Application Support/Goofy iPhone/tracker-v1.json`.
- `Core/` is a Foundation-only Swift package named **GoofyCore**, unrelated to
  Limit Break's XP, avatars or `LimitBreakCore` package.
- Schema version 1, UUID item identities, atomically written JSON. Rewards and
  activity receipts commit with the mutation. A failed write leaves the in-memory
  state unchanged. Corrupt or unknown-version files are preserved and the UI
  offers Retry rather than silently replacing data.
- No database imports, data migration, accounts, server, synchronization,
  networking, background desktop monitoring, race scoring, shopping rewards,
  workout/training counts, Quit habit automation or exponential quit rewards.
  Desktop title-triggered workout counting is outside this slice.
- The backup is a versioned iPhone snapshot. Restore/import and cross-platform
  contracts/migrations must be designed and tested before connecting stores.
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

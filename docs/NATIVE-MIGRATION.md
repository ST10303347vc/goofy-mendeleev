# Native application migration

## Goal and platform choices

Build one product in one repository, with platform-specific applications:

| Device | Planned implementation | Status |
| --- | --- | --- |
| iPhone | Swift, SwiftUI, shared Swift domain package | Offline task and habit preview; simulator build passes, device testing pending |
| Mac | Swift, SwiftUI and AppKit for Mac-specific integration | Task, habit and water preview using the existing backend; build passes, UI testing pending |
| Android | Kotlin, Jetpack Compose | Offline task and habit preview; device checks still required |
| Windows | C# and a native desktop UI | WPF task, habit and water preview using the existing backend; build and backend smoke checks pass |

WinUI 3 is the preferred Windows direction; check its packaging and deployment
requirements against the existing installer before committing to it. The current
working checkout also contains an unfinished C#/WebView2 Windows shell that is
not in this branch. Inventory that work before making a Windows implementation
choice. Windows and Mac should have separate app targets and system integrations;
Apple devices can share Swift domain code and suitable views.

`native/apple/`, `native/android/`, `native/macos/`, and `native/windows/`
contain the native previews; their READMEs explain setup and limitations.
`native/fixtures/` has shared behavior examples. These previews are not complete
applications. Keep the existing apps runnable until their replacements pass the
release gates below.

The mobile previews use separate local stores, and do not read the original
mobile SQLite databases or implement full pillar/global XP. The Windows preview
uses a separate database with the established desktop backend. The Mac prototype
connects to a desktop server started separately and can change that server's
database; use a test database during evaluation. Neither desktop prototype
implements the full desktop interface or a packaged release.

## Scope inventory

The existing mobile source has two modes, each with its own iOS bundle ID:
Tasks (`com.limitbreak.tasks`) and Challenge (`com.limitbreak.challenge`).
Tasks includes onboarding, sensei selection, pillars, tasks and chapters,
habits, progression, timers, workouts, and history. Challenge includes daily
activities, a 15-day progression, reading, avatar levels, and skill trees.
The `app` target currently renders a Hello World placeholder; it is not a
finished separate workout application. Decide whether to combine the two
shipped identities before changing bundle identifiers or transferring data.

Desktop covers tasks, habits, races, hydration and training, with Mac and Windows
integration. The original working checkout contains substantial uncommitted and
untracked desktop work and a locally modified mobile reference. This branch is
based on committed desktop code plus the GitHub mobile repository; audit the
original checkout before treating this inventory as complete.

## Order of work

1. Inventory shipped screens and behaviors, data in use, platform versions,
   package identities, and current tests. Resolve differences between the
   original working checkout and this branch without overwriting either.
2. Specify versioned cross-platform models and examples, distinguishing desktop
   race points from mobile task XP. Define calendar/time zone behavior and
   offline completion semantics. Share test fixtures, not a common UI runtime.
3. Implement one end-to-end offline task slice in the prioritized native app:
   list, create, complete, restart persistence, accessibility, and reward
   correctness. Use transactional, idempotent completion and verify behavior
   against the current app. Add native platform UI and integration tests.
4. Port features in thin, testable slices: onboarding, habits, task chapters,
   workouts and timers, challenge content, and desktop-specific functionality.
   Record intentional behavior changes rather than silently changing rewards.
5. Design explicit, versioned import/restore paths for **copies** of the existing
   `limitbreak.db` and `tracker.db`; preserve IDs, dates, JSON fields and earned
   values. Test backups, upgrades, rollback, interrupted imports and real
   representative databases before writing to user data. Mobile Tasks and
   Challenge have distinct app identities and potentially distinct containers.
6. Design sync separately after agreeing on authentication, service ownership,
   offline edits, conflict resolution and deletion handling. Existing mobile
   `sync_queue` is scaffolding; it does not establish working synchronization.
7. Package, test on real devices, and release incrementally. Remove React Native
   only after both mobile modes reach agreed parity, migration is verified, and
   recovery and release paths have been tested. Remove unused web/Python layers
   only after their desktop functionality has native replacements.

## First implemented behavior

`TaskXP.reward` ports the current mobile `calcXpFromDifficulty` rule for integer
difficulty values. The shared CSV covers clamping and normal values and is
checked against the original TypeScript implementation and Kotlin implementation.
It does not change existing data or connect the apps. Other mobile scoring,
chapter rewards, streaks and desktop points are separate and not ported yet.

From the repository root after `npm run mobile:install`:

```sh
node native/verify-existing-xp.cjs
swift test --package-path native/apple
kotlinc native/android/core/src/main/kotlin/com/limitbreak/core/TaskXP.kt native/android/core/src/test/kotlin/com/limitbreak/core/TaskXPFixtureCheck.kt -include-runtime -d task-xp-check.jar
java -jar task-xp-check.jar native/fixtures/mobile-task-xp.csv
```

Swift tests require a Swift toolchain. Building and testing SwiftUI/AppKit apps
and iOS simulators requires macOS and Xcode; signing requires Apple credentials.
The portable Kotlin check does not validate an Android app or emulator.

## Release gates

- Existing user data has a verified backup and a tested, repeatable import path.
- Required features, accessibility and offline behavior work on actual devices.
- App identities, installation/upgrade paths and platform-specific permissions
  are resolved for each target.
- A clean installation, upgrade, restart, recovery and rollback have been tested.
- No implementation assumes local databases automatically sync between devices.

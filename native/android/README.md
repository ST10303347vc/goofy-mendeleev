# Native Android preview

This is an Android application written in Kotlin with Jetpack Compose, independent
of the Expo application. Open this directory in Android Studio. It implements one
offline task and daily habit slices: create entries, choose integer difficulty
1–10, complete a task or check in a habit, and retain earned XP across process
restarts. Habits can belong to Physical, Mental, Wealth or Vitality.

The preview installs as `com.limitbreak.nativeapp.preview` with the launcher label
**Limit Break Native**. It uses a new private `native-tasks-v1.db` SQLite database.
It neither reads nor imports any existing app database. Uninstalling the preview
or clearing its storage deletes its tasks. Backup is disabled for this preview.
There is no sync or full feature parity, and the production package identity is
still an explicit migration decision.

## Build and run

Requirements: Android SDK platform 35, build tools 34.0.0 (AGP default), JDK 17 or
21, and network access for initial dependency downloads. Gradle 8.9 is pinned by
the checked-in wrapper and distribution SHA-256; AGP is 8.7.3 and Kotlin is 2.0.21.
Use an emulator/device running Android 8.0 (API 26) or later. The Android Studio
embedded JDK 21 also works; do not use the machine's JDK 25 with this Gradle.
Configure `ANDROID_HOME` or a local, ignored `local.properties` with `sdk.dir`.

From `native/android` on Windows:

```powershell
$env:JAVA_HOME = 'C:/Program Files/Android/Android Studio/jbr'
$env:ANDROID_HOME = "$env:LOCALAPPDATA/Android/Sdk"
./gradlew.bat :app:assembleDebug :app:testDebugUnitTest :core:test
./gradlew.bat :app:installDebug
# Requires a connected device or running emulator:
./gradlew.bat :app:connectedDebugAndroidTest
```

On macOS/Linux, set the corresponding SDK/JDK paths and use `sh ./gradlew`.
The debug APK is `app/build/outputs/apk/debug/app-debug.apk`.

## Behavior and verification

Tasks use UUIDs and UTC epoch milliseconds. XP uses the existing mobile
`TaskXP.reward`: `5 + clamp(difficulty, 1, 10) * 8`. Completion timestamp and earned
XP are written together in one SQLite transaction, conditional on the task still
being open. Repeated completion does not grant XP again. Total XP is the sum of
stored earned XP rather than a second independently updated counter. Existing
desktop scoring, chapter rewards, pillar progression and Challenge mode are outside
this slice. Preview XP is a ledger sum and does not include general-pillar rounding.

Habit base XP uses TaskXP. Check-in XP follows the mobile Tasks implementation:
`floor(baseXp * (1 + (streak - 1) * 0.35))`, without a cap. Consecutive UTC calendar
days extend the streak; a missed day resets the next check-in to day one. The
current mobile implementation computes today from UTC but yesterday via a local
date adjustment; this preview consistently uses UTC for both, correcting its DST
edge inconsistency. Backdated check-ins after a device clock rollback are rejected.
The habit/day unique key, earned XP ledger and streak update share one transaction.
Schema version 2 adds habit tables without discarding version 1 preview tasks;
this is not an import path for existing Expo or desktop data. Habit deletion and
failure actions are not implemented yet.

Validated on this Windows checkout with the Android Studio JDK 21: debug APK and
instrumentation APK assembly, nine Robolectric tests (six database and three
ViewModel save/refresh regressions), three core tests
(including both shared CSVs), and Android lint passed. Lint reported zero errors
and eleven warnings, primarily dependency updates plus a missing custom launcher
icon for this preview. Device UI tests are compiled but were not executed because
no emulator or device was connected; actual device accessibility and restart
verification remain release gates.

Robolectric tests cover validation, all difficulties, reopen persistence, missing
tasks, repeated completion, habit streaks/gaps and preview schema upgrade. Core
tests consume the shared task and habit XP CSVs. The Compose
device test covers title validation and the native create/complete controls.
Before release, also verify TalkBack, large fonts, rotation and process death,
offline use, and clean installation on actual Android devices. No existing user
data migration or release signing has been implemented.

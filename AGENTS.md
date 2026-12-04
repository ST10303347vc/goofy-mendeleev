# Working on the combined apps

Read `docs/UNIFIED-APPS.md` for component paths and commands.
Read `docs/NATIVE-MIGRATION.md` for the requested Swift, Kotlin and native Windows migration.

- Desktop and mobile are part of one product, but currently have independent data stores.
- `native/apple/` contains the unified native Swift/SwiftUI iOS application (`LimitBreakNative.xcodeproj` + `LimitBreakCore` Swift package); `macos/*.swift` belongs to the Mac desktop shell, and `native/android/`, `native/macos/`, `native/windows/` hold separate per-platform native checkouts.
- Legacy React Native/Expo mobile and web source lives in `apps/limit-break/`, including its own npm workspace and lockfile.
- Preserve desktop launcher, packaging, and resource paths when reorganizing files.
- Do not replace established scoring or migrate user data as a side effect of moving code.
- Add cross-platform contracts and explicit migrations before implementing synchronization.
- Local `ios/animeworkout-reference/` copies are reference material, not the canonical mobile app.
- Preserve unrelated local edits. Never copy local databases, credentials, caches, or device state into commits.

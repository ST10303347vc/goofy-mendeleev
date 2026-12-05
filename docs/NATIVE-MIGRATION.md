# Goofy native migration

## Product boundary

This repository implements Goofy Mendeleev. Its iPhone application is in `native/ios/`, with the Swift domain package in `native/ios/Core/`. Existing desktop implementations remain in `backend/`, `frontend/`, `macos/` and `scripts/windows-desktop.py`. `native/macos/` and `native/windows/` are separate desktop prototypes.

Limit Break's Swift iPhone application, Android preview, Expo workspace and mobile progression fixtures belong to the separate [animeworkout repository](https://github.com/ST10303347vc/animeworkout). Moving their source does not change installed app identities, transfer databases or establish shared progression.

## Goofy implementation boundary

The native iPhone slice follows Goofy's established task, nested-step, notes, priority, repeat, habit and hydration behavior. Preserve authentic Goofy points. Build habits do not acquire Limit Break XP. Hydration taps remain 150 mL and desktop hydration tiers remain the reference. Consult `native/ios/README.md` for the implemented subset and limitations.

The iPhone app uses its own local store. Desktop and iPhone are not synchronized, and neither uses Limit Break's store. Existing desktop launchers, resources and packaging must remain runnable. Do not replace desktop behavior, adopt another product's scores or migrate user data while moving code.

## Checks

From this repository root:

```sh
npm ci
npm run build
swift test --package-path native/ios/Core
xcodebuild -project native/ios/GoofyNative.xcodeproj \
  -scheme GoofyNative -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
swift test --package-path native/macos
```

The existing Windows check builds `native/windows/App/LimitBreak.Windows.csproj` and runs `native/windows/SmokeTests/SmokeTests.csproj`; those established prototype filenames remain unchanged. A successful compile or simulator build is local proof, not device acceptance or a production release.

## Before import, sync or release

1. Define Goofy cross-platform IDs, dates, points, repeat and offline semantics. Keep the separate Limit Break contracts separate.
2. Specify explicit, versioned import and restore paths using copies of existing data. Preserve IDs, dates, notes and earned values.
3. Verify backup, upgrades, rollback, interrupted imports, restart and recovery on representative data before writing to user stores.
4. Design source of truth, authentication, retries, conflict handling and deletion explicitly before synchronization.
5. Verify supported devices, accessibility, offline behavior, app identity, installation and upgrade paths.

Only the existing scheduled release system may deploy. Native check workflows build and test only; they do not authorize deployment or a manual release.

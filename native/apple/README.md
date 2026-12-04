# Limit Break Native iOS (Swift / SwiftUI)

`iOS/LimitBreakNative.xcodeproj` is the unified native iPhone application (iOS 16+) backed by the local `LimitBreakCore` Swift package. It combines both the **15-Day Challenge** and **Full 4-Pillar Limit Break** experiences into a single Swift/SwiftUI app.

## Architecture

- **`Sources/LimitBreakCore/`**: Pure Swift domain, progression math, catalog data, Atomic Habits chapter repository (`Bundle.module` resource `chapterTexts.json`), atomic JSON snapshot persistence (`limitbreak-state-v2.json`), and read-only legacy `SQLite3` importer (`LegacySQLiteImporter`) alongside the preserved `Offline*` fixture stores.
- **`Tests/LimitBreakCoreTests/`**: XCTest suites covering XP/leveling/aura parity, store persistence/rollback, Atomic Habits resource loading, and legacy SQLite import.
- **`iOS/`**: Native SwiftUI views (`OnboardingViews`, `HubAndProfileViews`, `PillarScreensView`, `WorkoutViews`, `ChallengeViews`, `ComponentsView`), haptics, and `Assets.xcassets` (app icon, 17 evolution avatars, and wallpapers).

## Running & Testing on Your MacBook

1. Pull the latest `native-platform-migration` branch:
   ```sh
   git pull origin native-platform-migration
   ```
2. Run the Swift domain & importer unit tests:
   ```sh
   swift test --package-path native/apple
   ```
3. Build the iOS Simulator target from the command line:
   ```sh
   xcodebuild -project native/apple/iOS/LimitBreakNative.xcodeproj \
     -scheme LimitBreakNative -sdk iphonesimulator \
     -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
   ```
4. Open `native/apple/iOS/LimitBreakNative.xcodeproj` in Xcode 15 or later:
   - Choose the `LimitBreakNative` scheme and an iPhone Simulator (or your physical iPhone).
   - For a physical iPhone, select your Apple Development Team under **Signing & Capabilities**.
   - Press **Run (Cmd + R)**.

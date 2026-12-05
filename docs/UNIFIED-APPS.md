# Goofy platform guide

Goofy Mendeleev and Limit Break are separate products and repositories. This guide retains its existing filename so links from older work records remain usable.

| Component | Location | Technology |
| --- | --- | --- |
| Goofy backend and data | `backend/` | Python and SQLite |
| Goofy dashboard | `frontend/` | HTML, CSS and JavaScript |
| Established Mac desktop shell | `macos/` | Swift |
| Established Windows desktop shell | `scripts/windows-desktop.py` | Python and Edge |
| Goofy iPhone app | `native/ios/` | Swift and SwiftUI |
| Goofy iPhone domain and tests | `native/ios/Core/` | Swift package |
| Native Mac prototype | `native/macos/` | Swift and AppKit |
| Native Windows prototype | `native/windows/` | C# and WPF |

## Desktop commands

Run from the Goofy repository root. Install frontend dependencies with `npm ci` and build with `npm run build`. Existing `run.sh`, `run.ps1`, CLI, packaging and installation paths remain unchanged. See the root README for desktop use and data locations.

## iPhone commands

```sh
swift test --package-path native/ios/Core
xcodebuild -project native/ios/GoofyNative.xcodeproj \
  -scheme GoofyNative -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

Open `native/ios/GoofyNative.xcodeproj` in Xcode for simulator or device development. Simulator builds do not establish device, signing or submission readiness. See `native/ios/README.md` for the implemented slice and current limits.

## Separate Limit Break development

The [animeworkout repository](https://github.com/ST10303347vc/animeworkout) owns Limit Break. From that repository's root, its Expo workspace uses `apps/mobile/`, `apps/web/` and `packages/core/`; native implementations use `native/apple/` and `native/android/`. Its root README documents installation and checks. Goofy has no npm launch aliases into that separate checkout.

The earlier combined repository imported the mobile project's history into a subtree (original import records remain in Git). That consolidation is no longer the development layout. Do not substitute local `ios/animeworkout-reference/` copies for either canonical application.

## Data boundary

Code separation does not import, reset or synchronize data. Goofy desktop, Goofy iPhone and Limit Break stores remain independent. Preserve Goofy points and Limit Break XP as different contracts. Do not point iPhone code at a desktop localhost URL or assume the independent SQLite/JSON stores synchronize. See [native migration](NATIVE-MIGRATION.md) for verification gates.

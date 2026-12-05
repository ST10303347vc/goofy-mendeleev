# Goofy platform guide

Goofy Mendeleev and Limit Break are separate products and repositories. This guide retains its existing filename so links from older work records remain usable.

| Component | Location | Technology |
| --- | --- | --- |
| Goofy backend and data (legacy Python) | `backend/` | Python and SQLite |
| Goofy dashboard (legacy frontend) | `frontend/` | HTML, CSS and JavaScript |
| Goofy Prod API and packages | `apps/api/`, `packages/*` | TypeScript, Fastify and PGlite/Postgres |
| Goofy Prod dashboard (muscle atlas, Health Journal, themes, planner, race) | `apps/web-legacy/` | HTML, CSS and Vue |
| Established Mac desktop shell | `macos/` | Swift (v2.0 hosts `apps/api` + `apps/web-legacy`) |
| Established Windows desktop shell | `scripts/windows-desktop.py` | Python and Edge |
| Prod Windows launcher & Rust supervisor | `run-local.ps1`, `apps/desktop/` | PowerShell and Rust |
| Goofy iPhone app | `native/ios/` | Swift and SwiftUI |
| Goofy iPhone domain and tests | `native/ios/Core/` | Swift package |
| Native Mac prototype | `native/macos/` | Swift and AppKit |
| Native Windows prototype | `native/windows/` | C# and WPF |

## Desktop commands

Run from the Goofy repository root. Install dependencies with `npm ci` and build both the legacy frontend assets and TypeScript Prod workspaces with `npm run build` (`npm run build:prod` builds `@goofy/*` only).

- Mac app: `./install-mac.sh` builds and installs `Goofy Mendeleev.app` (v2.0) into `~/Applications` (`./install-mac.sh --build-only` builds `.build/restored/Goofy Mendeleev.app`).
- Mac Prod browser launcher: `./run-local.sh` (supports `--port <N>`, `--import-legacy`, `--no-browser`), matching `.\run-local.ps1` on Windows.
- Legacy SQLite import: `npm run import:legacy` reads a verified copy of `~/Library/Application Support/Goofy Mendeleev/tracker.db` into `~/Library/Application Support/Goofy Mendeleev Prod/pgdata` without modifying the original SQLite file.
- Existing `run.sh`, `run.ps1`, `./goofy` CLI, packaging and installation paths remain preserved. See the root README for desktop use and data locations.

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

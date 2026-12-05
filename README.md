# Goofy Mendeleev

This repository contains the Goofy Mendeleev tracker for desktop and its separate native iPhone implementation. See [the platform guide](docs/UNIFIED-APPS.md) for paths, commands and data boundaries.

## Repository & Platform Checkouts

- `backend/`, `frontend/`, `macos/` and `scripts/windows-desktop.py` retain the desktop tracker, launchers and packaging.
- `apps/api/`, `apps/web-legacy/`, `apps/desktop/`, and `packages/*` hold the unified Goofy Mendeleev Prod platform (TypeScript/Fastify/PGlite API, bilateral SVG front & back muscle atlas, full Health Journal, 4 themes, Task Planner, Race tracker, Archive Progress, AI Assistant, and Data Settings).
- `native/ios/` contains the Goofy Swift/SwiftUI iPhone app (`GoofyNative.xcodeproj`, scheme `GoofyNative`) and its independent domain package in `Core/`.
- `native/macos/` and `native/windows/` contain the existing desktop native prototypes.
- Limit Break is maintained in the separate [animeworkout repository](https://github.com/ST10303347vc/animeworkout). Its Expo workspace, Swift iPhone app, Android preview and mobile XP fixtures live there. It has independent identities, progression and stores.

A sibling checkout can be used for development, but no Goofy build or launcher depends on it. See [the native migration guide](docs/NATIVE-MIGRATION.md) before implementing imports or synchronization.

Goofy Mendeleev is a personal tracker for tasks, workouts, habits, hydration, and progress through the year.

Open **Goofy Mendeleev** from Spotlight or from your home Applications folder. Use the green window control to enter macOS full screen. The date opens Habits, the clock opens Archive (including Settings and Race history), Today's Plan opens the Health Journal (with the bilateral SVG front & back muscle map, Guided Lift, Bodyweight, Quit goals, Analytics, Voice Briefing, and Set Voice Entry), and tapping the water column advances its fill. The app works offline after setup.

Choose **Theme → Classic White**, **Soft Warm**, **Dark**, or **Cyberpunk** in the Mac menu bar (or inside Settings). Your choice is saved and applies to the dashboard, Archive, dialogs, and locked clock. Use the **×** or **Esc** to close Archive or a dialog.

Choose **View → Lock Display** or press **⇧⌘L** to open the locked clock. The elapsed year fills the background, and Your Progress sits below the clock. Click the locked clock or press **⇧⌘L** again to authenticate with macOS. The app remembers the locked state if you quit while locked.

Click the date for **Build** habit check-ins or **Quit** habit lapses. Click **Year Progress** for a daily reflection. **View → Performance** samples system CPU and shows whether the dashboard server is running, with a shortcut to Activity Monitor.

Click **Your Progress** to review your training sessions, Build habit check-ins, and days with water logged. Each review covers Monday through Sunday. Save what you want to carry into next week, or use the arrows to revisit earlier reviews.

Each water tap logs 150 mL. Ten taps fill a 1.5 L bottle. The column shows the personal tiers at one, two, and three bottles, and saves partial progress across launches.

**Today's Plan** keeps boxing fitness on Monday, technique on Wednesday, and sparring on Friday. Tuesday and Saturday are full-body muscle-gain sessions with legs first. Thursday adds a short optional leg session; walk or rest instead if your legs feel heavy before sparring. Sunday is recovery. At full volume, the plan gives you 10 quad, 8 hamstring, and 7 calf work sets per week. Start at the lower volume in the session notes and build up as recovery allows. Log your weights and reps and add weight once all sets reach the top of the rep range with good form and about two reps left. Morning salt water and creatine count as reminders.

**Light daily movement** is optional. Easy bodyweight squats are one option if you want more frequent leg practice. Keep them easy; the lifting sessions supply the muscle-building work. Level 2 starts after five logged days on this routine and level 3 after ten, with the new level appearing on the next movement day. Boxing days offer the starter effort at every level.

A Quit habit credits finished clean calendar days. The first three weeks pay 1–7, 2–8, and 4–10 points per day. The starting value doubles each week and rises by one each day within the week. Logging a lapse earns zero for that day and starts a new streak tomorrow.

Use `./goofy tasks add "Take a lunch walk"`, `./goofy tasks list`, or `./goofy tasks done 7` from this checkout. The CLI uses the app’s database while the window is open, locked, or closed. Add `--repeat daily`, `--repeat weekly`, `--priority`, or `--notes "…"` to a new task. To capture a task through the local Codex chat, just ask it to add the task to Goofy Mendeleev.

To rebuild and install the macOS app (v2.0) from this checkout, run `./install-mac.sh`. The build uses Node.js 22 or later with npm and the Xcode Command Line Tools. Use `GOOFY_NODE=/path/to/node ./install-mac.sh` to select Node.js. `./install-mac.sh --build-only` creates a local candidate under `.build/restored`.

`./run-local.sh` starts the Goofy Mendeleev Prod dashboard at `http://127.0.0.1:18766` for browser use (pass `--import-legacy` to copy an earlier SQLite `tracker.db` safely into `~/Library/Application Support/Goofy Mendeleev Prod/pgdata`, or run `npm run import:legacy`). Both the Mac app and `./run-local.sh` store Prod data under `~/Library/Application Support/Goofy Mendeleev Prod/`. Use **Goofy Mendeleev → Open Data Folder** to locate it. The legacy Python launcher `./run.sh` remains preserved for `~/Library/Application Support/Goofy Mendeleev/tracker.db`.

On Windows, install Python 3.10 or later, Node.js with npm, and Microsoft Edge. Double-click **Launch Goofy Mendeleev.cmd** for the desktop window. The first launch prepares the local dependencies. Closing the window stops its server. The desktop window uses a dedicated Edge profile and defaults to port 18765.

The Windows progress display shows the clock, personal progress, year progress, CPU use, memory use, and free space on the system drive. Optional Windows Hello verification protects access to private tracker data through the web interface. The clock and aggregate readings stay available while the display is locked. The SQLite file and local CLI remain accessible to your Windows account. Turn off tracker verification before transferring an enrolled database to another Windows device.

For the standalone browser dashboard, run the following in PowerShell.

```powershell
.\run.ps1
```

Open `http://127.0.0.1:8000` after `READY 8000` appears. The launcher sets up the project dependencies on the first run. Windows stores your data in `%LOCALAPPDATA%\Goofy Mendeleev\tracker.db`. Use `--port 8001` to change the port or set `GOOFY_PYTHON` to select a Python executable.

If you find a previous `tracker.db`, run `./run.sh --import-legacy "/path/to/tracker.db"` on macOS or `.\run.ps1 --import-legacy "C:\path\to\tracker.db"` on Windows before first opening a fresh database. The import verifies a copy and refuses to replace an existing database. `GOOFY_DB_PATH` selects a separate database for testing.

[Design proposals and Apple references](docs/IMPROVEMENTS.md) · [Mac handoff](docs/MAC-HANDOFF.md)

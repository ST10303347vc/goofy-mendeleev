# Native Mac preview

This SwiftUI development preview lists tasks and nested steps, creates root
tasks, changes completion, adds and checks in Build habits, records Quit lapses,
and logs water. The existing Python backend owns storage and points.

On a Mac with Xcode/Swift 5.9 or later, prepare a Python 3 environment from the
repository root:

```sh
python3 -m venv .venv
.venv/bin/python3 -m pip install -r requirements.txt
swift run --package-path native/macos GoofyNativeMac
```

In the window, select this repository folder and `.venv/bin/python3` using the
Repository and Python buttons. The file picker shows hidden folders; Cmd+Shift+G
can also enter a full path. Select **Start preview**. The app remembers those
two selections after successful startup. No separate server command is needed.
Keep the repository and interpreter available while running the preview.

The app starts its own `python -u -m backend.server --port 0 --managed` child,
waits for its `READY` message, and talks directly to that child's loopback port.
It never attaches to an already running server. The HTTP session disables
proxies and uses no persistent cache. Stop, restart, closing the window, or
quitting closes the child's stdin; a bounded shutdown terminates an unresponsive
child. Parent process death also closes stdin so the managed backend exits.

Preview data persists across restarts at:

```text
~/Library/Application Support/Goofy Native Mac Preview/tracker.db
```

The database setting always overrides inherited `GOOFY_DB_PATH`, and no existing
desktop database is imported. Database path symlinks and database hard links are
rejected. There is no database picker or connection to a real user database.
Do not manually copy real data into the preview path. Repository and interpreter
selection executes local code; choose the repository and Python installation you
intend to run.

If startup fails, check the selected Python can import Flask and the repository
contains `backend/server.py`. Startup has a 25-second deadline and displays a
bounded tail of Python's error output. Refresh reloads state; if an action fails,
refresh or restart and check saved state before retrying an increment such as
water or a lapse.

The preview refreshes day-based state after foregrounding and when the local
calendar date changes. If a stale action is attempted across midnight, it
refreshes first and asks you to review today's values before trying again.

```sh
swift build --package-path native/macos
swift test --package-path native/macos
```

Tests cover launch arguments, readiness parsing, environment isolation, linked
database rejection, stdin shutdown, and startup timeout with a temporary fake
backend. They do not replace a live Python/SwiftUI smoke check. No Xcode runtime
or UI testing was available on the Windows development host. This remains a
preview without app packaging, a bundled Python runtime, lock screen integration,
full desktop feature coverage, or data migration/synchronization.

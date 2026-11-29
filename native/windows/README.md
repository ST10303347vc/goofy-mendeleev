# Native Windows preview

This is a genuine WPF task interface, with native text fields, list selection,
keyboard access keys, buttons and accessibility names. It contains no browser or
WebView. It supports task and step creation, notes, priority, daily/weekly repeat,
listing, completion, reopening and persistence across restart. The Habits and
hydration tab supports build/quit habit creation, explicit daily check-in and undo,
quit streaks with next-day rewards, confirmed lapse recording, and 150 ml water
logging with tier progress.

The established Python/SQLite backend still owns storage, daily resets and
transactional desktop rewards. Standalone tasks award 2 desktop points; steps
award 1 and their completed parent awards 1. Mobile XP is a separate system.
Completion requests use explicit desired states and include descendants, so
retries do not pay twice. The UI serializes mutations and reports errors; after
an uncertain network failure, refresh before retrying creation.

Build habits do not award points. Quit rewards follow the backend calendar-day
rule, using local computer dates. Recording a lapse requires a confirmation with
No selected by default; it resets the streak, skips today and retains earned
points. An already recorded lapse is disabled for that day. Water logging uses
the existing incremental endpoint, which is not idempotent: the client never
automatically retries it and disables logging after an uncertain response until
a successful Refresh reads the saved state. The server caps this tap action at
the Best tier, 4,500 ml, awarding one desktop point per completed 1,500 ml bottle.
Point balances preserve arbitrary integer precision for long quit streaks.

## Run and verify

Requires Windows, .NET 10 SDK, Python and root `requirements.txt`. No Windows App
SDK, WebView2 or additional NuGet package is required by this target.

From the repository root in PowerShell:

```powershell
python -m pip install -r requirements.txt
dotnet build native/windows/App/LimitBreak.Windows.csproj
dotnet run --project native/windows/App/LimitBreak.Windows.csproj
dotnet run --project native/windows/SmokeTests/SmokeTests.csproj
```

For launch outside the repository, pass `--repo C:\path\to\limit-break-unified`.
An explicit Python executable can be selected with `--python C:\path\to\python.exe`.
The smoke checker accepts repository and Python executable as positional args.
Its database is a unique temporary directory and is deleted after the check.

The app always uses `%LOCALAPPDATA%\LimitBreak\NativeWindowsPreview\tracker.db`.
It overrides any inherited `GOOFY_DB_PATH`, starts its own managed backend on an
ephemeral loopback port, and closes it with the app. It does not import, discover,
or open the existing desktop or mobile databases. The preview data location is
shown in the window. Do not place live database files into this preview location.

## Scope and migration constraints

The original working checkout's `windows/TrackerWindow.csproj` and
`TrackerWindow.cs` were inventoried read-only: they implement a .NET 10 WinForms
WebView2 shell. They are preserved. WPF is a separate unpackaged preview that
builds with the installed SDK; WinUI 3 packaging and installer integration remain
an unresolved release decision. Existing launchers and installers are unchanged.

This is a first task slice, not desktop feature parity or a release replacement.
Task editing/deletion, habit editing/deletion, races, training screens, native Windows
Hello, packaged upgrades, data import/rollback, and sync are not implemented.
Python is still required. Do not delete the established backend or frontends.
The smoke checker verifies the real C# HTTP client against the real backend,
including restart persistence and rewards. A Windows UI Automation startup check
also passed locally: all eight named task controls were exposed, the workspace
became enabled after backend startup, native Refresh was invoked, and closing the
window shut down gracefully. That check did not create or modify tasks in the
preview database. Full UI workflow coverage, keyboard/screen-reader behavior,
display scaling, installer upgrade/recovery and actual-device release gates still
require validation.

The expanded smoke check also covers hydration partial/full bottles and tier cap,
build check-in/undo retries with no point changes, quit calendar rollover without
duplicate rewards, and lapse semantics/persistence. It adjusts calendar dates
only inside its disposable fixture while the backend is stopped.
The expanded tab also passed a local Windows UI Automation check for its nine
named controls, disabled habit actions without a selection, Refresh today, and
graceful shutdown. No hydration or habit mutation was made in the preview store
by that UI startup check.

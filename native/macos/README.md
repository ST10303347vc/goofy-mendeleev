# Native Mac task prototype

This SwiftUI prototype connects to the existing desktop backend on loopback.
It lists tasks and nested steps, creates a root task, changes completion, adds
and checks in Build habits, records Quit lapses, and logs water.
The existing backend remains responsible for storage and points. It is not a
complete replacement for the desktop app and does not include packaging,
backend lifecycle management, lock screen, or other desktop features.

On a Mac, start a server with a separate test database from the repository root:

```sh
GOOFY_DB_PATH="$HOME/Library/Application Support/Goofy Native Preview/tracker.db" ./run.sh
```

In another terminal run `swift run --package-path native/macos GoofyNativeMac`.
Connect to port 8000 or the port shown by the server. This prototype can change
whichever database the server opens; keep a backup when evaluating real data.
The Swift package builds on the macOS GitHub runner. Manual UI and live-device
testing have not yet been completed.

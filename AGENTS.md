# Working on the combined apps

Read `docs/UNIFIED-APPS.md` for component paths and commands.

- Desktop and mobile are part of one product, but currently have independent data stores.
- The iOS application is React Native/Expo. `macos/*.swift` belongs to the Mac desktop shell.
- Mobile/web source lives in `apps/limit-break/`, including its own npm workspace and lockfile.
- Preserve desktop launcher, packaging, and resource paths when reorganizing files.
- Do not replace established scoring or migrate user data as a side effect of moving code.
- Add cross-platform contracts and explicit migrations before implementing synchronization.
- Local `ios/animeworkout-reference/` copies are reference material, not the canonical mobile app.
- Preserve unrelated local edits. Never copy local databases, credentials, caches, or device state into commits.

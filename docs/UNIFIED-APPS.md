# Unified desktop and mobile repository

The desktop tracker and Limit Break now live in the same Git repository.
The imported mobile project retains the history of
[ST10303347vc/animeworkout](https://github.com/ST10303347vc/animeworkout),
through commit `ea4b5f1fdecbdc0f80c9326cc1cb5708cfb27d2c`.
The desktop project retains its existing history and launch paths.

## Where to work

| Component | Location | Technology |
| --- | --- | --- |
| Desktop backend and data | `backend/` | Python and SQLite |
| Desktop dashboard | `frontend/` | HTML, CSS, JavaScript |
| macOS desktop shell | `macos/` | Swift |
| Windows desktop shell | `scripts/windows-desktop.py` | Python and Edge |
| Limit Break mobile app | `apps/limit-break/apps/mobile/` | React Native and Expo, TypeScript |
| Limit Break web app | `apps/limit-break/apps/web/` | React and Vite, TypeScript |
| Shared mobile/web logic | `apps/limit-break/packages/core/` | TypeScript |

The iOS app has **not** been converted to Swift. Swift files in `macos/`
implement the Mac desktop shell. A Swift iOS rewrite would be a separate project.
The current migration toward native Apple, Android and Windows applications is
described in [NATIVE-MIGRATION.md](NATIVE-MIGRATION.md).

The imported workspace keeps its own package manifest and lockfile. This keeps
its React/Expo dependencies and Tailwind 4 web tooling separate from the desktop
dashboard's Vue and Tailwind 3 build. Relative imports and existing release scripts
continue to use their original paths. Avoid moving the desktop directories until
its launchers, installers, and resource paths can be migrated together.

## Develop from the repository root

Install desktop frontend dependencies with `npm ci` and build with `npm run build`.
The existing `run.ps1`, `run.sh`, and Mac installation instructions still apply.

Install the mobile/web workspace once:

```sh
npm run mobile:install
```

Choose a mobile mode:

```sh
npm run mobile:tasks
npm run mobile:challenge
npm run mobile:workout
```

`npm run mobile` defaults to Tasks. Expo arguments can follow `--`, for example
`npm run mobile:tasks -- --clear`. Use `--ios` on a Mac with an installed iOS
simulator. Windows can start Metro and serve a compatible physical device;
it cannot build or run Apple's iOS simulator locally.
The Workout target currently opens a placeholder; use Tasks for workout features.

```sh
npm run web:limit-break
npm run build:limit-break-web
npm run check:limit-break-core
```

Run commands from the repository root. The mobile launcher sets `EXPO_APP_TARGET`
for its child process on Windows, macOS, and Linux.

## What this consolidation changes

Both applications can now be changed in one branch or pull request. Their data
stores, authentication, scoring rules, and release artifacts remain independent.
No data migration, cross-device sync, or Swift iOS conversion is included.

The original working folder contained uncommitted desktop work and a reference
copy under `ios/animeworkout-reference/`, including extra web changes. Those
files remain untouched there. This integration branch imports the GitHub mobile
source; it does not silently substitute the reference copy for that source.
Review those local changes before carrying them into this branch.

## Next integration steps

1. Compare desktop and mobile task, habit, workout, and progression models;
   agree on field meanings, units, dates, IDs, and scoring before changing data.
2. Define a versioned data contract that Python and TypeScript can both validate.
   Keep mobile/web TypeScript rules in `packages/core`; the Python backend cannot
   import that code directly. Use shared examples to verify equivalent behavior.
3. Choose a source of truth and authentication model for synced data. Specify
   offline edits, retries, duplicate handling, deletions, and conflict resolution.
4. Add an explicit backup and migration path before connecting existing stores.
5. Migrate one feature end to end, validate existing data, then expand coverage.

Until synchronization exists, do not point an iOS device at the desktop's
localhost URL or treat independent SQLite files as a shared database.

## History and upstream

The initial import used `git subtree add` without squashing, so the mobile
repository's original commits are ancestors of the merge. Do new combined work
in this repository. The old mobile repository remains available and unchanged;
coordinate any later changes there before importing another upstream snapshot.

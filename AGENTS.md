# Working on Goofy Mendeleev

Read `docs/UNIFIED-APPS.md` for component paths and commands.
Read `docs/NATIVE-MIGRATION.md` for native platform scope and data boundaries.

- This repository owns Goofy Mendeleev. Limit Break belongs to the separate animeworkout repository, with its Expo workspace and Swift/Android implementations.
- `native/ios/` contains the Goofy Swift/SwiftUI iPhone application (`GoofyNative.xcodeproj`, scheme `GoofyNative`) and `native/ios/Core/` contains its Swift domain package.
- `macos/*.swift` belongs to the established desktop shell. `native/macos/` and `native/windows/` hold separate native desktop prototypes.
- Preserve desktop launcher, packaging and resource paths.
- Preserve the established Goofy points and behavior. Do not introduce Limit Break XP or migrate user data as a side effect of reorganizing code.
- Desktop and iPhone currently have independent stores. Add explicit cross-platform contracts and tested migrations before synchronization.
- Local `ios/animeworkout-reference/` copies are reference material, not canonical applications.
- Preserve unrelated local edits. Never copy local databases, credentials, caches or device state into commits.

For every Goofy iOS UI plan, implementation or review, read and apply [Goofy UI](.agents/skills/goofy-ui/SKILL.md). Its rules take precedence over conflicting examples in existing views.

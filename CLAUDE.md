# wrkspaces

Virtual desktops for macOS, nothing else: no tiling, no animation, no config. macOS only, Swift, no dependencies.
This project is outside the global stack table on purpose (macOS-only app, Swift chosen with the author).

| Target | Role | Rule |
|---|---|---|
| `WrkspacesCore` | which window lives on which workspace, where hidden windows park, which remembered window a new one is (`Places`), which apps to ask about their windows (`AppReads`), where apps go on the very first launch (`firstWorkspace`) | no AppKit, no AX: pure, unit-tested |
| `wrkspaces` | AX window moves, Carbon hotkeys, menu bar item, `Updater` | thin shell over the core; the updater installs nothing that fails `codesign -R` against the installed requirement |

## Commands

- `swift build`, `swift test`, `swift run wrkspaces`
- `./bundle.sh`: universal release build packed as `.build/wrkspaces.app` (ad-hoc signed, `LSUIElement`); its `VERSION` is the one version; the app icon is drawn by `appicon.swift`, which it runs
- Release: bump `VERSION` in `bundle.sh` and the README badge → date the CHANGELOG section → `chore: release X.Y.Z` → `git tag vX.Y.Z && git push --tags`; `release.yml` checks the tag against `VERSION`, tests, packs the app as a `.dmg` (with an Applications link) and a `.zip`, and publishes the GitHub release
- Only Command Line Tools here (no Xcode): tests use Swift Testing, not XCTest.

## Traps

- Never touch SIP or private Spaces APIs. Workspaces are emulated: hidden windows are parked in the bottom-right corner (macOS refuses fully off-screen windows).
- Track windows by `windowID` (CGWindowID), never by `AXUIElement`: an app may hand out a new element for the same window. Elements only live in `elements`; `refresh()` only asks the apps whose windows changed, so one may be dead: act through `move()` or `focusOrNothing()`, which ask for a new one.
- Any exit path must put parked windows back (`quit()`, SIGINT/SIGTERM); a crash is caught by `refresh()` on next launch.
- `#expect` cannot call `mutating` methods: store the result first.
- `swift test` sometimes fails with "plugin for module 'TestingMacros' not found" (Command Line Tools bug, random, even with no change): just rerun.
- `#expect(cgfloat == 1512 + 2560 - 1)` fails although both are 4071: write the literal.
- From `swift run`, Accessibility permission belongs to the terminal app, not to the binary.
- A Quit Apple event (`osascript -e 'quit app "wrkspaces"'`, logout, shutdown) calls `NSApp.terminate` directly, never our `quit()`: putting windows back lives in `applicationShouldTerminate`.
- From `swift run`, the defaults domain is `wrkspaces`, not the bundle id: its saved places and count are its own. Old ones move the real windows around: copy the installed app's `places` over before testing.
- Never ask an app over AX on the way of a shortcut: a slow one (DBeaver, 0.2 s) holds everything up. Positions, sizes and visibility come from `serverWindows()`.
- AX misses windows on some reads (a busy app, every app while the Mac wakes from sleep). Forgetting them on one miss lost their workspace and their real place: everything came back on the current workspace at the fallback position. `refresh()` only forgets a window the window server no longer lists (`serverWindows()`), or one both off screen and whose element is dead (`kAXErrorInvalidUIElement`): an app may keep a closed window listed.
- Each `./bundle.sh` changes the ad-hoc signature: the Accessibility grant no longer matches. To install a local build and keep the grant, re-sign it with the release identity first: `~/workspace/projects/macseal-builder/macseal-builder sign -name te-o-o-o .build/wrkspaces.app` (its key in `~/Library/Application Support/macseal-builder/` is the CI one; `verify-update /Applications/wrkspaces.app .build/wrkspaces.app` confirms). Only an ad-hoc build needs `tccutil reset Accessibility io.github.te-o-o-o.wrkspaces`.
- `NSWorkspace.frontmostApplication` is refreshed by our run loop, so it lags right after an app switch: ask AX (`kAXFocusedApplicationAttribute`) instead. That system-wide query can fail with `kAXErrorCannotComplete` (seen with Obsidian in front): keep the NSWorkspace fallback.
- The grid panel never becomes key: hover needs a `.activeAlways` tracking area added in `viewDidMoveToWindow`, and the drag cursors need the private `SetsCursorInBackground` connection property (cosmetic).
- A process started before the Accessibility grant may never see it: relaunch (the welcome window offers it). After a rebuild the old entry stays checked but no longer matches: toggling it does nothing, remove it (− or `tccutil reset`).
- `NSApp.activate()` does work for this accessory app, but System Events' `frontmost` never reports it: check with `lsappinfo front`.

## Rules

- Keep `README.md` in sync with what the app actually does, in the same change. English only: no French twin of any document.
- Commits: one line, Conventional Commits, no body, no trailer.

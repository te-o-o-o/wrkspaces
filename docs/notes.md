# Notes

## Decisions

- Windows are keyed by their CGWindowID, not their AX element: Zen (Firefox based) once came back at the fallback position after a ⌃⇧N round trip, which suggests an app can hand out a new element for the same window. Getting the id takes `_AXUIElementGetWindow`, a private call (no public alternative; AeroSpace, yabai and Rectangle rely on it; no SIP change).
- The grid's drag cursors take the second private call, `CGSSetConnectionProperty(…, "SetsCursorInBackground")`: macOS only lets the active app set the cursor, and the grid must not take the focus. Cosmetic: if Apple drops it, only the hands are lost.
- An app that opens on a workspace (its first window there, launched or already running) goes first in the grid, whatever place it had: it used to take back its old one, in the middle, which looked random. Focus never changes the order; one more window, a tab, ⌃⇧N or a drag from another workspace does not count as opening. Coming back from minimized or full screen does, as those windows are forgotten meanwhile. During wrkspaces' first 60 s the saved order holds: at login every app opens.
- Empty workspace: wrkspaces takes the focus itself (it has no window, so keystrokes go nowhere). Finder was rejected: its windows parked elsewhere would trigger the follow-on-activation.
- Open at Login through `SMAppService.mainApp`, off by default, only offered when running as a .app.
- The icon opens the grid rather than a menu: lighter to read. The rest (version and update, open at login, Quit) is one thin line under it: a full native menu (grid, pickers, sections) was built and dropped as too cluttered.
- The grid's look: one drawing, several sizes (`GridView.Metrics`), since the menu is read up close and the held grid at a glance. The held one has three, picked on a gauge with stops: with free sizes, icons and margins would fall between two pixels. Nested radii, the icons in the middle of their tile (under the number and at the bottom were tried), the accent for the current workspace only. One icon size per grid, the biggest that fits two rows of 4: sizes that followed the number of apps looked like a mistake. The accent is mixed half and half with the tile's grey: plain, it was too loud. The images in `docs/` are the real `GridView` drawn off screen with sample apps, not screen captures.
- The grid keeps its icons scaled down (`drawIcon`). `NSImage` scales an app's icon again on every draw: 0.2 ms each up to 64 px, 0.5 ms above, where macOS starts from a much bigger image. Measured off screen, 9 workspaces of 8 apps: a redraw (each move of the mouse) took 20 ms before the new look, 49 ms with 40 pt icons, 6 ms once kept. The first draw of each icon still pays.
- Testing clicks: the status item moves with the frontmost app's menus, so read its position before clicking (`position of menu bar item 1 of menu bar 1`).
- Switcher shown 0.15 s after ⌃N if ⌃ is still held, like Cmd-Tab: `⌃` alone is too common (Ctrl-C, Ctrl-click) to trigger anything.
- Testing it with System Events: `key code … using control down` releases ⌃ at the end; use `key down control` then a bare `key code`.
- Workspaces emulated AeroSpace-style (windows parked off-screen) rather than real Spaces: no SIP, no private Spaces API, instant, survives macOS updates.
- Shortcuts `⌃1…9` / `⌃⇧1…9` reuse the native Spaces ones: nothing to learn. Physical key codes, so they work the same on AZERTY.
- Carbon `RegisterEventHotKey` for hotkeys: no extra permission, unlike a CGEvent tap.
- Read from the window server, act through AX. `CGWindowListCopyWindowInfo` gives every window's position, size and visibility in about 5 ms, whatever state the apps are in; AX positions were the same on 14 windows out of 14. AX is only asked what the window server cannot tell (a real window or a dialog, minimized or closed), and only to the apps whose windows changed (`AppReads`); one that gives no clear answer (timed out, no window listed while one is on screen) is asked again every 10 s at most. Before, every app was asked everything after each switch and every 30 s. Measured with a test app answering in 0.2 s like DBeaver, then stopped (`kill -STOP`), medians before → after: a shortcut right behind another 205 → 30 ms (worst 549 → 30), leaving the workspace of a frozen app 612 → 21 ms, the grid 194 → 53 ms.
- Moves and focus are sent without waiting for an answer, so nothing says they worked: `checkMoves()` compares with the window server 0.35 s after a switch and sends again what did not move.
- The windows left behind are hidden once the new ones are on screen (`parkLeaving()`, 0.1 s at most for a slow app). Sent off at once, now that nothing waits, they were often gone as the new ones came, and the desktop showed for a blink. Seen by eye with Zen and DBeaver, and gone by eye: the test apps never showed it, only that old and new now overlap by 13-35 ms where it was often 0, with the new page there as soon as before (about 25 ms). Blurring the wallpaper was rejected: it hides the blink badly and changes the desktop all the time.
- Following an app to its workspace (`switchTo(following:)`) never sets the focus: its window has it already. Raising it again covered the window the app was just opening (Zen, given a link from another workspace); with a test app opening one 0 to 500 ms after coming forward, the new one was behind 2 times out of 6 before, 0 out of 6 after. Zen opening a window rather than a tab is its own doing: it does so with wrkspaces quit.
- AX messaging timeout lowered to 0.25 s so a hung app cannot freeze a switch.
- Focus changes inside one app (⌘`) come from an `AXObserver` on the app in front, swapped on each activation. The decision waits 0.1 s: an app closing a window announces the next one while the closed one is still on screen, and following it there took us to another workspace on a plain ⌘W. In that case we stay, and focus a window of the workspace shown.
- A native tab is a window of its own: Ghostty with 3 tabs has 3 in the window server, AX lists only the selected one, which is also the only one on screen. `refresh()` drops a window neither listed nor on screen when its app listed another one; kept, they showed as 3 windows in the grid.
- Testing it with a small two-window app: wait 3 s after its launch (`followLaunched` pulls back to its window until then), and mind the dev build's own workspace count (`defaults read wrkspaces workspaces`).

- Places survive relaunches. Window ids change when an app restarts, so a window is recognised by its id (only wrkspaces restarted), else, during the app's first 60 s, by its title, then its frame (within 2 px), then any memo of the app if it has no other window yet. Each memo is claimed once. Outside those 60 s a ⌘N window is never sent away, even with a remembered title. Saved in the defaults (`places`, `order`) on quit and every 30 s. The grid order is keyed by bundle id, for wrkspaces' own relaunches. Two windows of one app with the same title and frame may swap workspaces.
- Updates: a click under the grid, no Sparkle. The release key (macseal-builder) is the trust: the zip must satisfy the installed app's designated requirement (`codesign --verify -R`). Downloaded by `URLSession` and unpacked by `ditto`, it carries no quarantine, so no Gatekeeper dialog (checked by hand with curl + ditto, 0.1.9 → 0.1.10, macOS 27.2.1). Off for ad-hoc builds: their requirement is a cdhash no release satisfies. A detached `sh` swaps the bundles after `quit()`, keeping the old one until the copy succeeds.

## Not handled yet

- Multiple screens (windows are parked past all screens, but workspaces are global).
- i18n of the menu.

## Verified

| OS | Status |
|---|---|
| macOS 27.0.1 (arm64) | switch, ⌃⇧N, restore on SIGTERM, switcher grid (held ⌃ shows it, quick tap does not), grid from the icon (click a tile, click outside closes, right-click Quit) verified, 1 screen, 7 apps; Cmd-Tab follow seen working by side effect; empty workspace takes focus, quit restores after ⌃⇧N races (3 scripted runs); .app from the release dmg runs; AltTab follow, menu bar app windows (Stats), keypad shortcuts (scripted), grid drag and drop, hover and cursor, six apps per tile checked by hand; Open at Login not yet (issue #1) |
| macOS 27.2.1 (arm64) | update from under the grid: 0.3.0 → 0.4.0 (amber dot, then **Update to 0.4.0**), relaunched by itself, signature valid, no Gatekeeper dialog, Accessibility kept, windows back in place, no leftover bundle in Applications (the unpacked copy stays in the temporary directory, #14); update from the right-click menu: 0.2.0 → 0.2.1 from the release zip, no Gatekeeper dialog, Accessibility kept, windows of other workspaces back in place, no leftover bundle; windows stay in place after a sleep, and after a Quit Apple event (`osascript`) then a relaunch |

## Pitfalls

- A process started before the Accessibility grant may never see it: relaunch (the `!` menu offers it). After a rebuild the old entry stays checked but no longer matches: toggling it does nothing, remove it (− or `tccutil reset`).

- The grid panel never becomes key: hover needs a tracking area with `.activeAlways`, added in `viewDidMoveToWindow` (`updateTrackingAreas` was never called for it).

- After the restart for macOS 27.3.1, System Settings, opened 2 s before wrkspaces, was on no workspace 14 minutes later although AX described it well by then. Likely cause (the first answer was not logged): an early, incomplete answer taken as final. An app is now asked again, 10 s apart at least, until every window it shows is described. Unit-tested, and one real restart on macOS 27.3.1 (2026-12-31) went well: the five windows open, System Settings among them, were all on a workspace. One good restart does not prove the cause, as it depends on timing.

- macOS clamps the parked position vertically (asked for y=981, got 865–889 depending on the window): only x is reliable, hence `isHidden` checks x only.

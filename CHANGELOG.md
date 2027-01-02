# Changelog

## 0.9.0 (2027-01-02)

### Added

- `⌃` and the key left of `1` (`<` or `@` in French, `` ` `` in English) go back to the previous window, even on another workspace. Again to return. Windows only crossed on the way (`⌃1` `⌃2` `⌃3`) do not count.

### Changed

- The shortcuts in the menu take two lines: going back to the previous window and picking an app joined them.

### Fixed

- Two copies of wrkspaces never run together anymore, such as the one in the disk image and the one in Applications: the last one opened takes over, and the windows of the other come back first.
- Opening wrkspaces while it already runs shows the grid, or the permission window if it still waits for it. Nothing happened before.


## 0.8.0 (2027-01-02)

### Added

- **Color**, under the grid, starts with **System**: the accent color of your Mac, softened to go with the grid. It follows the one picked in System Settings.

### Changed

- **System** is the color by default, instead of the dark pearl blue. A color you picked yourself stays.

## 0.7.1 (2027-01-02)

### Changed

- The shortcuts under the grid are four small tiles with their keys, instead of a list. They unfold from the last line of the settings, and the version and **Quit** always stay at the bottom.

## 0.7.0 (2027-01-02)

### Added

- First launch: a window leads to the Accessibility permission and goes away once it is given, instead of a "!" in the menu bar that was easy to miss.
- On the very first launch, the windows already open are sorted by type of app on workspaces 1 to 4, and the grid opens to show them. **Keep all on 1** undoes it.
- **Color**, under the grid: the one of the current workspace, a dark pearl blue or one of three pastels.
- The menu bar icon takes that color for a moment when you change workspace, and the new stack icon brings the workspace you pick up on top. It waits for you to let go of `⌃`, and stays still when Cmd-Tab or the Dock takes you to an app. **Flash on switch**, under the grid, turns it off.
- `Esc` closes the grid opened from the menu bar icon.

### Changed

- New app icon: a stack of paper workspaces in pale blue, the one in use in coral.
- A stack of workspaces is the default menu bar icon. The ring or the flower stays if you picked it.
- New look for the grid, after the app icon: flat sheets in blue-grey, light or dark as macOS is. It was always dark, with your accent color for the current workspace.
- The number of windows of an app is on a small flat tag under its icon, instead of a bubble in its corner.

### Removed

- The two menu bar icons with eyes, the little window and the ghost. If you had one, you get the stack.

### Fixed

- An app moved to another workspace goes last there, instead of back to a place it had long ago.

## 0.6.1 (2026-12-31)

### Changed

- An app you open goes first on its workspace, instead of last or back to a place it had long ago.

### Fixed

- After the Mac restarted, some windows could stay out of every workspace until they were resized.
- An app that opens with a welcome window or a dialog in front (Music) now takes you to its workspace too.

## 0.6.0 (2026-12-31)

### Added

- **Size with ⌃ held**, under the grid: small, medium or large for the grid shown in the middle of the screen.

### Changed

- The grid has a new look: bigger icons in the middle of their workspace, your accent color, toned down, for the current workspace only, an outline for the empty ones, and a bigger version of it while `⌃` is held.
- The number of workspaces is set with − and +, one at a time, instead of nine little numbers that looked like workspaces to go to.
- The grid follows the mouse about three times faster.

## 0.5.1 (2026-12-30)

### Changed

- A slow or frozen app (DBeaver) no longer holds up the shortcuts or the grid: where windows are comes from macOS itself, and an app is only asked about its windows when they change.

### Fixed

- The desktop, or a window of the workspace just left, no longer shows for a blink on a switch: the old windows leave once the new ones are there.
- A link clicked on another workspace than the browser's no longer opens its new window behind the old one.

## 0.5.0 (2026-12-30)

### Added

- The grid shows how many windows an app has on a workspace, from two up.

### Fixed

- Going from one window of an app to another (``⌘` ``) takes you to its workspace when it is on another one, instead of typing into a window out of sight.
- Closing or minimizing a window no longer gives the keyboard to another window of the same app hidden on another workspace.

## 0.4.2 (2026-12-24)

### Changed

- Switching workspaces is near instant: windows move first, and every window is read right after, once the new workspace shows. A window opened since the last read still gets read first.
- Hiding a window no longer waits for a slow app (DBeaver) to say where it is: its last known place is used.

### Fixed

- ⌃N tapped twice in a row picks the workspace's second app, even with ⌃ released in between; a press on its own starts from the first app again.

## 0.4.1 (2026-12-23)

### Changed

- Switching workspaces no longer waits for a slow app (DBeaver) to move its windows or to answer about them.
- The shortcuts sit right above the line at the bottom of the grid, with more room above them.

### Fixed

- A window closed in an app that keeps it for later (Amphetamine's settings) no longer stays in the grid.
- Less piles up on disk: an update removes its unpacked copy, checking for updates keeps no cache, and the order of apps without an identifier is no longer saved.
- An app quit while its window was on another workspace no longer reopens it in the bottom-right corner (FileZilla).
- A window on another workspace no longer comes back shifted to the top-left fallback place when its app briefly stops listing it (DBeaver).

## 0.4.0 (2026-12-02)

### Added

- The version shows at the bottom of the grid, with **Check for updates**. When an update is out, a dot appears on the menu bar icon.

### Changed

- Everything is one click away: nine little numbered tiles next to the icons set the number of workspaces, and the line at the bottom of the grid holds the version and its update, open at login and Quit. A right click opens the same grid instead of a separate menu.
- The pointer turns into a hand over the workspaces, the icons and the little tiles.
- Switching workspaces, and picking an app with ⌃ held, wait less on an app busy loading a page.

## 0.3.0 (2026-12-01)

### Added

- Windows go back to their workspace, and apps to their place in the grid, after wrkspaces or the app restarts. Launching an app whose window lives on another workspace takes you there.

### Changed

- The grid has a solid dark background: it stays readable over a white page.
- Switching workspaces stays fast while an app is busy (an IDE indexing, a long query): wrkspaces waits for it once instead of once per window.

### Fixed

- Locking the Mac or waking it from sleep no longer brings every window onto the current workspace at the top-left corner.
- Quitting wrkspaces from a script, a logout or a shutdown puts the hidden windows back too: they no longer reopen shifted down and to the right.

## 0.2.1 (2026-11-26)

### Changed

- Nothing new in the app: this release exists to check that 0.2.0 updates itself from the right-click menu.

## 0.2.0 (2026-11-26)

### Added

- Update from the right-click menu: wrkspaces checks for a new version once a day and, on a click, downloads it, checks its signature and relaunches, keeping Accessibility access.

### Changed

- The install steps explain **Open Anyway**: on macOS 15 and later, right-click → Open no longer gets past Gatekeeper.

## 0.1.10 (2026-11-25)

### Changed

- Releases are signed with one stable key: updating no longer asks for Accessibility access again. Coming from 0.1.9 or earlier, grant it one last time.

## 0.1.9 (2026-11-25)

### Fixed

- An app keeps its place in a workspace's order while it runs: a tab closed and reopened, or a window missed for a moment, no longer sends it to the end.

## 0.1.8 (2026-11-25)

### Added

- Pick how many workspaces you want, from 2 to 9, in the right-click menu. Going down brings the windows of the dropped workspaces onto the new last one.

### Changed

- Six workspaces by default instead of nine.
- Going to a workspace always lands on its first app, instead of the last one used there. With `⌃` held it is lit in the grid, so `⌃N` once more goes to the second.
- The grid shows up to eight apps per workspace instead of six.
- Picking an app in the held grid with `⌃N` is faster: each press no longer reads every window again.

## 0.1.7 (2026-11-24)

### Added

- `⌃N` again on the workspace already shown steps through its apps in the grid from the first one, like Cmd-Tab: the app lit up comes forward when `⌃` is released.
- Drag an app onto another app of the same workspace in the grid to reorder them.

### Changed

- `⌃⇧N` takes you along with the window: you land on workspace N, the window still in front and where it was on screen.
- Each workspace keeps its apps in a fixed order, the one they arrived in, instead of the last used first.

### Fixed

- Switching is about 15 ms faster: macOS's own menu bar agents are no longer scanned for windows.
- With `⌃` held, the grid follows `⌃N` at once: the new tile lights up before the windows move, without the 0.15 s wait.
- Switching workspaces no longer flashes the bare desktop in between.
- An app sent to another workspace is now the one shown when you go there.

## 0.1.6 (2026-10-23)

### Added

- Drag an app in the grid onto another workspace to send its windows there, also in the grid shown while `⌃` is held. Hovering highlights tiles and apps, and the cursor turns into a hand.

### Changed

- Each workspace in the grid shows up to six apps, on two rows of three.
- The grid lists each workspace's apps from the last used, and switching brings back the last used window.

## 0.1.5 (2026-10-23)

### Fixed

- Picking a window on another workspace with AltTab, Cmd-Tab or the Dock now brings that window forward, not the last one used there.

## 0.1.4 (2026-10-23)

### Added

- Without Accessibility access, the menu bar icon shows `!` and a menu to open the right settings or relaunch.

### Fixed

- Windows of menu bar apps, like Stats' Bluetooth window, now belong to a workspace and show in the grid.

## 0.1.3 (2026-10-22)

### Added

- The numeric keypad digits work too, with `⌃` and `⌃⇧`.

## 0.1.2 (2026-10-21)

### Changed

- The `.dmg` download is less than half its previous size.

## 0.1.1 (2026-10-21)

### Added

- An app icon: the menu bar's little window, in white on teal.

## 0.1.0 (2026-10-20)

### Added

- Nine virtual desktops, switched with `⌃1` … `⌃9`, without any animation and without touching SIP.
- `⌃⇧1` … `⌃⇧9` sends the focused window to another workspace.
- Cmd-Tab and the Dock take you to the workspace of the window you pick.
- Menu bar icon with the current workspace; a click opens a grid of the nine workspaces with their apps.
- Keeping `⌃` held after `⌃N` shows the same grid, like Cmd-Tab.
- Four icons to choose from under the grid: window, blob, flower and ring.
- Foldable list of shortcuts under the grid.
- Open at login from the icon's right-click menu.
- Windows come back on screen when the app quits, is stopped with Ctrl-C or crashes.

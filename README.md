<p align="center"><img src="docs/logo.png" width="160" alt="Three floors of paper in pale blue, stacked; the white one on top has four cells, one of them in coral"></p>
<h1 align="center">wrkspaces</h1>
<p align="center">Virtual desktops for macOS. Hidden windows always come back.</p>
<p align="center"><sub>v0.8.0 · Swift · zero dependencies · macOS 14+ · MIT</sub></p>
<p align="center"><a href="https://github.com/te-o-o-o/wrkspaces/releases/latest"><b>Download the latest release</b></a></p>
<p align="center"><a href="#features">Features</a> · <a href="#install">Install</a> · <a href="#usage">Usage</a> · <a href="#development">Development</a> · <a href="docs/notes.md">Notes</a></p>

<!-- Drawn off screen by the app's own GridView, with sample apps. Same size within a row, so the rows line up: drag.png has the same empty strip on top as hold.png, where the zombie walks. -->
<p align="center">
  <img src="docs/hold.png" width="48%" alt="A blue pixel art zombie walking on top of the grid shown while ⌃ is held: six workspaces with the icons of their apps, the current one in dark blue, its picked app ringed in white with its number of windows">
  &nbsp;
  <img src="docs/drag.png" width="48%" alt="The same grid in dark mode, while Photos is dragged from workspace 4 to workspace 6, which lights up">
</p>
<p align="center">
  <img src="docs/menu.png" width="48%" alt="The grid opened from the menu bar icon, with nine workspaces. Below: the number of workspaces, the size with ⌃ held, the menu bar icon, the color, the flash on a switch, open at login, the version and Quit">
  &nbsp;
  <img src="docs/shortcuts.png" width="48%" alt="The same menu in dark mode, with six workspaces and its shortcuts unfolded as six small tiles">
</p>

## Features

- **Instant.** No sliding animation, and a slow or frozen app does not hold up the switch.
- **Nothing to learn.** `⌃1` … `⌃9`, the same shortcuts as macOS's own Spaces.
- **See where everything is.** Keep `⌃` held after `⌃N`, or click the menu bar icon: every workspace with its apps, and how many windows it has there when there are several.
- **Drag to tidy up.** Drop an app on another workspace to send its windows there, or on another app of its own to reorder them. An app you open goes first, one you move to another workspace goes last.
- **Follows you.** Cmd-Tab, the Dock or ``⌘` `` onto a window on another workspace takes you there.
- **Nothing lost.** Quitting, Ctrl-C or a crash: every window comes back on screen, after a crash at the next launch.
- **Remembers.** Each window goes back to its workspace after wrkspaces or its app restarts, even a browser with one window on 1 and another on 3.
- **Almost no config.** Two to nine workspaces, three grid sizes, three menu bar icons, the accent color of your Mac or one of four blues, a flash of color on a switch, open at login. That's all of it.
- **Leaves macOS alone.** No SIP to disable, no tiling.

## Install

Download `wrkspaces-macos-universal.dmg` from the [latest release](https://github.com/te-o-o-o/wrkspaces/releases/latest), open it and drag `wrkspaces.app` onto Applications (a `.zip` of the same app is there too). It runs on Apple Silicon and Intel Macs, macOS 14 or later.

The app is not signed with an Apple Developer ID, so macOS blocks it on first launch and only offers **Done** or **Move to Trash**: pick **Done**, then **Open Anyway** in System Settings → Privacy & Security. Or run `xattr -d com.apple.quarantine /Applications/wrkspaces.app` once.

From source (needs the Xcode Command Line Tools):

```sh
git clone https://github.com/te-o-o-o/wrkspaces && cd wrkspaces
./bundle.sh
cp -R .build/wrkspaces.app /Applications/
open /Applications/wrkspaces.app
```

On first launch a small window takes you to the Accessibility settings: turn wrkspaces on and it starts on its own. It then sorts the windows already open by type of app (1 web and the rest, 2 code, 3 notes and office, 4 mail, chat and media) and opens the grid to show them. Drag an app to move it, or click **Keep all on 1**. This happens once: after that, windows stay where you put them. Turn on **Open at login** under the grid to start it with your session.

Releases are all signed with the same key, so an update keeps the Accessibility grant. Coming from 0.1.9 or earlier, or after building it yourself (`./bundle.sh` signs ad hoc), macOS no longer recognises the app: remove it from the Accessibility list (or run `tccutil reset Accessibility io.github.te-o-o-o.wrkspaces`) and grant it again.

## Usage

| Shortcut | Action |
|---|---|
| `⌃1` … `⌃9` | go to workspace N; again to pick one of its apps: a quick double tap is the second, `⌃` held shows the grid |
| `⌃⇧1` … `⌃⇧9` | take the focused window to workspace N, and go there with it |
| `⌃` + the key left of `1` | go back to the previous window, even on another workspace; again to return. That key is `` ` `` on a US keyboard, `<` or `@` with a French layout |
| `⌃` or `⌃⇧` + keypad `1` … `9` | same as above, from the numeric keypad |

The current workspace is in the color picked under the grid, the empty ones are just an outline. The grid is light or dark, as macOS is. A right click on the menu bar icon opens the same grid. So does opening the app again. `Esc` or a click outside closes it.

If macOS's own "Switch to Desktop N" shortcuts are on, turn them off: System Settings > Keyboard > Keyboard Shortcuts > Mission Control.

**Not yet**: one set of workspaces for all screens, no per-screen workspaces.

**Updates**: wrkspaces checks once a day; click **Check for updates** next to the version at the bottom of the grid to check now. When a new version is out, a dot appears on the menu bar icon and the grid offers **Update to X.Y.Z**. One click downloads it, checks it is signed with the same key, and relaunches it: no Gatekeeper dialog, Accessibility access kept. A copy built with `./bundle.sh` never updates itself.

## Development

```sh
swift test
swift run wrkspaces
```

How it works: windows of other workspaces are parked in the bottom-right corner of the screen, like AeroSpace does. Decisions and pitfalls are in [docs/notes.md](docs/notes.md).

## License

[MIT](LICENSE)

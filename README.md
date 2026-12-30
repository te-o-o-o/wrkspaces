<h1 align="center">wrkspaces</h1>
<p align="center">Virtual desktops for macOS. No tiling, no animation, nothing to learn.</p>
<p align="center"><sub>v0.5.1 · Swift · macOS · MIT</sub></p>
<p align="center"><a href="#features">Features</a> · <a href="#install">Install</a> · <a href="#usage">Usage</a> · <a href="#development">Development</a></p>

<p align="center">
  <img src="docs/menubar.jpg" width="560" alt="The grid opened from the menu bar icon: six workspaces with the icons of their apps, the current one in pink, and below it the number of workspaces, the size with ⌃ held, the menu bar icon, open at login, the version and Quit">
</p>

## Features

- **Instant switch**: six workspaces, up to nine with − and + under the grid, no sliding animation, no SIP to disable.
- **Shortcuts you already know**: the same ones as macOS's own Spaces.
- **Follows you**: Cmd-Tab, the Dock or ``⌘` `` onto a window on another workspace takes you there.
- **Nothing lost**: quitting, Ctrl-C or a crash puts every window back on screen.
- **Your setup survives relaunches**: each window goes back to its workspace, and each app to its place in the grid, after wrkspaces or the app restarts, even a browser with one window on 1 and another on 3. Launching an app whose window lives elsewhere takes you there.
- **Almost no config**: four settings under the grid, and one menu bar item with the current workspace number and a little icon: a window with eyes, a blob, a flower whose highlighted petal is the workspace, or a ring.
- **See where everything is**: click the icon for a grid of the workspaces with their apps (up to eight per workspace, a small number on those with several windows there), click one to go there. The current workspace is in your accent color and the empty ones are just an outline. Keep `⌃` held after `⌃N` and the same grid shows up in the middle of the screen, like Cmd-Tab, small, medium or large as you like. Drag an app onto another workspace to send its windows there, or onto another app of its own to reorder them. Under the grid: how many workspaces, the size of the grid shown with `⌃` held, the menu bar icon and open at login, then one line with **Shortcuts** (unfolds the list of them), the version and its update, and Quit. A right click opens the same grid.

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

On first launch macOS asks for Accessibility access: grant it and the app starts on its own. Click the icon, then **Open at login** under the grid, to start it with your session.

Releases are all signed with the same key, so an update keeps the Accessibility grant. Coming from 0.1.9 or earlier, or after building it yourself (`./bundle.sh` signs ad hoc), macOS no longer recognises the app: remove it from the Accessibility list (or run `tccutil reset Accessibility io.github.te-o-o-o.wrkspaces`) and grant it again.

## Usage

| Shortcut | Action |
|---|---|
| `⌃1` … `⌃9` | go to workspace N; again to pick one of its apps: a quick double tap is the second, `⌃` held shows the grid |
| `⌃⇧1` … `⌃⇧9` | take the focused window to workspace N, and go there with it |
| `⌃` or `⌃⇧` + keypad `1` … `9` | same as above, from the numeric keypad |

<p align="center"><img src="docs/hold.jpg" width="560" alt="The bigger grid shown while ⌃ is held: the current workspace in pink with its picked app ringed, each workspace with the icons of its apps"></p>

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

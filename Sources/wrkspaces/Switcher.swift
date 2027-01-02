import AppKit
import Carbon.HIToolbox
import WrkspacesCore

/// One app shown in a grid tile: its icon, its pid to move it when dragged, and how many
/// windows it has there.
struct AppIcon {
    let pid: pid_t
    let icon: NSImage
    let windows: Int
}

/// Grid of the nine workspaces with their apps. Shown while ⌃ stays held after a workspace
/// shortcut (like Cmd-Tab), or from the menu bar icon. No fade: it appears and goes at once.
// Private, like _AXUIElementGetWindow: macOS only lets the active app set the cursor, and the
// grid must not take the focus. If Apple drops it, only the drag cursors are lost.
@_silgen_name("_CGSDefaultConnection") private func _CGSDefaultConnection() -> Int32
@_silgen_name("CGSSetConnectionProperty") private func CGSSetConnectionProperty(_: Int32, _: Int32, _: CFString, _: CFTypeRef) -> Int32

final class Switcher {
    private let panel: NSPanel
    let grid = GridView(frame: NSRect(x: 0, y: 0, width: 300, height: 300))  // sized by fit() on show
    private var poll: Timer?
    private var outsideClick: Any?
    private var escape: EventHotKeyRef?
    var onReleaseOnApp: ((pid_t) -> Void)?  // ⌃ released with an app selected

    var isVisible: Bool { panel.isVisible }

    init() {
        panel = NSPanel(contentRect: grid.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.animationBehavior = .none
        panel.acceptsMouseMovedEvents = true
        let cid = _CGSDefaultConnection()
        _ = CGSSetConnectionProperty(cid, cid, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = grid
    }

    /// Centered, gone when ⌃ is released; while ⌃ stays held, click or drag like in `showBelow`.
    func showWhileControlHeld(_ apps: [[AppIcon]], current: Int) {
        update(apps, current: current)
        guard !panel.isVisible else { return }
        grid.showsIcons = false
        grid.fit()
        if let screen = NSScreen.main {
            panel.setFrameOrigin(NSPoint(x: screen.frame.midX - panel.frame.width / 2, y: screen.frame.midY - panel.frame.height / 2))
        }
        panel.orderFrontRegardless()
        // ponytail: polls ⌃ at 20 Hz while visible instead of a global flagsChanged monitor.
        poll = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            guard let self, !NSEvent.modifierFlags.contains(.control) else { return }
            let picked = grid.selected
            hide()
            if let picked { onReleaseOnApp?(picked) }
        }
    }

    /// Under the menu bar icon, with the settings below the grid: click a workspace
    /// to go there, anywhere outside or Esc to close.
    func showBelow(_ anchor: NSRect, _ apps: [[AppIcon]], current: Int) {
        update(apps, current: current)
        grid.showsIcons = true
        grid.fit()
        var x = anchor.midX - panel.frame.width / 2
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(anchor.origin) }) {
            x = min(max(x, screen.visibleFrame.minX + 8), screen.visibleFrame.maxX - panel.frame.width - 8)
        }
        panel.setFrameOrigin(NSPoint(x: x, y: anchor.minY - panel.frame.height - 6))
        panel.orderFrontRegardless()
        // The panel never has the keyboard: Esc is a shortcut (id 0) while it is open, and only then,
        // so that it does not reach the app behind and works there again once closed.
        if escape == nil {
            RegisterEventHotKey(UInt32(kVK_Escape), 0, hotKeyID(0), GetApplicationEventTarget(), 0, &escape)
        }
        // A global monitor only sees clicks in other apps: exactly "outside the grid". The menu
        // bar icon counts as another app here, so skip it: its own click toggles the grid, and
        // closing on mouse down would reopen it on mouse up.
        outsideClick = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            if !anchor.contains(NSEvent.mouseLocation) { self?.hide() }
        }
    }

    func hide() {
        poll?.invalidate()
        poll = nil
        if let m = outsideClick { NSEvent.removeMonitor(m) }
        outsideClick = nil
        if let escape { UnregisterEventHotKey(escape) }
        escape = nil
        grid.leave()
        grid.selected = nil
        grid.welcome = nil
        panel.orderOut(nil)
    }

    func update(_ apps: [[AppIcon]], current: Int) {
        grid.apps = apps
        grid.current = current
        grid.needsDisplay = true
    }
}

final class GridView: NSView {
    /// The menu is read up close, the held grid at a glance: same drawing, two sizes. Radii are
    /// nested: a tile's is the panel's less the padding.
    struct Metrics {
        let tile: NSSize, gap: CGFloat, pad: CGFloat, radius: CGFloat
        let inset: CGFloat  // of the number in its tile
        let digit: CGFloat, icon: CGFloat, iconGap: CGFloat  // icon: the biggest that fits 2 rows of 4
        var tileRadius: CGFloat { radius - pad }
        static let menu = Metrics(tile: NSSize(width: 152, height: 102), gap: 8, pad: 12, radius: 22, inset: 10, digit: 13, icon: 32, iconGap: 3)
        static let held = [  // small, medium, large: about a third wider each time
            menu,
            Metrics(tile: NSSize(width: 200, height: 132), gap: 12, pad: 16, radius: 28, inset: 14, digit: 17, icon: 40, iconGap: 5),
            Metrics(tile: NSSize(width: 260, height: 172), gap: 16, pad: 20, radius: 36, inset: 18, digit: 22, icon: 52, iconGap: 7),
        ]
    }
    var m: Metrics { showsIcons ? .menu : Metrics.held[Self.heldSize] }

    static let sizeNames = ["Small", "Medium", "Large"]
    /// Which of `Metrics.held` the grid takes while ⌃ is held.
    static var heldSize: Int {
        get { min(max(UserDefaults.standard.object(forKey: "heldSize") as? Int ?? 1, 0), Metrics.held.count - 1) }
        set { UserDefaults.standard.set(newValue, forKey: "heldSize") }
    }

    static let appsPerTile = 8  // two rows of 4; more shows as "+N"
    static let rowHeight: CGFloat = 36  // a setting, and the footer
    static let shortcutHeight: CGFloat = 64  // a tile of the unfolded shortcuts
    // Vertical layout, top-down: tiles (3 per row, as many rows as workspaces need), then (from
    // the menu bar icon only) the settings, the shortcuts when unfolded, a separator and the
    // footer. The shortcuts open under their own line, which stays under the cursor.
    // On the first launch a line above the tiles says what just happened.
    var tilesTop: CGFloat { m.pad + (showsIcons && welcome != nil ? 30 : 0) }
    var rows: CGFloat { CGFloat(max(1, (apps.count + 2) / 3)) }
    var tilesBottom: CGFloat { tilesTop + m.tile.height * rows + m.gap * (rows - 1) }
    var settingsTop: CGFloat { tilesBottom + 10 }
    var separatorY: CGFloat { toggleRect.maxY + 6 + (Self.showsShortcuts ? 2 * Self.shortcutHeight + m.gap + 2 : 0) }
    var footerTop: CGFloat { separatorY + 5 }
    /// A shortcut is made of keys, SF Symbols or text, each on its cap, and of plain words.
    private enum Key { case symbol(String), cap(String), word(String) }
    private var shortcuts: [(String, [Key])] {
        let control = Key.symbol("control"), digit = Key.cap("1–\(apps.count)")
        return [("Go there", [control, digit]), ("Send a window", [control, .symbol("shift"), digit]), ("Previous window", [control, .cap(previousKey)]),
                ("See this grid", [.word("hold"), control]), ("Pick an app", [control, digit, .word("again")]), ("Move an app", [.word("drag it")])]
    }
    var previousKey = "`"  // what the key left of 1 says

    /// Sizes the panel to what the grid shows. Its top stays put: the panel hangs from the menu bar.
    func fit() {
        guard let w = window else { return }
        let height = showsIcons ? footerTop + Self.rowHeight + 5 : tilesBottom + m.pad
        w.setFrame(NSRect(x: w.frame.minX, y: w.frame.maxY - height, width: m.pad * 2 + m.tile.width * 3 + m.gap * 2, height: height), display: true)
    }

    /// Whether the menu bar icon takes the colour picked for a moment on a switch.
    static var flashes: Bool {
        get { UserDefaults.standard.object(forKey: "flash") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "flash") }
    }

    static var showsShortcuts: Bool {
        get { UserDefaults.standard.bool(forKey: "showShortcuts") }
        set { UserDefaults.standard.set(newValue, forKey: "showShortcuts") }
    }

    var apps: [[AppIcon]] = [] {  // per workspace, in its fixed order
        didSet {
            let here = Set(apps.joined().map(\.pid))
            drawn = drawn.filter { here.contains($0.key.pid) }
        }
    }
    var current = 1
    var selected: pid_t?  // app of the current tile picked by ⌃N again or gone back to, focused when ⌃ is released
    var showsIcons = false
    /// The first launch: the windows were just sorted by type, or all kept on 1. Nil ever after.
    enum Welcome { case sorted, kept }
    var welcome: Welcome?
    var onKeepAll: (() -> Void)?
    var onPick: ((Int) -> Void)?
    var onPickIcon: ((IconStyle) -> Void)?
    // The footer line: "Shortcuts", "0.5.0 · <update action>" in the middle, "Quit".
    var version = ""
    var footerAction = ""  // "Check for updates", "Update to 0.3.1", "Checking…"
    var footerActionEnabled = false
    var footerAmber = false  // an update is out
    var onFooterAction: (() -> Void)?
    var openAtLogin: Bool?  // nil: not a real .app, the setting is not shown
    var onToggleLogin: (() -> Void)?
    var onFlashOn: (() -> Void)?  // just turned on: show what it does
    var onPickCount: ((Int) -> Void)?
    var onQuit: (() -> Void)?
    var onMoveApp: ((pid_t, Int, Int) -> Void)?  // pid, from, to
    var onReorderApp: ((pid_t, pid_t?, Int) -> Void)?  // pid, the app it now goes before (nil: last), workspace
    private var press: (tile: Int, app: Int?)?  // where the mouse went down in the tiles
    private var sliding = false  // the mouse went down on the size gauge
    private var dragAt: NSPoint?  // cursor while an app icon is dragged
    private var hover: NSPoint?  // cursor over the grid, to highlight what a click would hit

    // activeAlways: the panel never becomes key, so the default tracking would never fire.
    // inVisibleRect follows the view's size, so one area added once is enough.
    override func viewDidMoveToWindow() {
        guard window != nil, trackingAreas.isEmpty else { return }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    override func mouseMoved(with event: NSEvent) {
        hover = convert(event.locationInWindow, from: nil)
        updateCursor()
        needsDisplay = true
    }

    override func mouseExited(with _: NSEvent) { leave() }

    /// Also when the panel closes under the cursor, or the hand would stay.
    func leave() {
        guard hover != nil || dragAt != nil else { return }
        hover = nil
        NSCursor.arrow.set()
        needsDisplay = true
    }

    /// An open hand over an app icon says it can be dragged, a closed one while it is; a pointing
    /// one over what a click picks.
    private func updateCursor() {
        if dragAt != nil {
            NSCursor.closedHand.set()
        } else if let p = hover, let i = tile(at: p), apps[i].prefix(Self.appsPerTile).indices.contains(where: { appRect(i, $0).contains(p) }) {
            NSCursor.openHand.set()
        } else if let p = hover, tile(at: p) != nil || showsIcons && links.contains(where: { $0.contains(p) }) {
            NSCursor.pointingHand.set()
        } else {
            NSCursor.arrow.set()
        }
    }

    private func isHovered(_ r: NSRect) -> Bool { dragAt == nil && hover.map(r.contains) == true }

    override var isFlipped: Bool { true }  // workspace 1 top-left, like a numpad read top-down

    // The panel never becomes key, so the first click must count.
    override func acceptsFirstMouse(for _: NSEvent?) -> Bool { true }

    // A click on a tile picks it on mouse up; dragging one of its app icons onto another
    // tile moves that app there instead.
    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let i = tile(at: p) {
            press = (i, apps[i].prefix(Self.appsPerTile).indices.first { appRect(i, $0).contains(p) })
            return
        }
        guard showsIcons else { return }
        if canKeepAll, keepRect.contains(p) { return onKeepAll?() ?? () }
        if let style = IconStyle.allCases.first(where: { iconRect($0).contains(p) }) { onPickIcon?(style) }
        if let tint = Tint.allCases.first(where: { tintRect($0).contains(p) }) {
            Tint.saved = tint
            if Self.flashes { onFlashOn?() }  // the menu bar icon takes it too: shown at once
            needsDisplay = true
        }
        if sliderHit.contains(p) {
            sliding = true
            slide(to: p)
            return
        }
        // Return: the new count moves everything below the tiles, `p` no longer means the same.
        for (r, n) in [(minusRect, apps.count - 1), (plusRect, apps.count + 1)] where r.contains(p) {
            if Self.counts.contains(n) { onPickCount?(n) }
            return
        }
        if footerActionEnabled, actionRect.contains(p) { onFooterAction?() }
        if flashRect.contains(p) {
            Self.flashes.toggle()
            if Self.flashes { onFlashOn?() }
            needsDisplay = true
        }
        if openAtLogin != nil, loginRect.contains(p) { onToggleLogin?() }
        if quitRect.contains(p) { onQuit?() }
        if toggleRect.contains(p) {
            Self.showsShortcuts.toggle()
            fit()
            needsDisplay = true
        }
    }

    override func mouseDragged(with event: NSEvent) {
        if sliding { return slide(to: convert(event.locationInWindow, from: nil)) }
        guard press?.app != nil else { return }
        dragAt = convert(event.locationInWindow, from: nil)
        updateCursor()
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            press = nil
            sliding = false
            dragAt = nil
            hover = convert(event.locationInWindow, from: nil)
            updateCursor()
            needsDisplay = true
        }
        guard let press else { return }
        let p = convert(event.locationInWindow, from: nil)
        let target = tile(at: p)
        if let k = press.app, dragAt != nil, let target, target != press.tile {
            onMoveApp?(apps[press.tile][k].pid, press.tile + 1, target + 1)
        } else if let k = press.app, dragAt != nil, target == press.tile, let t = reorderSlot(at: p) {
            // It takes the place of the icon it is dropped on: before it going left, after it going right.
            let row = apps[press.tile]
            onReorderApp?(row[k].pid, t < k ? row[t].pid : row.indices.contains(t + 1) ? row[t + 1].pid : nil, press.tile + 1)
        } else if target == press.tile {
            // Released on its own tile, even after a jitter, is a click.
            onPick?(press.tile + 1)
        }
    }

    func tile(at p: NSPoint) -> Int? { apps.indices.first { tileRect($0).contains(p) } }

    /// While an app icon is dragged within its own tile: the other icon it is over, if any.
    private func reorderSlot(at p: NSPoint) -> Int? {
        guard let press, let k = press.app, tile(at: p) == press.tile else { return nil }
        return apps[press.tile].prefix(Self.appsPerTile).indices.first { $0 != k && appRect(press.tile, $0).insetBy(dx: -2, dy: -2).contains(p) }
    }

    /// The k-th app icon of tile i, in the middle of what the number leaves: one row up to 4 apps,
    /// two beyond, filled from the left, so the 5th app sits under the 1st. One size of icon,
    /// however many apps.
    func appRect(_ i: Int, _ k: Int) -> NSRect {
        let r = tileRect(i).insetBy(dx: m.inset, dy: m.inset), n = min(apps[i].count, Self.appsPerTile)
        let side = m.icon, column = side + m.iconGap, row = column - 1
        let width = CGFloat(min(n, 4)) * column - m.iconGap, height = CGFloat((n - 1) / 4) * row + side
        return NSRect(x: r.midX - width / 2 + CGFloat(k % 4) * column, y: (r.minY + m.digit + r.maxY - height) / 2 + 2 + CGFloat(k / 4) * row,
                      width: side, height: side)
    }

    /// macOS icons carry a transparent margin of about 8 %.
    static let iconMargin: CGFloat = 0.08

    private struct Drawn: Hashable { let pid: pid_t, side: CGFloat }
    private var drawn: [Drawn: NSImage] = [:]
    private var drawnSince = Date()

    /// Scaling an app's icon down takes 0.2 to 0.5 ms, for each one on each move of the mouse: kept
    /// at the size and in the pixels drawn.
    // ponytail: an icon that changes while its app runs (Calendar's day, a tinted style) is up to an hour late.
    private func drawIcon(_ app: AppIcon, in r: NSRect, fraction: CGFloat = 1) {
        if drawnSince.timeIntervalSinceNow < -3600 { (drawn, drawnSince) = ([:], Date()) }
        let key = Drawn(pid: app.pid, side: r.width), px = Int(r.width * 2)
        if drawn[key] == nil, let space = CGColorSpace(name: CGColorSpace.displayP3),
           let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
            NSGraphicsContext.current?.imageInterpolation = .high
            app.icon.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
            NSGraphicsContext.restoreGraphicsState()
            drawn[key] = c.makeImage().map { NSImage(cgImage: $0, size: r.size) }
        }
        (drawn[key] ?? app.icon).draw(in: r, from: .zero, operation: .sourceOver, fraction: fraction, respectFlipped: true, hints: nil)
    }

    /// Around what shows of an icon, `d` points out of it.
    private func ring(_ icon: NSRect, _ d: CGFloat) -> NSBezierPath {
        let r = icon.insetBy(dx: icon.width * Self.iconMargin - d, dy: icon.width * Self.iconMargin - d)
        return NSBezierPath(roundedRect: r, xRadius: icon.width * 0.2 + d, yRadius: icon.width * 0.2 + d)
    }

    static let counts = 2...maxWorkspaces
    static let text = NSFont.systemFont(ofSize: 13), small = NSFont.systemFont(ofSize: 12)
    func textWidth(_ s: String) -> CGFloat { ceil((s as NSString).size(withAttributes: [.font: Self.text]).width) }

    private var left: CGFloat { m.pad + 8 }
    private var right: CGFloat { bounds.width - m.pad - 8 }
    private func settingRect(_ row: Int) -> NSRect {
        NSRect(x: left, y: settingsTop + CGFloat(row) * Self.rowHeight, width: right - left, height: Self.rowHeight)
    }
    /// A control at the right end of a setting.
    private func control(_ row: Int, _ width: CGFloat, _ height: CGFloat) -> NSRect {
        NSRect(x: right - width, y: settingRect(row).midY - height / 2, width: width, height: height)
    }
    var stepperRect: NSRect { control(0, 80, 24) }
    var minusRect: NSRect { NSRect(x: stepperRect.minX, y: stepperRect.minY, width: 30, height: 24) }
    var plusRect: NSRect { NSRect(x: stepperRect.maxX - 30, y: stepperRect.minY, width: 30, height: 24) }
    /// The size gauge: as wide as the icon picker below it, one stop per size.
    var sliderRect: NSRect { control(1, pickerRect.width, 24) }
    var sliderHit: NSRect { sliderRect.insetBy(dx: -6, dy: -6) }
    func stop(_ k: Int) -> NSPoint {
        let r = sliderRect.insetBy(dx: 9, dy: 0)
        return NSPoint(x: r.minX + r.width * CGFloat(k) / CGFloat(Metrics.held.count - 1), y: r.midY)
    }
    private func slide(to p: NSPoint) {
        Self.heldSize = Metrics.held.indices.min { abs(stop($0).x - p.x) < abs(stop($1).x - p.x) } ?? 1
        needsDisplay = true
    }
    var pickerRect: NSRect { control(2, CGFloat(IconStyle.allCases.count) * 34 + 2, 28) }
    func iconRect(_ style: IconStyle) -> NSRect {
        let k = CGFloat(IconStyle.allCases.firstIndex(of: style)!)
        return NSRect(x: pickerRect.minX + 2 + k * 34, y: pickerRect.minY + 2, width: 32, height: 24)
    }
    func tintRect(_ tint: Tint) -> NSRect {
        let k = CGFloat(Tint.allCases.count - Tint.allCases.firstIndex(of: tint)!), x = right + 4 - k * 26, y = settingRect(3).midY - 13
        return tint == .system ? NSRect(x: x - 56, y: y, width: 78, height: 26) : NSRect(x: x, y: y, width: 26, height: 26)
    }
    var flashRect: NSRect { settingRect(4) }  // the whole line: easier to aim at than the switch
    var loginRect: NSRect { settingRect(5) }
    var toggleRect: NSRect { settingRect(openAtLogin == nil ? 5 : 6) }
    /// Two lines of three, each as wide as the workspace above.
    private func shortcutRect(_ k: Int) -> NSRect {
        NSRect(x: m.pad + CGFloat(k % 3) * (m.tile.width + m.gap), y: toggleRect.maxY + CGFloat(k / 3) * (Self.shortcutHeight + m.gap),
               width: m.tile.width, height: Self.shortcutHeight)
    }

    private var windowCount: Int { apps.joined().reduce(0) { $0 + $1.windows } }
    private var canKeepAll: Bool { welcome == .sorted && windowCount > 0 }
    private var welcomeRect: NSRect { NSRect(x: left, y: m.pad - 2, width: right - left, height: 24) }
    private var keepRect: NSRect {
        let w = textWidth("Keep all on 1")
        return NSRect(x: right - w, y: welcomeRect.minY, width: w, height: welcomeRect.height)
    }
    private var welcomeText: String {
        let n = windowCount
        if n == 0 { return "No window found. Open an app and it shows up here." }
        return "\(n) window\(n == 1 ? "" : "s") \(welcome == .kept ? "on 1" : "sorted by type"). Drag an app to move it."
    }

    private func footerRect(_ x: CGFloat, _ s: String) -> NSRect { NSRect(x: x, y: footerTop, width: textWidth(s), height: Self.rowHeight) }
    var quitRect: NSRect { footerRect(right - textWidth("Quit"), "Quit") }
    private var versionLabel: String { version + "  ·  " }
    var versionRect: NSRect { footerRect(left, versionLabel) }
    var actionRect: NSRect { footerRect(versionRect.maxX, footerAction) }
    var links: [NSRect] {
        (canKeepAll ? [keepRect] : []) + [quitRect, toggleRect, sliderHit, flashRect] + (openAtLogin == nil ? [] : [loginRect]) + (footerActionEnabled ? [actionRect] : []) + IconStyle.allCases.map(iconRect) + Tint.allCases.map(tintRect)
            + (Self.counts.contains(apps.count - 1) ? [minusRect] : []) + (Self.counts.contains(apps.count + 1) ? [plusRect] : [])
    }

    func tileRect(_ i: Int) -> NSRect {
        NSRect(x: m.pad + CGFloat(i % 3) * (m.tile.width + m.gap), y: tilesTop + CGFloat(i / 3) * (m.tile.height + m.gap),
               width: m.tile.width, height: m.tile.height)
    }

    // Opaque colours: a blur turns light grey over a bright wallpaper or a white page and the
    // numbers fade. These read the same whatever is behind.
    /// Sheets of paper, after the app icon: pale by day, blue-grey by night, as macOS is light or dark.
    /// Greyed blues, to go with any wallpaper, and no colour but those of the app icons.
    enum Ink {
        static func rgb(_ day: Int, _ night: Int) -> NSColor {
            NSColor(name: nil) { look in
                let hex = look.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? night : day
                return NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
            }
        }
        static let panel = rgb(0xD5DEE9, 0x242A35), edge = rgb(0xE6ECF4, 0x465267)  // edge: seen on a black wallpaper
        static let tile = rgb(0xFAFCFE, 0x384253), tileHover = rgb(0xEAF0F7, 0x465167), emptyHover = rgb(0xDFE7F0, 0x2C3341)
        static var current: NSColor { Tint.saved.fill }  // also what is on in the settings
        static let onCurrent = NSColor.white
        static let line = rgb(0xB6C4D5, 0x4B576B), picked = rgb(0xB4C3D6, 0x63718A)
        static let text = rgb(0x33435A, 0xE3E9F2), dim = rgb(0x50617A, 0xADB9CB), faint = rgb(0x6B7C94, 0x8592A6)
        static let key = rgb(0xD3DDE8, 0x505D72)  // a key's cap on a tile
        static let strong = rgb(0x1B2739, 0xFFFFFF), tag = rgb(0x5C7496, 0xC3D0E2), onTag = rgb(0xFFFFFF, 0x242A35)
        static var onWhite: NSColor { Tint.saved == .system ? Tint.accent(1 / 2, over: 0x1B2739) : rgb(0x3F5271, 0x3F5271) }
        static let amber = rgb(0x8F5300, 0xF5A524)  // `updateAmber`, darker by day to be read
    }

    /// The colour of the current workspace, picked under the grid. By default macOS's accent colour,
    /// half of it over the slate of the tiles by night: pure, white fades on yellow (1.6:1), green and
    /// orange; this way it is 3.3:1 at worst. Or pearl, or a pastel of the same blues. None lighter:
    /// what is drawn over it, the ring of the app picked first, is white.
    enum Tint: String, CaseIterable {
        case system, pearl, pastel, sky, lagoon

        static func accent(_ part: CGFloat, over hex: Int) -> NSColor {
            let base = Ink.rgb(hex, hex).usingColorSpace(.sRGB)!
            return NSColor.controlAccentColor.usingColorSpace(.sRGB).flatMap { base.blended(withFraction: part, of: $0) } ?? base
        }

        static var saved: Tint {
            get { UserDefaults.standard.string(forKey: "tint").flatMap(Tint.init) ?? .system }
            set { UserDefaults.standard.set(newValue.rawValue, forKey: "tint") }
        }

        var fill: NSColor {
            switch self {
            case .pearl: Ink.rgb(0x3F5271, 0x54739F)
            case .pastel: Ink.rgb(0x7F9DCA, 0x7F9DCA)
            case .sky: Ink.rgb(0x69A4C1, 0x69A4C1)
            case .lagoon: Ink.rgb(0x5FAAAE, 0x5FAAAE)
            case .system: Self.accent(1 / 2, over: 0x384253)
            }
        }
    }

    private func fill(_ r: NSRect, _ radius: CGFloat, _ color: NSColor) {
        color.setFill()
        NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill()
    }

    /// One line of text, centred on the height of `r`, cut with "…" when too long.
    private func write(_ s: String, in r: NSRect, _ font: NSFont, _ color: NSColor, _ align: NSTextAlignment = .left) {
        let p = NSMutableParagraphStyle()
        p.alignment = align
        p.lineBreakMode = .byTruncatingTail
        let style: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: p]
        let h = ceil((s as NSString).size(withAttributes: style).height)
        (s as NSString).draw(in: NSRect(x: r.minX, y: r.midY - h / 2, width: r.width, height: h), withAttributes: style)
    }

    /// How many windows an app has there, from two up: ⌘` goes through them. A flat tag astride the
    /// bottom of the ring, drawn or not: on the app picked, tag and ring make one white shape.
    private func drawCount(_ n: Int, under icon: NSRect, on tile: NSColor, isCurrent: Bool, ringed: Bool) {
        let z = icon.width / 40, font = NSFont.monospacedDigitSystemFont(ofSize: max(9 * z, 8), weight: .bold), h = max(12 * z, 10)
        let w = max(18 * z, ceil(("\(n)" as NSString).size(withAttributes: [.font: font]).width) + 8 * z)
        let tag = NSRect(x: icon.midX - w / 2, y: icon.maxY + 1.5 - h / 2, width: w, height: h)
        if !ringed { fill(tag.insetBy(dx: -1, dy: -1), h / 3 + 1, tile) }  // off the icon below, close in two rows
        fill(tag, h / 3, isCurrent ? Ink.onCurrent : Ink.tag)
        write("\(n)", in: tag, font, isCurrent ? Ink.onWhite : Ink.onTag, .center)
    }

    private func drawTile(_ i: Int) {
        let icons = apps[i], r = tileRect(i), isCurrent = i + 1 == current
        let mark = isCurrent ? Ink.onCurrent : Ink.text  // what is drawn over the tile
        if isCurrent {
            fill(r, m.tileRadius, Ink.current)
        } else if !icons.isEmpty {
            fill(r, m.tileRadius, isHovered(r) ? Ink.tileHover : Ink.tile)
        } else {  // empty: an outline, so that the busy ones stand out
            if isHovered(r) { fill(r, m.tileRadius, Ink.emptyHover) }
            Ink.line.setStroke()
            NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: m.tileRadius - 0.5, yRadius: m.tileRadius - 0.5).stroke()
        }
        let digit = NSFont.monospacedDigitSystemFont(ofSize: m.digit, weight: .bold)
        let top = NSRect(x: r.minX + m.inset, y: r.minY + m.inset - 2, width: r.width - 2 * m.inset, height: m.digit)
        write("\(i + 1)", in: top, digit, isCurrent ? Ink.onCurrent : icons.isEmpty ? Ink.faint : Ink.text)
        if icons.count > Self.appsPerTile {
            write("+\(icons.count - Self.appsPerTile)", in: top, .systemFont(ofSize: 11, weight: .medium), isCurrent ? Ink.onCurrent : Ink.dim, .right)
        }
        if let p = dragAt, tile(at: p) == i, i != press?.tile {
            mark.withAlphaComponent(0.6).setStroke()
            let box = NSBezierPath(roundedRect: r.insetBy(dx: 1, dy: 1), xRadius: m.tileRadius - 1, yRadius: m.tileRadius - 1)
            box.lineWidth = 2
            box.stroke()
        }
        for k in icons.prefix(Self.appsPerTile).indices {
            let at = appRect(i, k)
            if isCurrent, icons[k].pid == selected {
                mark.setStroke()
                let picked = ring(at, at.width * Self.iconMargin + 1.5)  // a little off the icon: white on white would not show
                picked.lineWidth = 3
                picked.stroke()
            } else if isHovered(at) {
                mark.withAlphaComponent(0.2).setFill()
                ring(at, 3).fill()
            }
            if let p = dragAt, press?.tile == i, reorderSlot(at: p) == k {
                mark.withAlphaComponent(0.6).setStroke()
                let slot = ring(at, 2)
                slot.lineWidth = 2
                slot.stroke()
            }
            let dragged = dragAt != nil && press?.tile == i && press?.app == k
            drawIcon(icons[k], in: at, fraction: dragged ? 0.3 : 1)
        }
        // After all the icons: in two rows, a ring or an icon of the second would cover the tags of the first.
        for k in icons.prefix(Self.appsPerTile).indices where icons[k].windows > 1 && !(dragAt != nil && press?.tile == i && press?.app == k) {
            drawCount(icons[k].windows, under: appRect(i, k), on: isCurrent ? Ink.current : isHovered(r) ? Ink.tileHover : Ink.tile,
                      isCurrent: isCurrent, ringed: isCurrent && icons[k].pid == selected)
        }
    }

    override func draw(_: NSRect) {
        fill(bounds, m.radius, Ink.edge)
        fill(bounds.insetBy(dx: 1, dy: 1), m.radius - 1, Ink.panel)
        for i in apps.indices { drawTile(i) }
        if showsIcons { drawSettings() }
        if let p = dragAt, let press, let k = press.app {
            let side = m.icon
            drawIcon(apps[press.tile][k], in: NSRect(x: p.x - side / 2, y: p.y - side / 2, width: side, height: side))
        }
    }

    private func drawSettings() {
        if welcome != nil {
            write(welcomeText, in: welcomeRect, Self.text, Ink.text)
            if canKeepAll { write("Keep all on 1", in: keepRect, Self.text, isHovered(keepRect) ? Ink.text : Ink.dim) }
        }
        write("Workspaces", in: settingRect(0), Self.text, Ink.text)
        fill(stepperRect, 7, Ink.tile)
        write("\(apps.count)", in: stepperRect, .monospacedDigitSystemFont(ofSize: 13, weight: .semibold), Ink.text, .center)
        for (r, n) in [(minusRect, apps.count - 1), (plusRect, apps.count + 1)] {
            let on = Self.counts.contains(n)
            if on, isHovered(r) { fill(r, 7, Ink.picked) }
            let sign = NSBezierPath()
            sign.move(to: NSPoint(x: r.midX - 4.5, y: r.midY))
            sign.line(to: NSPoint(x: r.midX + 4.5, y: r.midY))
            if n > apps.count {
                sign.move(to: NSPoint(x: r.midX, y: r.midY - 4.5))
                sign.line(to: NSPoint(x: r.midX, y: r.midY + 4.5))
            }
            sign.lineWidth = 1.5
            sign.lineCapStyle = .round
            (on ? Ink.text : Ink.picked).setStroke()
            sign.stroke()
        }

        write("Size with ⌃ held", in: settingRect(1), Self.text, Ink.text)
        let ends = (stop(0), stop(Metrics.held.count - 1)), knob = stop(Self.heldSize)
        write(Self.sizeNames[Self.heldSize], in: NSRect(x: left, y: sliderRect.minY, width: sliderRect.minX - 12 - left, height: 24), Self.text, Ink.dim, .right)
        fill(NSRect(x: ends.0.x, y: knob.y - 2, width: ends.1.x - ends.0.x, height: 4), 2, Ink.line)
        for k in Metrics.held.indices { fill(NSRect(x: stop(k).x - 4, y: knob.y - 4, width: 8, height: 8), 4, Ink.picked) }
        fill(NSRect(x: knob.x - 9, y: knob.y - 9, width: 18, height: 18), 9, isHovered(sliderHit) || sliding ? Ink.strong : Ink.current)

        write("Menu bar icon", in: settingRect(2), Self.text, Ink.text)
        fill(pickerRect, 7, Ink.tile)
        for style in IconStyle.allCases {
            let r = iconRect(style), picked = style == IconStyle.saved
            if picked || isHovered(r) { fill(r, 5, picked ? Ink.picked : Ink.tileHover) }
            let icon = tinted(mascot(style, workspace: current, of: apps.count), picked ? Ink.strong : Ink.dim)
            icon.draw(in: NSRect(x: r.midX - 8, y: r.midY - 8, width: 16, height: 16), from: .zero, operation: .sourceOver, fraction: 1,
                        respectFlipped: true, hints: nil)
        }

        write("Color", in: settingRect(3), Self.text, Ink.text)
        for tint in Tint.allCases {
            let r = tintRect(tint).insetBy(dx: 2.75, dy: 2.75), picked = tint == Tint.saved
            if tint == .system {  // named: a dot alone is one more colour, and a ring of colours reads as a palette to open
                fill(r, r.height / 2, Ink.tile)
                write("System", in: NSRect(x: r.minX + 20, y: r.minY, width: r.width - 20, height: r.height), .systemFont(ofSize: 11.5, weight: .medium), Ink.text)
            }
            if picked || isHovered(tintRect(tint)) {
                (picked ? Ink.text : Ink.picked).setStroke()
                let around = NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2)
                around.lineWidth = 1.5
                around.stroke()
            }
            fill(NSRect(x: r.minX + 3.25, y: r.midY - 7, width: 14, height: 14), 7, tint.fill)
        }

        for (row, name, on) in [(4, "Flash on switch", Self.flashes), (5, "Open at login", openAtLogin)] as [(Int, String, Bool?)] {
            guard let on else { continue }
            write(name, in: settingRect(row), Self.text, Ink.text)
            let r = control(row, 34, 20)
            fill(r, 10, on ? Ink.current : isHovered(settingRect(row)) ? Ink.picked : Ink.line)
            fill(NSRect(x: on ? r.maxX - 18 : r.minX + 2, y: r.minY + 2, width: 16, height: 16), 8, on ? Ink.onCurrent : Ink.dim)
        }

        write("Shortcuts", in: toggleRect, Self.text, Ink.text)
        let tip = NSPoint(x: right - 7, y: toggleRect.midY), open = Self.showsShortcuts, chevron = NSBezierPath()
        chevron.move(to: open ? NSPoint(x: tip.x - 4.5, y: tip.y - 2.25) : NSPoint(x: tip.x - 1, y: tip.y - 4.5))
        chevron.line(to: open ? NSPoint(x: tip.x, y: tip.y + 2.25) : NSPoint(x: tip.x + 3.5, y: tip.y))
        chevron.line(to: open ? NSPoint(x: tip.x + 4.5, y: tip.y - 2.25) : NSPoint(x: tip.x - 1, y: tip.y + 4.5))
        chevron.lineWidth = 1.5
        chevron.lineCapStyle = .round
        chevron.lineJoinStyle = .round
        (isHovered(toggleRect) ? Ink.text : Ink.dim).setStroke()
        chevron.stroke()
        if open {
            for (k, (action, keys)) in shortcuts.enumerated() {
                let r = shortcutRect(k)
                fill(r, m.tileRadius, Ink.tile)
                drawKeys(keys, in: NSRect(x: r.minX, y: r.minY + 11, width: r.width, height: 22))
                write(action, in: NSRect(x: r.minX, y: r.minY + 38, width: r.width, height: 20), Self.small, Ink.text, .center)
            }
        }

        Ink.line.setFill()
        NSRect(x: left, y: separatorY, width: right - left, height: 1).fill()
        write(versionLabel, in: versionRect, Self.text, Ink.dim)
        write(footerAction, in: actionRect, Self.text, footerAmber ? Ink.amber : footerActionEnabled && isHovered(actionRect) ? Ink.text : Ink.dim)
        write("Quit", in: quitRect, Self.text, isHovered(quitRect) ? Ink.text : Ink.dim)
    }

    private func drawKeys(_ keys: [Key], in line: NSRect) {
        let capFont = NSFont.systemFont(ofSize: 12, weight: .medium), gap: CGFloat = 4
        let widths = keys.map { key -> CGFloat in
            switch key {
            case .symbol: 22
            case .cap(let s): ceil((s as NSString).size(withAttributes: [.font: capFont]).width) + 12
            case .word(let s): ceil((s as NSString).size(withAttributes: [.font: Self.small]).width) + 1
            }
        }
        var x = line.midX - (widths.reduce(0, +) + gap * CGFloat(keys.count - 1)) / 2
        for (key, width) in zip(keys, widths) {
            let r = NSRect(x: x, y: line.minY, width: width, height: line.height)
            x += width + gap
            if case .word(let s) = key {
                write(s, in: r, Self.small, Ink.dim)
                continue
            }
            fill(r, 6, Ink.key)
            if case .cap(let s) = key { write(s, in: r, capFont, Ink.text, .center) }
            guard case .symbol(let name) = key,  // the "⌃" of the text font is tiny
                  let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                      .withSymbolConfiguration(.init(pointSize: 11, weight: .semibold)) else { continue }
            tinted(symbol, Ink.text).draw(in: NSRect(x: r.midX - symbol.size.width / 2, y: r.midY - symbol.size.height / 2, width: symbol.size.width, height: symbol.size.height),
                                          from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
    }
}

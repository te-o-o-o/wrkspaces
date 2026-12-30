import AppKit
import Carbon.HIToolbox
import ServiceManagement
import WrkspacesCore

final class App: NSObject, NSApplicationDelegate {
    // Picked under the grid; 6 until then.
    static var savedCount: Int {
        get { UserDefaults.standard.object(forKey: "workspaces") as? Int ?? 6 }
        set { UserDefaults.standard.set(newValue, forKey: "workspaces") }
    }

    // Where every window was, saved for the next launch of wrkspaces or of its apps.
    static var savedPlaces: [Memo] {
        get { UserDefaults.standard.data(forKey: "places").flatMap { try? JSONDecoder().decode([Memo].self, from: $0) } ?? [] }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "places") }
    }

    // The grid order per workspace, by bundle id. Defaults keys must be strings.
    static var savedOrder: [Int: [String]] {
        get {
            let raw = UserDefaults.standard.dictionary(forKey: "order") as? [String: [String]] ?? [:]
            return Dictionary(uniqueKeysWithValues: raw.compactMap { k, v in Int(k).map { ($0, v) } })
        }
        set { UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: newValue.map { (String($0.key), $0.value) }), forKey: "order") }
    }

    var ws = Workspaces<CGWindowID>(count: App.savedCount)
    // Apps per workspace, in the order the grid shows. By bundle id, not pid, so a relaunched
    // app keeps its place.
    var appOrder = AppOrder<String>(App.savedOrder)
    var elements: [CGWindowID: AXUIElement] = [:]  // latest AX element of each window
    var saved: [CGWindowID: CGPoint] = [:]  // real position of each hidden window
    var lastSeen: [CGWindowID: CGPoint] = [:]  // last known position of each shown window
    var lastKey = Date.distantPast  // the last ⌃N, whatever it did
    var lastFocused: CGWindowID?  // the window in front at the last focus change
    var focusWatch: (pid: pid_t, observer: AXObserver)?  // tells when the app in front changes window
    var notOurs: Set<CGWindowID> = []  // on screen at the last read but not ours (dialogs, panels…)
    var places = Places(App.savedPlaces)  // remembered windows not back yet
    var snapshot: [CGWindowID: Memo] = [:]  // the live windows at the last remember()
    let startedAt = Date()
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let switcher = Switcher()
    let updater = Updater()
    // On the menu bar icon while an update is out. A subview, not drawn into the mascot, which
    // stays a template image that macOS tints for the menu bar.
    let updateDot = NSView()

    var started = false

    func applicationDidFinishLaunching(_: Notification) {
        setUpStatusItem()
        if AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary) {
            start()
            return
        }
        // Without access the icon still shows, with a menu that says what to do. macOS may
        // only report the grant to a fresh process: poll, and offer Relaunch for when it doesn't.
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [unowned self] timer in
            guard AXIsProcessTrusted() else { return }
            timer.invalidate()
            start()
        }
    }

    func start() {
        started = true
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.25)
        recoverStrays()
        refresh()
        setUpStatusItem()
        switcher.grid.onPick = { [unowned self] n in
            switcher.hide()
            switchTo(n)
        }
        // The grid stays open to show the app in its new place.
        switcher.grid.onMoveApp = { [unowned self] pid, from, to in
            moveApp(pid, from: from, to: to)
            switcher.update(overview(), current: ws.current)
        }
        // The grid stays open so the new icon can be seen next to the others.
        switcher.grid.onPickIcon = { [unowned self] style in
            IconStyle.saved = style
            updateStatusItem()
            switcher.grid.needsDisplay = true
        }
        switcher.grid.onReorderApp = { [unowned self] pid, before, n in
            appOrder.place(appKey(pid), before: before.map(appKey), in: n)
            switcher.update(overview(refreshing: false), current: ws.current)
        }
        switcher.onReleaseOnApp = { [unowned self] pid in focusApp(pid) }
        switcher.grid.onFooterAction = { [unowned self] in
            if updater.available != nil { update() } else { updater.check() }
        }
        switcher.grid.onPickCount = { [unowned self] n in setWorkspaceCount(n) }
        switcher.grid.onToggleLogin = { [unowned self] in toggleOpenAtLogin() }
        switcher.grid.onQuit = { [unowned self] in quit() }
        registerHotKeys { [unowned self] id in
            // All nine digits stay registered: those past the workspace count do nothing, so
            // changing the count needs no re-registering.
            guard Int(id) % 100 <= ws.count else { return }
            // A double tap carries on from the selected app, ⌃ released in between or not: ⌃1 ⌃1 is
            // the second app. Measured double taps: 120-300 ms apart; at 1 s, a separate press
            // nearly a second later carried on too, when it should start from the first app.
            let goingOn = Date().timeIntervalSince(lastKey) < 0.4
            lastKey = Date()
            // ⌃N on the workspace shown: only the selection moves, cycleApps draws it.
            if id < 100, Int(id) == ws.current { return cycleApps(goingOn: goingOn) }
            // Grid already up (⌃ still held): light the new tile before the windows move.
            // Drawn now rather than on the next pass, so it lights up before the windows move.
            if switcher.isVisible {  // ⌃⇧N follows the window there too
                switcher.grid.current = Int(id) % 100
                switcher.grid.display()
            }
            if id > 100 {
                moveFocused(to: Int(id) - 100)
            } else {
                switchTo(Int(id))
                // The first app is lit, as it is the one in front: ⌃N once more goes to the second.
                switcher.grid.selected = apps(in: ws.current).first
            }
            if switcher.isVisible {
                // Drawn from what is known: switchTo reads every window right after.
                switcher.update(overview(refreshing: false), current: ws.current)
                return
            }
            // Like Cmd-Tab: a quick tap shows nothing, keeping ⌃ held shows the grid.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [self] in
                // No read here: switchTo did it right after the switch.
                if NSEvent.modifierFlags.contains(.control) {
                    switcher.showWhileControlHeld(overview(refreshing: false), current: ws.current)
                }
            }
        }
        // Cmd-Tab or a Dock click onto a window parked elsewhere: follow it.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [unowned self] _ in
            followFocus()
            watchFrontmost()
        }
        watchFrontmost()
        // A launched app whose window is remembered on another workspace: go there with it.
        // Its windows show up over the next seconds, so look a few times.
        // ponytail: a window that takes longer gets parked on its workspace without following.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main
        ) { [unowned self] note in
            guard let pid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier else { return }
            for delay in [0.5, 1.5, 3.0] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [self] in followLaunched(pid) }
            }
        }
        // Saved on quit too; this covers a crash, a logout or a forced restart.
        Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [unowned self] _ in
            refresh()
            remember()
        }
        updateStatusItem()
        updater.start()
    }

    /// The focus landed on a window: if it lives on another workspace, go there. `inSameApp`:
    /// the app did not change (⌘`), so it may only have fallen back on that window.
    func followFocus(inSameApp: Bool = false) {
        let last = lastFocused
        lastFocused = focusedWindow()?.windowID
        guard let id = lastFocused, let n = ws.workspace(of: id), n != ws.current else { return }
        // The window in front was closed or minimized and its app passed the focus to one parked
        // elsewhere: nobody asked to leave, but typing must not go to a window out of sight.
        if inSameApp, id == last { return }  // the same news twice
        if inSameApp, let last, !onScreenWindowIDs().contains(last) || elements[last]?.stillOurs(onScreen: { true }) == false {
            return focusOrNothing(byRecency(ws.windows(in: ws.current).filter { $0 != last }, stacking: stackingOrder()).first)
        }
        switchTo(n, focusing: id)
    }

    /// macOS only announces a change of app: a change of window inside one comes from AX, app by
    /// app, so only the one in front is watched.
    func watchFrontmost() {
        // Never ourselves: AX would wait for an answer from the very thread that asks.
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier, pid != getpid(), focusWatch?.pid != pid else { return }
        if let old = focusWatch { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(old.observer), .defaultMode) }
        focusWatch = nil
        var observer: AXObserver?
        let changed: AXObserverCallback = { _, _, _, _ in
            // A closed or minimized window is still on screen when its app announces the next one:
            // look a bit later, to tell that from ⌘`.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                // Late news from a switch we just made would take us back where we came from.
                guard Date().timeIntervalSince(app.lastKey) > 0.4 else { return }
                app.followFocus(inSameApp: true)
            }
        }
        guard AXObserverCreate(pid, changed, &observer) == .success, let observer,
              AXObserverAddNotification(observer, AXUIElementCreateApplication(pid), kAXFocusedWindowChangedNotification as CFString, nil) == .success
        else { return }  // still launching: followLaunched tries again
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        focusWatch = (pid, observer)
    }

    func followLaunched(_ pid: pid_t) {
        watchFrontmost()
        refresh()
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              let id = focusedWindow()?.windowID, let n = ws.workspace(of: id), n != ws.current else { return }
        switchTo(n, focusing: id)
    }

    /// Lands on the workspace's first app, on its last used window. `focusing`: the window that
    /// brought us here (Cmd-Tab, AltTab, Dock, ⌃⇧N), which wins over it.
    func switchTo(_ n: Int, focusing target: CGWindowID? = nil) {
        guard n != ws.current else { return }
        // Reading every window first was most of a switch. Now only when the window server shows
        // one we do not know: opened since the last read, it must stay on the workspace it opened
        // on. Otherwise switch on what we know, and read once the new workspace is on screen.
        let fresh = !onScreenWindowIDs().subtracting(elements.keys).subtracting(notOurs).isEmpty
        if fresh { refresh() }
        let (hide, show) = ws.switchTo(n)
        // New windows first: they land behind the old ones (a move does not raise), which then
        // leave and uncover them. The other way round, the bare desktop flashes in between.
        show.forEach(unpark)
        hide.forEach(park)
        let first = apps(in: n).first  // the one in 1st place in the grid
        focusOrNothing(target ?? byRecency(show.filter { elements[$0]?.pid == first }, stacking: stackingOrder()).first)
        updateStatusItem()
        if !fresh { DispatchQueue.main.async { self.refresh() } }
    }

    /// ⌃N on the workspace already shown: select its next app in the grid, like Cmd-Tab.
    /// Nothing moves until ⌃ is released (`focusApp`).
    func cycleApps(goingOn: Bool) {
        // Mid-hold, step through the apps the grid already shows: reading every window again
        // through AX is what made each press lag.
        if switcher.isVisible {
            guard let pid = nextApp(switcher.grid.apps[ws.current - 1].map(\.pid), after: switcher.grid.selected) else { return }
            switcher.grid.selected = pid
            switcher.grid.display()
            return
        }
        refresh()
        // Each new hold starts from the first app, whatever is focused: the count stays the position.
        if !goingOn { switcher.grid.selected = nil }
        guard let pid = nextApp(apps(in: ws.current), after: switcher.grid.selected) else { return }
        switcher.grid.selected = pid
        switcher.showWhileControlHeld(overview(refreshing: false), current: ws.current)
    }

    /// ⌃ released on a selected app: its last used window on this workspace comes forward.
    func focusApp(_ pid: pid_t) {
        // No refresh: the ⌃N that showed the grid just read every window, and reading them again
        // on release, through a browser busy loading a page, was the lag before the app came forward.
        if let id = byRecency(ws.windows(in: ws.current).filter({ elements[$0]?.pid == pid }), stacking: stackingOrder()).first {
            focusOrNothing(id)
        }
    }

    /// ⌃⇧N: the window goes to workspace n and we follow it there. It never gets parked: it
    /// stays where it is on screen, the rest of n comes around it.
    func moveFocused(to n: Int) {
        refresh()
        guard let id = focusedWindow()?.windowID, ws.move(id, to: n) else { return }
        switchTo(n, focusing: id)
    }

    /// Dragged from the grid: every window of that app on workspace `from` goes to `n`.
    func moveApp(_ pid: pid_t, from: Int, to n: Int) {
        refresh()
        let ids = byRecency(ws.windows(in: from).filter { elements[$0]?.pid == pid }, stacking: stackingOrder())
        for id in ids where ws.move(id, to: n) { park(id) }  // left the visible workspace
        if n == ws.current {
            ids.forEach(unpark)
            focusOrNothing(ids.first)
        } else if from == ws.current {
            focusOrNothing(byRecency(ws.windows(in: ws.current), stacking: stackingOrder()).first)
        }
    }

    /// With no window left to focus, keystrokes would still go to the hidden one:
    /// take the focus ourselves, we have no window so typing goes nowhere.
    func focusOrNothing(_ id: CGWindowID?) {
        if let w = id.flatMap({ elements[$0] }) { focus(w) } else { NSApp.activate() }
    }

    func refresh() {
        let listed = windowServerIDs()
        guard !listed.isEmpty else { return }  // the window server not answering, not zero windows
        let (windows, busy) = allWindows(listed: listed)
        var found = windows.compactMap { w in w.windowID.map { ($0, w) } }
        // AX misses windows now and then: an app busy, or all of them while the Mac wakes up.
        // Forgotten, a window loses its workspace and its real place, and comes back on the
        // current one at the fallback position. So one AX did not list is kept while the window
        // server still has it, unless AX says it was minimized or went full screen. An app that
        // just timed out is not asked: two more reads per window, 0.25 s each, made switches crawl.
        // A closed window its app keeps for later (Amphetamine's settings) is still listed too,
        // but off screen, where a parked one never is, and its element is dead.
        // One we parked is kept whatever AX says: DBeaver (Java) lists 0 windows now and then,
        // and forgotten, its window came back at the fallback position.
        let read = Set(found.map(\.0))
        lazy var onScreen = Set(stackingOrder())
        // Each tab of a native tab bar (Ghostty, Finder) is a window of its own, and only the selected
        // one is listed and on screen. The others are not windows to anyone: kept, they were counted
        // in the grid, and stayed behind on the old workspace when their window moved. An app that
        // listed nothing (DBeaver) proves nothing, and neither does a hidden one.
        let answered = Set(windows.map(\.pid)).filter { NSRunningApplication(processIdentifier: $0)?.isHidden == false }
        found += elements.filter { id, w in
            !read.contains(id) && listed.contains(id) && (onScreen.contains(id) || !answered.contains(w.pid))
                && (saved[id] != nil || busy.contains(w.pid) || w.stillOurs { onScreen.contains(id) })
        }.map { ($0.key, $0.value) }
        let alive = Set(found.map(\.0))
        // Windows gone because their app quit: remembered, with the workspace they had just now,
        // so the app's next launch puts them back. A window closed in a running app is forgotten.
        for (id, w) in elements where !alive.contains(id) && NSRunningApplication(processIdentifier: w.pid) == nil {
            if var m = snapshot.removeValue(forKey: id) {
                m.workspace = ws.workspace(of: id) ?? m.workspace
                places.memos.append(m)
            }
        }
        var hasWindows = Set(found.filter { ws.workspace(of: $0.0) != nil }.map(\.1.pid))
        var restored: [CGWindowID: CGPoint] = [:]
        var inCorner: [CGWindowID] = []  // new windows that opened in the parking corner
        elements = Dictionary(found, uniquingKeysWith: { first, _ in first })
        // In the order AX lists them, not the dictionary's: it sets the order of new arrivals.
        let elsewhere = ws.sync(found.map(\.0)) { id in
            guard let w = elements[id] else { return nil }
            let frame = CGRect(origin: w.position ?? .zero, size: w.size ?? .zero)
            if isHidden(frame.origin, screens: screens) { inCorner.append(id) }
            guard let app = bundleID(w.pid) else { return nil }
            defer { hasWindows.insert(w.pid) }
            guard let m = places.claim(app: app, window: id, title: w.title, frame: frame,
                                       restoring: isRestoring(w.pid), appHasOtherWindows: hasWindows.contains(w.pid)) else { return nil }
            restored[id] = m.frame.origin
            return m.workspace
        }
        saved = saved.filter { elements[$0.key] != nil }
        notOurs = onScreenWindowIDs().subtracting(elements.keys)
        // Read here, after a switch and off its path, so parking never has to wait for an answer.
        lastSeen = lastSeen.filter { elements[$0.key] != nil }
        for id in ws.windows(in: ws.current) where saved[id] == nil {
            guard let w = elements[id], !busy.contains(w.pid), let p = w.position(within: 0.05), !isHidden(p, screens: screens) else { continue }
            lastSeen[id] = p
        }
        for id in elsewhere {
            park(id)
            // Back to its place from before, not where it reopened (the fallback, after a crash).
            if let p = restored[id], !isHidden(p, screens: screens) { saved[id] = p }
        }
        // Its app quit while the window was parked, saved the corner as its place (FileZilla) and
        // reopened it there, on the workspace shown: nothing else would bring it back.
        for id in inCorner where ws.workspace(of: id) == ws.current {
            let p = restored[id].flatMap { isHidden($0, screens: screens) ? nil : $0 }
            elements[id]?.setPosition(p ?? fallbackPosition())
        }
    }

    /// Just launched, or wrkspaces just started: its windows are coming back from a relaunch.
    func isRestoring(_ pid: pid_t) -> Bool {
        let launched = NSRunningApplication(processIdentifier: pid)?.launchDate ?? .distantPast
        return Date().timeIntervalSince(max(launched, startedAt)) < 60
    }

    func bundleID(_ pid: pid_t) -> String? { NSRunningApplication(processIdentifier: pid)?.bundleIdentifier }

    /// The grid's key for an app: its bundle id, which survives a relaunch, unlike its pid.
    func appKey(_ pid: pid_t) -> String { bundleID(pid) ?? "pid \(pid)" }

    /// Saves every window's place. Lowest workspace first: an app reopening one blank window
    /// takes the first memo of its app.
    func remember() {
        snapshot = [:]
        for n in 1...ws.count {
            for id in ws.windows(in: n) {
                guard let w = elements[id], let app = bundleID(w.pid) else { continue }
                // Parked: where it really is. Shown: where the refresh just before saw it, so a slow
                // app is not asked again; only a window never seen yet is.
                let origin = saved[id] ?? lastSeen[id] ?? w.position ?? .zero
                snapshot[id] = Memo(app: app, window: id, title: w.title, frame: CGRect(origin: origin, size: w.size ?? .zero), workspace: n)
            }
        }
        // Memos nobody claimed: kept for apps not running (back at their next launch) or still
        // restoring; those of a settled running app are windows it no longer opens.
        let settled = Set(NSWorkspace.shared.runningApplications.filter { !isRestoring($0.processIdentifier) }.compactMap(\.bundleIdentifier))
        places.memos.removeAll { settled.contains($0.app) }
        let live = (1...ws.count).flatMap { ws.windows(in: $0) }.compactMap { snapshot[$0] }
        App.savedPlaces = places.memos + live
        // An app without a bundle id is keyed by its pid, which means nothing once it quits.
        App.savedOrder = appOrder.order.mapValues { $0.filter { !$0.hasPrefix("pid ") } }
    }

    func park(_ id: CGWindowID) {
        guard let w = elements[id] else { return }
        // An app slow to answer (DBeaver: 0.2 s, or no answer at all) held up the switch: past 50 ms
        // its window is taken to be where it was last seen, only wrong if it was moved since.
        if let p = w.position(within: 0.05) ?? lastSeen[id], !isHidden(p, screens: screens) { saved[id] = p }
        w.setPosition(hiddenCorner(screens: screens))
    }

    /// A window with no saved place was never parked (one followed by ⌃⇧N): leave it where it
    /// is, unless it sits in the corner anyway.
    func unpark(_ id: CGWindowID) {
        guard let w = elements[id] else { return }
        if let p = saved.removeValue(forKey: id) {
            lastSeen[id] = p
            w.setPosition(p)
        } else if let p = w.position, isHidden(p, screens: screens) {
            w.setPosition(fallbackPosition())
        }
    }

    /// Windows left in the corner by a crash: bring them back before anything else.
    func recoverStrays() {
        for w in allWindows().windows {
            if let p = w.position, isHidden(p, screens: screens) { w.setPosition(fallbackPosition()) }
        }
    }

    @objc func quit() { NSApp.terminate(nil) }

    /// Every way out comes here: our Quit, a signal, but also a Quit Apple event (`osascript`,
    /// logout, shutdown), which never calls `quit()`. Left parked, the windows would be taken
    /// for a crash's strays at the next launch and land at the fallback position.
    func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
        refresh()
        if started { remember() }  // before the windows come back: parked ones are still known as such
        saved.forEach { elements[$0.key]?.setPosition($0.value) }
        recoverStrays()  // anything still parked that we lost track of
        return .terminateNow
    }

    // MARK: menu bar

    func setUpStatusItem() {
        item.button?.imagePosition = .imageLeft
        // Monospaced digits so the item does not change width from 1 to 9.
        item.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        item.button?.target = self
        item.button?.action = #selector(statusItemClicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        updateDot.wantsLayer = true
        updateDot.layer?.backgroundColor = updateAmber.cgColor
        updateDot.layer?.cornerRadius = 3.5
        updater.onChange = { [unowned self] in
            updateStatusItem()
            refreshFooter()
        }
        updateStatusItem()
        refreshFooter()
    }

    func updateStatusItem() {
        item.button?.image = mascot(IconStyle.saved, workspace: ws.current, of: ws.count)
        item.button?.title = started ? "\(ws.current)" : "!"
        updateDot.removeFromSuperview()
        guard updater.available != nil, let button = item.button,
              let r = (button.cell as? NSButtonCell)?.imageRect(forBounds: button.bounds) else { return }
        updateDot.frame = NSRect(x: r.maxX - 5, y: button.isFlipped ? r.minY : r.maxY - 7, width: 7, height: 7)
        button.addSubview(updateDot)
    }

    /// The footer under the grid: the version, the one update action that fits, open at login.
    func refreshFooter() {
        let u = updater, grid = switcher.grid
        grid.version = "wrkspaces v\(u.version)"
        (grid.footerAction, grid.footerActionEnabled, grid.footerAmber) =
            if let r = u.available {
                u.installing ? ("Updating to \(r.version)…", false, true)
                    : u.canReplace ? ("Update to \(r.version)", true, true) : ("\(r.version): move to Applications", false, true)
            } else if u.requirement == nil {
                ("local build, no updates", false, false)
            } else if u.checking {
                ("Checking…", false, false)
            } else if let worked = u.lastCheckWorked {
                (worked ? "Up to date" : "Could not check, try again", true, false)  // a click checks again
            } else {
                ("Check for updates", true, false)
            }
        // Login items need a real .app: hidden under `swift run`.
        grid.openAtLogin = Bundle.main.bundleIdentifier == nil ? nil : SMAppService.mainApp.status == .enabled
        grid.needsDisplay = true
    }

    /// Either click toggles the grid under the icon: everything else sits in its footer.
    @objc func statusItemClicked() {
        if !started {
            let menu = NSMenu()
            menu.addItem(withTitle: "wrkspaces needs Accessibility access", action: nil, keyEquivalent: "")
            menu.addItem(withTitle: "Open Accessibility Settings…", action: #selector(openAccessibilitySettings), keyEquivalent: "").target = self
            if Bundle.main.bundleIdentifier != nil {
                menu.addItem(withTitle: "Relaunch wrkspaces", action: #selector(relaunch), keyEquivalent: "").target = self
            }
            menu.addItem(.separator())
            menu.addItem(withTitle: "Quit wrkspaces", action: #selector(quit), keyEquivalent: "q").target = self
            item.menu = menu
            item.button?.performClick(nil)
            item.menu = nil
        } else if switcher.isVisible {
            switcher.hide()
        } else if let anchor = item.button?.window?.frame {
            refreshFooter()  // open at login may have changed in System Settings
            switcher.showBelow(anchor, overview(), current: ws.current)
        }
    }

    @objc func openAccessibilitySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    /// A new process sees the freshly granted access; this one may never.
    @objc func relaunch() {
        let sh = Process()
        sh.executableURL = URL(fileURLWithPath: "/bin/sh")
        sh.arguments = ["-c", "sleep 0.5; open \"$0\"", Bundle.main.bundlePath]
        try? sh.run()
        NSApp.terminate(nil)
    }

    @objc func update() {
        updater.install { [unowned self] in quit() }
    }

    /// Fewer workspaces bring the windows of the dropped ones onto the new last one.
    func setWorkspaceCount(_ n: Int) {
        guard n != ws.count else { return }
        refresh()
        ws.setCount(n).forEach(unpark)
        App.savedCount = ws.count
        updateStatusItem()
        // New tiles: the panel grows or shrinks downwards.
        if switcher.isVisible {
            switcher.update(overview(refreshing: false), current: ws.current)
            switcher.grid.fit()
        }
    }

    func toggleOpenAtLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() } else { try service.register() }
        } catch {
            NSLog("wrkspaces: open at login: \(error)")
        }
        refreshFooter()
    }

    /// Apps of each workspace, one entry per app, in the workspace's fixed order.
    func overview(refreshing: Bool = true) -> [[AppIcon]] {
        if refreshing { refresh() }
        return (1...ws.count).map { n in
            let windows = Dictionary(ws.windows(in: n).compactMap { elements[$0].map { ($0.pid, 1) } }, uniquingKeysWith: +)
            return apps(in: n).compactMap { pid in
                NSRunningApplication(processIdentifier: pid)?.icon.map { AppIcon(pid: pid, icon: $0, windows: windows[pid] ?? 1) }
            }
        }
    }

    /// Apps of workspace `n`, one pid per app, in the grid's saved order (by bundle id).
    func apps(in n: Int) -> [pid_t] {
        var pids: [String: pid_t] = [:]
        var keys: [String] = []
        for pid in ws.windows(in: n).compactMap({ elements[$0]?.pid }) where pids[appKey(pid)] == nil {
            pids[appKey(pid)] = pid
            keys.append(appKey(pid))
        }
        return appOrder.apps(in: n, present: keys).compactMap { pids[$0] }
    }
}

// MARK: hotkeys
// Carbon's RegisterEventHotKey still is the only global-shortcut API that needs no
// extra permission. Key codes are physical, so ⌃1 is the same key on AZERTY and QWERTY.

var onHotKey: ((UInt32) -> Void)?

func registerHotKeys(_ handler: @escaping (UInt32) -> Void) {
    onHotKey = handler
    var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
        var id = EventHotKeyID()
        GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                          nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
        onHotKey?(id.id)
        return noErr
    }, 1, &spec, nil, nil)

    // The keypad digits have their own key codes: register them too, numbered the same.
    let rows = [
        ("", [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]),
        (" (keypad)", [kVK_ANSI_Keypad1, kVK_ANSI_Keypad2, kVK_ANSI_Keypad3, kVK_ANSI_Keypad4, kVK_ANSI_Keypad5,
                       kVK_ANSI_Keypad6, kVK_ANSI_Keypad7, kVK_ANSI_Keypad8, kVK_ANSI_Keypad9]),
    ]
    for (label, keys) in rows {
        for (i, key) in keys.enumerated() {
            // id n = switch to n, id 100+n = move the focused window to n
            for (mods, base) in [(controlKey, 0), (controlKey | shiftKey, 100)] {
                var ref: EventHotKeyRef?
                let id = EventHotKeyID(signature: OSType(0x7772_6B73), id: UInt32(base + i + 1))  // 'wrks'
                if RegisterEventHotKey(UInt32(key), UInt32(mods), id, GetApplicationEventTarget(), 0, &ref) != noErr {
                    print("wrkspaces: shortcut \(base == 0 ? "⌃" : "⌃⇧")\(i + 1)\(label) is taken by another app")
                }
            }
        }
    }
}

// MARK: main

let app = App()
NSApplication.shared.delegate = app
NSApplication.shared.setActivationPolicy(.accessory)

// Ctrl-C in a terminal must not leave windows stranded in the corner.
let signalSources = [SIGINT, SIGTERM].map { sig in
    signal(sig, SIG_IGN)
    let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
    src.setEventHandler { app.quit() }
    src.resume()
    return src
}

NSApplication.shared.run()

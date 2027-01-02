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
    var returning: Set<CGWindowID> = []  // asked to leave the corner, not seen out of it yet
    var leaving: Set<CGWindowID> = []  // of the workspace just left, still there until the new one shows
    var titles: [CGWindowID: String] = [:]
    var server: [CGWindowID: ServerWindow] = [:]  // every window, at the last look
    var reads = AppReads()
    var laterRefresh: DispatchWorkItem?
    var switches = 0  // how many so far: tells an answer that comes back too late
    var lastKey = Date.distantPast  // the last ⌃N, whatever it did
    var lastFocused: CGWindowID?  // the window in front at the last focus change
    var recents = Recents<CGWindowID>()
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

    var flashing: Timer?
    var heldFrom: Int?  // the workspace shown when ⌃ went down, until the flash

    var started = false
    lazy var welcome = Welcome(onOpenSettings: { [unowned self] in openAccessibilitySettings() },
                               onRelaunch: { [unowned self] in relaunch() }, onQuit: { [unowned self] in quit() })
    // The apps already there on the very first launch, while their windows are sorted by type.
    var unsorted: Set<pid_t> = []

    func applicationDidFinishLaunching(_: Notification) {
        keepOneCopy()  // before the shortcuts are registered and the places read
        setUpStatusItem()
        if AXIsProcessTrusted() {
            start()
            return
        }
        // Without access the icon still shows, and brings that window back. macOS may
        // only report the grant to a fresh process: poll, and offer Relaunch for when it doesn't.
        welcome.show()
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [unowned self] timer in
            guard AXIsProcessTrusted() else { return }
            timer.invalidate()
            welcome.window.close()
            start()
        }
    }

    func start() {
        started = true
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.25)
        // Nothing remembered: the very first launch.
        let first = UserDefaults.standard.object(forKey: "places") == nil
        if first { unsorted = Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier)) }
        refresh()  // brings back windows left in the corner by a crash, too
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
        switcher.grid.onFlashOn = { [unowned self] in flash() }
        switcher.grid.onQuit = { [unowned self] in quit() }
        registerHotKeys { [unowned self] id in
            if id == 0 { return switcher.hide() }  // Esc, while the menu is open
            if id == previousID { return goBack() }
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
            showGridIfHeld()
        }
        // Cmd-Tab or a Dock click onto a window parked elsewhere: follow it.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [unowned self] _ in
            followFocus()
            watchFrontmost()
        }
        watchFrontmost()
        askFocusedWindow { [unowned self] id in  // the one in front already: the first to go back to
            if let id, ws.workspace(of: id) == ws.current { recents.focused(id, at: now) }
        }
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
        if first { showFirstGrid() }
    }

    /// Like Cmd-Tab: a quick tap shows nothing, keeping ⌃ held shows the grid.
    func showGridIfHeld() {
        // Drawn from what is known: switchTo catches up right after.
        if switcher.isVisible { return switcher.update(overview(refreshing: false), current: ws.current) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [self] in
            if NSEvent.modifierFlags.contains(.control) {
                switcher.showWhileControlHeld(overview(refreshing: false), current: ws.current)
            }
        }
    }

    var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// ⌃ and the key left of 1: the window used before this one, wherever it is. Again: back here.
    func goBack() {
        lastKey = Date()
        // Off screen: closed but kept by its app, minimized, hidden (⌘H) or a tab not shown. A parked
        // window never is.
        server = serverWindows()
        guard let id = recents.previous(where: { elements[$0] != nil && server[$0]?.onScreen == true }),
              let n = ws.workspace(of: id) else { return }
        if switcher.isVisible {  // before the windows move, as for ⌃N
            switcher.grid.current = n
            switcher.grid.display()
        }
        if n == ws.current { focusOrNothing(id) } else { switchTo(n, onto: id) }
        switcher.grid.selected = elements[id]?.pid
        showGridIfHeld()
    }

    /// The windows were just sorted: show where they went, or they would seem lost.
    func showFirstGrid() {
        // The app in front may have been sent away: typing must not go to it.
        if let id = focusedWindow()?.windowID, let n = ws.workspace(of: id), n != ws.current {
            focusOrNothing(byRecency(ws.windows(in: ws.current), stacking: stackingOrder()).first)
        }
        switcher.grid.onKeepAll = { [unowned self] in keepAllOnFirst() }
        // Apps slow to answer the first time: asked again while the grid is up.
        for delay in [0.3, 1, 2, 3] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [self] in
                if delay == 0.3, !switcher.isVisible, let anchor = item.button?.window?.frame {  // the icon has its place by now
                    refreshFooter()
                    switcher.grid.welcome = .sorted
                    switcher.showBelow(anchor, overview(), current: ws.current)
                } else {
                    refresh()
                    if switcher.isVisible { switcher.update(overview(refreshing: false), current: ws.current) }
                }
                if delay == 3 { unsorted = [] }
            }
        }
    }

    func keepAllOnFirst() {
        unsorted = []
        switchTo(1)
        for n in 2...ws.count {
            for id in ws.windows(in: n) where elements[id] != nil {
                _ = ws.move(id, to: 1)
                unpark(id)
            }
        }
        switcher.grid.welcome = .kept
        switcher.update(overview(refreshing: false), current: ws.current)
    }

    /// Where a window of an app there before the first launch goes.
    func sortedWorkspace(_ pid: pid_t, _ bundleID: String) -> Int? {
        guard unsorted.contains(pid) else { return nil }
        let url = NSRunningApplication(processIdentifier: pid)?.bundleURL
        return firstWorkspace(bundleID: bundleID, category: url.flatMap(Bundle.init(url:))?.infoDictionary?["LSApplicationCategoryType"] as? String,
                              opensWeb: browsers.contains(bundleID))
    }
    private lazy var browsers = Set(NSWorkspace.shared.urlsForApplications(toOpen: URL(string: "https://example.com")!)
        .compactMap { Bundle(url: $0)?.bundleIdentifier })

    /// The focus landed on a window: if it lives on another workspace, go there. `inSameApp`:
    /// the app did not change (⌘`), so it may only have fallen back on that window.
    func followFocus(inSameApp: Bool = false) {
        let before = switches
        askFocusedWindow { [unowned self] id in
            guard switches == before else { return }  // went elsewhere meanwhile
            follow(id, inSameApp: inSameApp)
        }
    }

    private func follow(_ focused: CGWindowID?, inSameApp: Bool) {
        let last = lastFocused
        lastFocused = focused
        guard let id = focused, let n = ws.workspace(of: id) else { return }
        guard n != ws.current else { return recents.focused(id, at: now) }
        // The window in front was closed or minimized and its app passed the focus to one parked
        // elsewhere: nobody asked to leave, but typing must not go to a window out of sight.
        if inSameApp, id == last { return }  // the same news twice
        if inSameApp, let last, serverWindows()[last]?.onScreen != true || elements[last]?.stillOurs(onScreen: { true }) == false {
            return focusOrNothing(byRecency(ws.windows(in: ws.current).filter { $0 != last }, stacking: stackingOrder()).first)
        }
        // It just opened a window here, and still names the old one as focused: stay with the new.
        server = serverWindows()
        if let pid = elements[id]?.pid, unknownWindows().contains(where: { $0.pid == pid }) { return }
        recents.focused(id, at: now)
        switchTo(n, following: true)
    }

    /// macOS only announces a change of app: a change of window inside one comes from AX, app by
    /// app, so only the one in front is watched.
    func watchFrontmost() {
        // Never ourselves: AX would wait for an answer from the very thread that asks.
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier, pid != getpid(), focusWatch?.pid != pid else { return }
        stopWatching()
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
        guard AXObserverCreate(pid, changed, &observer) == .success, let observer else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        focusWatch = (pid, observer)
        axQueue.async {  // waits for the app's answer
            let element = AXUIElementCreateApplication(pid)
            guard AXObserverAddNotification(observer, element, kAXFocusedWindowChangedNotification as CFString, nil) != .success else { return }
            // Still launching (followLaunched tries again) or too slow (its next activation does).
            DispatchQueue.main.async { [self] in if focusWatch?.observer === observer { stopWatching() } }
        }
    }

    func stopWatching() {
        if let old = focusWatch { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(old.observer), .defaultMode) }
        focusWatch = nil
    }

    func followLaunched(_ pid: pid_t) {
        watchFrontmost()
        refresh()
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
        let before = switches
        askFocusedWindow { [unowned self] id in
            guard switches == before else { return }  // went elsewhere meanwhile
            follow(id, inSameApp: false)
            // A welcome dialog has the focus (Music): it lives on no workspace, so go where the
            // app's own window went, unless it has one here.
            guard id.map(notOurs.contains) ?? true else { return }
            let own = elements.filter { $0.value.pid == pid }.map(\.key)
            guard !own.contains(where: { ws.workspace(of: $0) == ws.current }),
                  let n = byRecency(own, stacking: stackingOrder()).first.flatMap(ws.workspace(of:)) else { return }
            switchTo(n, following: true)
        }
    }

    /// Lands on `onto`, or the last used window of the workspace's first app. `following`: a
    /// window that has the focus already (Cmd-Tab, AltTab, Dock, ⌃⇧N). Left alone: put in front again,
    /// it covered the one its app was just opening (a link clicked on another workspace).
    func switchTo(_ n: Int, following: Bool = false, onto: CGWindowID? = nil) {
        guard n != ws.current else { return }
        // No app is asked anything on the way, unless the window server shows a window we do not
        // know: opened since the last look, it must stay on the workspace it opened on.
        server = serverWindows()
        if !unknownWindows().isEmpty { refresh() }
        switches += 1
        let from = ws.current
        let (hide, show) = ws.switchTo(n)
        // New windows first, the one to use in front, and only then do the old ones leave
        // (parkLeaving): the other way round, the bare desktop flashes in between.
        show.forEach(unpark)
        leaving.formUnion(hide)
        let first = apps(in: n).first  // the one in 1st place in the grid
        if !following { focusOrNothing(onto ?? byRecency(show.filter { elements[$0]?.pid == first }, stacking: stackingOrder()).first) }
        parkLeaving(once: show, until: Date() + 0.1)
        updateStatusItem()
        if !following { flash(from: from) }  // going from app to app, it went off all the time
        // Once the windows have moved, and not between two switches in a row.
        laterRefresh?.cancel()
        let later = DispatchWorkItem { [unowned self] in refresh() }
        laterRefresh = later
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: later)
    }

    /// Opened since the last look.
    func unknownWindows() -> [ServerWindow] {
        server.values.filter { $0.onScreen && elements[$0.id] == nil && !notOurs.contains($0.id) }
    }

    /// Hides the windows left behind once `arriving` ones are on screen: hidden at once, they were
    /// often gone first, and the bare desktop flashed. A slow app only holds them until `limit`.
    func parkLeaving(once arriving: [CGWindowID], until limit: Date) {
        let switched = switches
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.004) { [self] in
            guard switches == switched else { return }  // left again: the next switch hides them
            server = serverWindows()
            if Date() < limit, arriving.contains(where: { elements[$0] != nil && visiblePosition($0) == nil }) {
                return parkLeaving(once: arriving, until: limit)
            }
            // Those of the workspace shown are back already, after two switches in a row.
            for id in leaving where ws.workspace(of: id) != ws.current { park(id) }
            leaving = []
        }
    }

    /// ⌃N on the workspace already shown: select its next app in the grid, like Cmd-Tab.
    /// Nothing moves until ⌃ is released (`focusApp`).
    func cycleApps(goingOn: Bool) {
        // Mid-hold, step through the apps the grid already shows.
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
        // No refresh: the ⌃N that showed the grid just did it.
        if let id = byRecency(ws.windows(in: ws.current).filter({ elements[$0]?.pid == pid }), stacking: stackingOrder()).first {
            focusOrNothing(id)
        }
    }

    /// ⌃⇧N: the window goes to workspace n and we follow it there. It never gets parked: it
    /// stays where it is on screen, the rest of n comes around it.
    func moveFocused(to n: Int) {
        refresh()
        guard let id = focusedWindow()?.windowID, let pid = elements[id]?.pid else { return }
        appOrder.moved(appKey(pid), to: n, present: apps(in: n).map(appKey))  // before its window gets there
        let from = ws.current
        guard ws.move(id, to: n) else { return }
        switchTo(n, following: true)
        flash(from: from)
    }

    /// Dragged from the grid: every window of that app on workspace `from` goes to `n`.
    func moveApp(_ pid: pid_t, from: Int, to n: Int) {
        refresh()
        let ids = byRecency(ws.windows(in: from).filter { elements[$0]?.pid == pid }, stacking: stackingOrder())
        appOrder.moved(appKey(pid), to: n, present: apps(in: n).map(appKey))  // before its windows get there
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
        guard let id, let w = elements[id] else {
            recents.focused(nil, at: now)
            return NSApp.activate()
        }
        recents.focused(id, at: now)
        if focus(w) == .invalidUIElement, let renewed = renew(id) { focus(renewed) }
    }

    /// Catches up with what happened to the windows. The window server says what is there and
    /// where; only the apps whose windows changed are asked about them.
    func refresh() {
        server = serverWindows()
        guard !server.isEmpty else { return }  // the window server not answering, not zero windows
        let now = ProcessInfo.processInfo.systemUptime
        let asked = reads.due(Array(server.values), at: now)
        let (windows, busy, described) = readWindows(of: asked, listed: Set(server.keys))
        asked.subtracting(busy).forEach { reads.answered($0, described: described, at: now) }
        var found = windows.compactMap { w in w.windowID.map { ($0, w) } }
        // Each tab of a native tab bar (Ghostty, Finder) is a window of its own, and only the selected
        // one is listed and on screen. The others are not windows to anyone: kept, they were counted
        // in the grid, and stayed behind on the old workspace when their window moved. An app that
        // listed nothing (DBeaver) proves nothing, and neither does a hidden one.
        let listing = Set(windows.map(\.pid)).filter { NSRunningApplication(processIdentifier: $0)?.isHidden == false }
        // AX misses windows now and then: an app busy, or all of them while the Mac wakes up.
        // Forgotten, a window loses its workspace and its real place, and comes back on the
        // current one at the fallback position. So one AX did not list is kept while the window
        // server still has it, unless AX says it was minimized or went full screen. An app that
        // just timed out is not asked again.
        // A closed window its app keeps for later (Amphetamine's settings) is still there too,
        // but off screen, where a parked one never is, and its element is dead.
        // One we parked is kept whatever AX says: DBeaver (Java) lists 0 windows now and then,
        // and forgotten, its window came back at the fallback position.
        let read = Set(found.map(\.0))
        found += elements.filter { id, w in
            guard !read.contains(id), let s = server[id] else { return false }
            guard asked.contains(s.pid) else { return true }  // nothing changed
            return (s.onScreen || !listing.contains(s.pid))
                && (saved[id] != nil || busy.contains(s.pid) || w.stillOurs { s.onScreen })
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
        // The apps each workspace had, to tell one that opens there from one more window or tab.
        let new = found.filter { ws.workspace(of: $0.0) == nil }
        let before = new.isEmpty ? [] : (1...ws.count).map { n in Set(ws.windows(in: n).compactMap { elements[$0].map { appKey($0.pid) } }) }
        elements = Dictionary(found, uniquingKeysWith: { first, _ in first })
        // In the order AX lists them, not the dictionary's: it sets the order of new arrivals.
        let elsewhere = ws.sync(found.map(\.0)) { id in
            guard let w = elements[id] else { return nil }
            let frame = server[id]?.frame ?? .zero
            if isHidden(frame.origin, screens: screens) { inCorner.append(id) }
            guard let app = bundleID(w.pid) else { return nil }
            defer { hasWindows.insert(w.pid) }
            guard let m = places.claim(app: app, window: id, title: w.readTitle().title ?? "", frame: frame,
                                       restoring: isRestoring(w.pid), appHasOtherWindows: hasWindows.contains(w.pid)) else { return sortedWorkspace(w.pid, app) }
            restored[id] = m.frame.origin
            return m.workspace
        }
        // Not while wrkspaces itself just started: at login every app opens, and the saved order holds.
        if Date().timeIntervalSince(startedAt) >= 60 {
            for (id, w) in new {
                if let n = ws.workspace(of: id), !before[n - 1].contains(appKey(w.pid)) { appOrder.opened(appKey(w.pid), in: n) }
            }
        }
        saved = saved.filter { elements[$0.key] != nil }
        titles = titles.filter { elements[$0.key] != nil }
        notOurs = Set(server.values.filter { $0.onScreen && elements[$0.id] == nil }.map(\.id))
        lastSeen = lastSeen.filter { elements[$0.key] != nil }
        for id in ws.windows(in: ws.current) where saved[id] == nil {
            if let p = visiblePosition(id) { lastSeen[id] = p }
        }
        checkMoves()
        for id in elsewhere {
            park(id)
            // Back to its place from before, not where it reopened (the fallback, after a crash).
            if let p = restored[id], !isHidden(p, screens: screens) { saved[id] = p }
        }
        // Its app quit while the window was parked, saved the corner as its place (FileZilla) and
        // reopened it there, on the workspace shown: nothing else would bring it back.
        for id in inCorner where ws.workspace(of: id) == ws.current {
            let p = restored[id].flatMap { isHidden($0, screens: screens) ? nil : $0 }
            callBack(id, to: p ?? fallbackPosition())
        }
    }

    /// Where the window server has a window, unless that is the parking corner.
    func visiblePosition(_ id: CGWindowID) -> CGPoint? {
        server[id].map(\.frame.origin).flatMap { isHidden($0, screens: screens) ? nil : $0 }
    }

    /// Moves are sent without waiting for an answer: send again those the window server does not
    /// show. A shown window near the corner is only ours to move if we just called it back: it
    /// may have been dragged there.
    func checkMoves() {
        returning = returning.filter { elements[$0] != nil && visiblePosition($0) == nil }
        for id in returning { move(id, to: lastSeen[id] ?? fallbackPosition()) }
        for id in saved.keys where visiblePosition(id) != nil {
            move(id, to: hiddenCorner(screens: screens))
        }
    }

    func move(_ id: CGWindowID, to p: CGPoint) {
        if elements[id]?.setPosition(p) == .invalidUIElement { renew(id)?.setPosition(p) }
    }

    /// An app may hand out a new element for a window it already had, and the old one is dead:
    /// asks it for the current ones.
    func renew(_ id: CGWindowID) -> AXUIElement? {
        guard let pid = elements[id]?.pid else { return nil }
        for w in readWindows(of: [pid], listed: Set(server.keys)).windows {
            if let id = w.windowID, elements[id] != nil { elements[id] = w }
        }
        return elements[id]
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
        var slow: Set<pid_t> = []
        for n in 1...ws.count {
            for id in ws.windows(in: n) {
                guard let w = elements[id], let app = bundleID(w.pid), let frame = server[id]?.frame else { continue }
                // ponytail: the one thing still asked to every app, every 30 s and on quit (the window
                // server only gives titles with the Screen Recording permission). 50 ms for a
                // frozen app; watch the title changes if that ever shows.
                if !slow.contains(w.pid) {
                    let (title, timedOut) = w.readTitle()
                    if let title { titles[id] = title }
                    if timedOut { slow.insert(w.pid) }
                }
                // Parked: where it really is.
                let origin = saved[id] ?? lastSeen[id] ?? frame.origin
                snapshot[id] = Memo(app: app, window: id, title: titles[id] ?? "", frame: CGRect(origin: origin, size: frame.size), workspace: n)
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
        // Still in the corner when it was just called back and its app is slow to move it.
        if let p = visiblePosition(id) ?? lastSeen[id] { saved[id] = p }
        returning.remove(id)
        move(id, to: hiddenCorner(screens: screens))
    }

    /// A window with no saved place was never parked (one followed by ⌃⇧N): leave it where it
    /// is, unless it sits in the corner anyway.
    func unpark(_ id: CGWindowID) {
        let p = saved.removeValue(forKey: id)
        guard p != nil || visiblePosition(id) == nil else { return }
        // Its place may be on a screen unplugged since: past the corner, out of sight.
        callBack(id, to: p.flatMap { isHidden($0, screens: screens) ? nil : $0 } ?? fallbackPosition())
    }

    func callBack(_ id: CGWindowID, to p: CGPoint) {
        lastSeen[id] = p
        returning.insert(id)
        move(id, to: p)
    }

    /// Windows still in the corner that we lost track of. Not those on their way back.
    func recoverStrays() {
        server = serverWindows()
        let strays = server.values.filter { $0.onScreen && !returning.contains($0.id) && isHidden($0.frame.origin, screens: screens) }
        for w in readWindows(of: Set(strays.map(\.pid)), listed: Set(strays.map(\.id))).windows { w.setPosition(fallbackPosition()) }
    }

    @objc func quit() { NSApp.terminate(nil) }

    /// Opened again while it runs: show something, or it looks like the click did nothing.
    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        if !switcher.isVisible { statusItemClicked() }
        return false
    }

    /// Every way out comes here: our Quit, a signal, but also a Quit Apple event (`osascript`,
    /// logout, shutdown), which never calls `quit()`. Left parked, the windows would be taken
    /// for a crash's strays at the next launch and land at the fallback position.
    func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
        refresh()
        if started { remember() }  // before the windows come back: parked ones are still known as such
        Array(saved.keys).forEach(unpark)
        recoverStrays()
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

    /// On a switch asked for, the icon and its number take the colour picked, then fade back. The stack also
    /// brings the workspace picked up on top. Waits for ⌃ to be released: going through several
    /// workspaces flashes once, for the one kept, and not at all when back `from` where it started.
    func flash(from: Int? = nil) {
        flashing?.invalidate()
        guard GridView.flashes, started else { return }
        heldFrom = heldFrom ?? from
        var start: Date?
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        func step() {
            if start == nil {
                guard !NSEvent.modifierFlags.contains(.control) else { return }
                defer { heldFrom = nil }
                guard heldFrom != ws.current else {
                    flashing?.invalidate()
                    return
                }
                start = Date()
            }
            let t = Date().timeIntervalSince(start!)
            guard t < 0.6, let button = item.button else {
                flashing?.invalidate()
                return updateStatusItem()
            }
            // The menu bar is light or dark after the wallpaper, not the system theme.
            let plain: NSColor = button.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .white : .black
            let move = min(t / 0.25, 1), fade = max(0, (t - 0.25) / 0.35)
            var tint: NSColor?
            button.effectiveAppearance.performAsCurrentDrawingAppearance { tint = GridView.Tint.saved.fill.usingColorSpace(.sRGB) }
            guard let color = tint?.blended(withFraction: fade, of: plain) else { return }
            updateStatusItem(color: color, image: flashed(IconStyle.saved, workspace: ws.current, of: ws.count, color, plain: plain,
                                                          rise: still ? 1 : move * move * (3 - 2 * move)))
        }
        flashing = Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { _ in step() }
    }

    func updateStatusItem(color: NSColor? = nil, image: NSImage? = nil) {
        let text = started ? "\(ws.current)" : "!"
        item.button?.image = image ?? mascot(IconStyle.saved, workspace: ws.current, of: ws.count)
        if let color, let font = item.button?.font {
            item.button?.attributedTitle = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
        } else {
            item.button?.title = text
        }
        updateDot.removeFromSuperview()
        guard updater.available != nil, let button = item.button,
              let r = (button.cell as? NSButtonCell)?.imageRect(forBounds: button.bounds) else { return }
        updateDot.frame = NSRect(x: r.maxX - 5, y: button.isFlipped ? r.minY : r.maxY - 7, width: 7, height: 7)
        button.addSubview(updateDot)
    }

    /// The footer under the grid: the version, the one update action that fits, open at login.
    func refreshFooter() {
        let u = updater, grid = switcher.grid
        grid.version = u.version
        grid.previousKey = previousKeyLabel()  // the layout may have changed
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
            welcome.show()
        } else if switcher.isVisible {
            switcher.hide()
        } else if let anchor = item.button?.window?.frame {
            refreshFooter()  // open at login may have changed in System Settings
            switcher.showBelow(anchor, overview(), current: ws.current)
        }
    }

    func openAccessibilitySettings() {
        // Asking is what puts wrkspaces in the list, ready to be turned on.
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    /// A new process sees the freshly granted access; this one may never.
    func relaunch() {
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

func hotKeyID(_ id: Int) -> EventHotKeyID { EventHotKeyID(signature: OSType(0x7772_6B73), id: UInt32(id)) }  // 'wrks'

let previousID: UInt32 = 200

/// The key left of 1, `<` or `@` in French, "`" in English. By its place, like the digits: its code
/// depends on the keyboard, and on ISO ones the other code is the key next to the left Shift.
// ponytail: read once, for the keyboard last typed on; register again on a change if someone
// plugs in one of the other kind.
let previousKey = KBGetLayoutType(Int16(LMGetKbdType())) == PhysicalKeyboardLayoutType(kKeyboardISO) ? kVK_ISO_Section : kVK_ANSI_Grave

/// What is written on it, in the current layout.
func previousKeyLabel() -> String {
    guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
          let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return "`" }
    let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
    var dead: UInt32 = 0, length = 0, chars = [UniChar](repeating: 0, count: 4)
    data.withUnsafeBytes {
        _ = UCKeyTranslate($0.bindMemory(to: UCKeyboardLayout.self).baseAddress!, UInt16(previousKey), UInt16(kUCKeyActionDisplay), 0,
                           UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, chars.count, &length, &chars)
    }
    return length > 0 ? String(utf16CodeUnits: chars, count: length) : "`"
}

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
    var back: EventHotKeyRef?
    if RegisterEventHotKey(UInt32(previousKey), UInt32(controlKey), hotKeyID(Int(previousID)), GetApplicationEventTarget(), 0, &back) != noErr {
        print("wrkspaces: shortcut ⌃\(previousKeyLabel()) is taken by another app")
    }
    for (label, keys) in rows {
        for (i, key) in keys.enumerated() {
            // id n = switch to n, id 100+n = move the focused window to n
            for (mods, base) in [(controlKey, 0), (controlKey | shiftKey, 100)] {
                var ref: EventHotKeyRef?
                if RegisterEventHotKey(UInt32(key), UInt32(mods), hotKeyID(base + i + 1), GetApplicationEventTarget(), 0, &ref) != noErr {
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

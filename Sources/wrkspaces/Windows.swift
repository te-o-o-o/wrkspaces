import AppKit
import WrkspacesCore

// Thin layer over the Accessibility API. Every call goes through AX, so a hung app
// would block us for the default 6 s: the timeout is lowered once in main.swift.

extension AXUIElement {
    func get<T>(_ attr: String) -> T? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, attr as CFString, &v) == .success else { return nil }
        return v as? T
    }

    /// Several attributes in one round trip: an app busy loading a page answers each one slowly
    /// (3 reads per window took 2-3× longer than one, even with every app idle).
    func attributes(_ names: [String]) -> [AnyObject?] {
        var values: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(self, names as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &values) == .success,
              let list = values as [AnyObject]?, list.count == names.count else { return names.map { _ in nil } }
        // An attribute that failed comes back as an AXValue holding its error.
        return list.map { v in CFGetTypeID(v) == AXValueGetTypeID() && AXValueGetType(v as! AXValue) == .axError ? nil : v }
    }

    var position: CGPoint? {
        guard let v: AXValue = get(kAXPositionAttribute) else { return nil }
        var p = CGPoint.zero
        return AXValueGetValue(v, .cgPoint, &p) ? p : nil
    }

    /// The position, or nil if the app does not answer within `seconds`.
    func position(within seconds: Float) -> CGPoint? {
        AXUIElementSetMessagingTimeout(self, seconds)
        defer { AXUIElementSetMessagingTimeout(self, 0) }
        return position
    }

    var size: CGSize? {
        guard let v: AXValue = get(kAXSizeAttribute) else { return nil }
        var s = CGSize.zero
        return AXValueGetValue(v, .cgSize, &s) ? s : nil
    }

    /// Whether a window AX did not list is still ours, in one read that waits 50 ms at most:
    /// DBeaver (Java) lists no window now and then, and three separate reads, 0.25 s each,
    /// were most of a switch's lag. Too slow to answer: kept as it was.
    /// A dead element is not proof the window is gone (the app may have handed out a new one),
    /// so it is kept while still on screen; an app may keep a closed window listed (Amphetamine).
    func stillOurs(onScreen: () -> Bool) -> Bool {
        AXUIElementSetMessagingTimeout(self, 0.05)
        defer { AXUIElementSetMessagingTimeout(self, 0) }  // 0: back to the global timeout
        var v: CFArray?
        switch AXUIElementCopyMultipleAttributeValues(self, [kAXMinimizedAttribute, "AXFullScreen"] as CFArray, [], &v) {
        case .success:
            let a = v as? [Any] ?? []
            return a.first as? Bool != true && a.last as? Bool != true  // minimized or full screen: not ours
        case .invalidUIElement: return onScreen()
        default: return true
        }
    }

    var title: String { self.get(kAXTitleAttribute) ?? "" }  // a bare get( reads as the getter keyword

    /// Sent without waiting for the app's answer: it still applies the move (checked on DBeaver,
    /// whose 0.2 s answers held up every switch). Later calls to the same app queue behind it.
    func setPosition(_ p: CGPoint) {
        var p = p
        AXUIElementSetMessagingTimeout(self, 0.001)
        AXUIElementSetAttributeValue(self, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &p)!)
        AXUIElementSetMessagingTimeout(self, 0)
    }

    var pid: pid_t {
        var pid: pid_t = 0
        AXUIElementGetPid(self, &pid)
        return pid
    }
}

// The one private call: AX has no public way from a window element to its CGWindowID.
// Window managers all rely on it (AeroSpace, yabai, Rectangle) and it needs no SIP change.
@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

extension AXUIElement {
    /// Stable for the window's whole life, unlike the element: an app may hand out a new one.
    var windowID: CGWindowID? {
        var id: CGWindowID = 0
        return _AXUIElementGetWindow(self, &id) == .success ? id : nil
    }
}

/// macOS's own menu bar agents (Siri, Wi-Fi, Control Center…): some 40 processes with no work
/// windows. Skipping them makes every switch ~15 ms faster. Finder, Music or System Settings
/// have a Dock icon, so they are kept.
private func isSystemAgent(_ app: NSRunningApplication) -> Bool {
    guard app.activationPolicy != .regular, let path = app.bundleURL?.path else { return false }
    return path.hasPrefix("/System/") || path.hasPrefix("/Library/Apple/")
}

/// Standard, visible windows of every regular app. Minimized and native full-screen
/// windows are skipped: they live outside our workspaces. So are floating ones (always-on-top
/// popups like copycopy's): parked, their app saved the corner as their place and reopened there.
/// `busy`: apps that timed out or were slow listing their windows. Every further read of their
/// windows would be as slow (DBeaver: 0.2 s to list, then 0.6 s more for the reads below), so
/// the caller keeps them as they were without asking; the next refresh tries again.
func allWindows(listed normal: Set<CGWindowID> = windowServerIDs()) -> (windows: [AXUIElement], busy: Set<pid_t>) {
    var busy: Set<pid_t> = []
    let windows = NSWorkspace.shared.runningApplications
        // Menu bar apps (no Dock icon) count too: their real windows, like Stats' Bluetooth one,
        // belong to a workspace. Their popovers are not standard windows, the filter below drops them.
        .filter { $0.activationPolicy != .prohibited && $0.processIdentifier != getpid() && !isSystemAgent($0) }
        .flatMap { app -> [AXUIElement] in
            var v: CFTypeRef?
            let element = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(element, 0.1)
            let start = DispatchTime.now().uptimeNanoseconds
            let err = AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &v)
            guard err != .cannotComplete, DispatchTime.now().uptimeNanoseconds - start < 50_000_000 else {
                busy.insert(app.processIdentifier)
                return []
            }
            return v as? [AXUIElement] ?? []
        }
        .filter {
            guard $0.windowID.map(normal.contains) == true else { return false }
            let a = $0.attributes([kAXSubroleAttribute, kAXMinimizedAttribute, "AXFullScreen"])
            return a[0] as? String == kAXStandardWindowSubrole && a[1] as? Bool != true && a[2] as? Bool != true
        }
    return (windows, busy)
}

/// Every normal-layer window the window server has, minimized and hidden ones included. It
/// never misses one, unlike AX: what tells a window closed from a window AX failed to read.
func windowServerIDs() -> Set<CGWindowID> {
    let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
    return Set(list.filter { $0[kCGWindowLayer as String] as? Int == 0 }.compactMap { $0[kCGWindowNumber as String] as? CGWindowID })
}

/// Asked to AX live: NSWorkspace.frontmostApplication is only refreshed by our run loop,
/// so a shortcut pressed right after switching apps would act on the previous one.
/// The system-wide query sometimes fails (kAXErrorCannotComplete, seen with Obsidian in front):
/// then fall back to NSWorkspace, which can only lag right after an app switch.
func focusedWindow() -> AXUIElement? {
    let app: AXUIElement? = AXUIElementCreateSystemWide().get(kAXFocusedApplicationAttribute)
        ?? NSWorkspace.shared.frontmostApplication.map { AXUIElementCreateApplication($0.processIdentifier) }
    return app?.get(kAXFocusedWindowAttribute)
}

func focus(_ w: AXUIElement) {
    AXUIElementSetAttributeValue(w, kAXMainAttribute as CFString, kCFBooleanTrue)
    AXUIElementPerformAction(w, kAXRaiseAction as CFString)
    NSRunningApplication(processIdentifier: w.pid)?.activate()
}

var screens: [CGRect] { NSScreen.screens.map(\.frame) }

/// Window IDs front to back. Parked windows are still on screen by a pixel, so they keep
/// their place: within a workspace, the first one is the last used.
func stackingOrder() -> [CGWindowID] {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
    return (list ?? []).compactMap { $0[kCGWindowNumber as String] as? CGWindowID }
}

/// Normal windows on screen, from the window server alone (about 5 ms, no app asked):
/// where a window opened since the last read shows up. Parked ones count, by their sliver.
func onScreenWindowIDs() -> Set<CGWindowID> {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    return Set(list.filter { $0[kCGWindowLayer as String] as? Int == 0 }.compactMap { $0[kCGWindowNumber as String] as? CGWindowID })
}

func fallbackPosition() -> CGPoint {
    fallbackPosition(primary: NSScreen.screens[0].frame, visible: NSScreen.screens[0].visibleFrame)
}

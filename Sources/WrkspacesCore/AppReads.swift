import CoreGraphics

/// A window as the window server has it: known without asking its app, even a frozen one.
public struct ServerWindow: Equatable {
    public var id: UInt32  // CGWindowID
    public var pid: Int32
    public var frame: CGRect
    public var onScreen: Bool  // true for a parked window too: a sliver of it shows

    public init(id: UInt32, pid: Int32, frame: CGRect, onScreen: Bool) {
        (self.id, self.pid, self.frame, self.onScreen) = (id, pid, frame, onScreen)
    }
}

/// Which apps are worth asking about their windows. Only an app can tell a real window from a
/// dialog, or a minimized one from a closed one, but a slow app holds everything up: it is asked
/// when the window server shows that something changed, and left alone otherwise.
public struct AppReads {
    /// An app may show a window before it can describe it: an answer only counts for good once
    /// its windows have been still for this long.
    public static let settling = 3.0
    /// After that, one that still gives no clear answer is only asked this often: each try may
    /// wait for it.
    public static let retry = 10.0

    /// A move is not a change: the window server gives positions. A size is: it is what gives
    /// away a window entering or leaving full screen while it stays on screen.
    private struct Look: Hashable {
        let id: UInt32, width: CGFloat, height: CGFloat, onScreen: Bool
    }

    private struct App {
        let looks: Set<Look>
        let since: Double
        var asked = -Double.infinity
        var settled = false
    }

    private var apps: [Int32: App] = [:]

    public init() {}

    /// The apps to ask, given every window there is. `now` in seconds, from any fixed point.
    public mutating func due(_ windows: [ServerWindow], at now: Double) -> Set<Int32> {
        let looks = Dictionary(grouping: windows, by: \.pid).mapValues { list in
            Set(list.map { Look(id: $0.id, width: $0.frame.width, height: $0.frame.height, onScreen: $0.onScreen) })
        }
        let known = apps
        apps = Dictionary(uniqueKeysWithValues: looks.map { pid, looks in
            (pid, known[pid].flatMap { $0.looks == looks ? $0 : nil } ?? App(looks: looks, since: now))
        })
        let due = apps.filter { !$0.value.settled && (now - $0.value.since <= Self.settling || now - $0.value.asked >= Self.retry) }.keys
        due.forEach { apps[$0]?.asked = now }
        return Set(due)
    }

    /// `pid` answered in time, and told what each window in `described` is. While one it shows is
    /// missing from them, it will be asked again: at login an app may answer before it can
    /// describe its window, which was then ignored until its size changed (System Settings).
    // ponytail: an app showing a window it never describes is asked every `retry` for good;
    // give up after a few tries if a slow one ever does that.
    public mutating func answered(_ pid: Int32, described: Set<UInt32>, at now: Double) {
        guard let app = apps[pid], now - app.since >= Self.settling,
              app.looks.allSatisfy({ !$0.onScreen || described.contains($0.id) }) else { return }
        apps[pid]?.settled = true
    }
}

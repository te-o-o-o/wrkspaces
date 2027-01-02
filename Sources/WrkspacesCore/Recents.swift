import Foundation

/// The windows used, last first, to go back to the one before (⌃ and the key left of 1).
public struct Recents<W: Equatable> {
    /// Less than this in front and a window was only crossed on the way (⌃1 ⌃2 ⌃3): not one to go back to.
    public static var stay: TimeInterval { 0.5 }

    private var used: [W] = []  // without the one in front, unless it was there before
    private var front: (window: W, since: TimeInterval)?
    public init() {}

    /// The focus went to `window`; nil: to nothing, on an empty workspace.
    public mutating func focused(_ window: W?, at now: TimeInterval) {
        guard window != front?.window else { return }
        if let front, now - front.since >= Self.stay {
            used.removeAll { $0 == front.window }
            used.insert(front.window, at: 0)
            used = Array(used.prefix(50))  // closed windows are never taken out
        }
        front = window.map { ($0, now) }
    }

    /// The last one used before the one in front, among those still there.
    public func previous(where there: (W) -> Bool) -> W? {
        used.first { $0 != front?.window && there($0) }
    }
}

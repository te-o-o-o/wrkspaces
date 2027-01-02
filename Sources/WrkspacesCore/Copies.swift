import Foundation

/// A running copy of the app. Two can run at once: one from the disk image and one from
/// Applications, or `open -n`.
public struct Copy {
    public let pid: pid_t, launched: Date?
    public init(pid: pid_t, launched: Date?) { (self.pid, self.launched) = (pid, launched) }
}

/// The one copy that stays: the last opened, it is the one the user just asked for. All of them
/// agree on it, whatever the order they look in.
public func lastOpened(_ copies: [Copy]) -> pid_t? {
    copies.max { ($0.launched ?? .distantPast, $0.pid) < ($1.launched ?? .distantPast, $1.pid) }?.pid
}

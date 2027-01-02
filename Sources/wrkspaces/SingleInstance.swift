import AppKit
import WrkspacesCore

/// Two copies would both park windows and fight over the shortcuts: only the last one opened stays.
/// It asks the others to quit, which puts their windows back, and waits: what they remember must
/// be saved before we read it.
func keepOneCopy() {
    guard let id = Bundle.main.bundleIdentifier else { return }  // `swift run`
    let current = NSRunningApplication.current, me = Copy(pid: current.processIdentifier, launched: current.launchDate)
    var asked: Set<pid_t> = []
    let start = Date()
    while true {
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .filter { $0.processIdentifier != me.pid && kill($0.processIdentifier, 0) == 0 }
        if others.isEmpty { return }
        // A newer one: leave at once, we have not touched anything yet. Waiting for our turn to be
        // asked, six copies opened together took several seconds to become one.
        if lastOpened([me] + others.map { Copy(pid: $0.processIdentifier, launched: $0.launchDate) }) != me.pid { exit(0) }
        let waited = Date().timeIntervalSince(start)
        if waited > 7 { return }
        for other in others {
            if waited > 5 {
                other.forceTerminate()  // stuck: our first `refresh()` brings its windows back, as after a crash
            } else if !asked.contains(other.processIdentifier), other.terminate() {
                asked.insert(other.processIdentifier)
            }
        }
        RunLoop.current.run(until: Date().addingTimeInterval(0.02))  // the list of running apps only moves with the run loop
    }
}

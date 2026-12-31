import CoreGraphics
import Testing
import WrkspacesCore

func window(_ id: UInt32, of pid: Int32, x: CGFloat = 0, width: CGFloat = 800, onScreen: Bool = true) -> ServerWindow {
    ServerWindow(id: id, pid: pid, frame: CGRect(x: x, y: 33, width: width, height: 600), onScreen: onScreen)
}

/// Apps 1 and 2, one window each, both asked and settled.
func settled() -> AppReads {
    var r = AppReads()
    _ = r.due([window(10, of: 1), window(20, of: 2)], at: 0)
    r.answered(1, described: [10], at: 5)
    r.answered(2, described: [20], at: 5)
    return r
}

@Test func everyAppIsAskedAtFirst() {
    var r = AppReads()
    let due = r.due([window(10, of: 1), window(20, of: 2)], at: 0)
    #expect(due == [1, 2])
}

@Test func nothingChangedSoNobodyIsAsked() {
    var r = settled()
    let due = r.due([window(20, of: 2), window(10, of: 1)], at: 60)  // whatever the order
    #expect(due.isEmpty)
}

@Test func aMovedWindowIsNoReasonToAsk() {
    var r = settled()
    let due = r.due([window(10, of: 1, x: 1511), window(20, of: 2)], at: 60)
    #expect(due.isEmpty)
}

@Test func onlyTheAppThatChangedIsAsked() {
    var opened = settled(), closed = settled(), minimized = settled(), fullScreen = settled()
    let afterOpening = opened.due([window(10, of: 1), window(11, of: 1), window(20, of: 2)], at: 60)
    let afterClosing = closed.due([window(10, of: 1)], at: 60)
    let afterMinimizing = minimized.due([window(10, of: 1, onScreen: false), window(20, of: 2)], at: 60)
    let afterFullScreen = fullScreen.due([window(10, of: 1, width: 1512), window(20, of: 2)], at: 60)
    #expect(afterOpening == [1])
    #expect(afterClosing.isEmpty)  // no window left: nothing to ask app 2
    #expect(afterMinimizing == [1])
    #expect(afterFullScreen == [1])
}

@Test func anEarlyAnswerIsAskedAgain() {
    var r = AppReads()
    let windows = [window(10, of: 1)]
    _ = r.due(windows, at: 0)
    r.answered(1, described: [10], at: 0.5)  // still launching: its window may not be described yet
    let soon = r.due(windows, at: 1)
    r.answered(1, described: [10], at: 4)
    let later = r.due(windows, at: 60)
    #expect(soon == [1])
    #expect(later.isEmpty)
}

@Test func anAppWithoutAClearAnswerIsAskedAgainButNotEveryTime() {
    var r = AppReads()
    let windows = [window(10, of: 1), window(20, of: 2)]
    _ = r.due(windows, at: 0)
    r.answered(1, described: [10], at: 5)
    let atOnce = r.due(windows, at: 2)  // its windows just changed: worth waiting for
    let later = r.due(windows, at: 60)
    let rightAfter = r.due(windows, at: 61)
    let muchLater = r.due(windows, at: 70)
    #expect(atOnce == [2])
    #expect(later == [2])
    #expect(rightAfter.isEmpty)
    #expect(muchLater == [2])
}

@Test func aShownWindowLeftUndescribedIsAskedAboutAgain() {
    var r = AppReads()
    let windows = [window(10, of: 1), window(11, of: 1), window(12, of: 1, onScreen: false)]
    _ = r.due(windows, at: 0)
    r.answered(1, described: [10], at: 5)  // at login: 11 is there, but not described yet
    let again = r.due(windows, at: 30)
    r.answered(1, described: [10, 11], at: 30)  // 12 is off screen (a tab): not waited for
    let later = r.due(windows, at: 60)
    #expect(again == [1])
    #expect(later.isEmpty)
}

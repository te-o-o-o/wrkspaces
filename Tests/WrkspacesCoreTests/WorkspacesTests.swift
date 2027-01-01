import Testing
import WrkspacesCore

@Test func newWindowsLandOnCurrentWorkspace() {
    var ws = Workspaces<Int>()
    ws.sync([1, 2])
    _ = ws.switchTo(3)
    ws.sync([1, 2, 3])
    #expect(ws.workspace(of: 1) == 1)
    #expect(ws.workspace(of: 3) == 3)
}

@Test func closedWindowsAreForgotten() {
    var ws = Workspaces<Int>()
    ws.sync([1, 2])
    ws.sync([2])
    #expect(ws.workspace(of: 1) == nil)
}

@Test func switchHidesCurrentAndShowsTarget() {
    var ws = Workspaces<Int>()
    ws.sync([1, 2])
    let moved = ws.move(2, to: 2)
    let (hide, show) = ws.switchTo(2)
    #expect(moved)
    #expect(hide == [1])
    #expect(show == [2])
    #expect(ws.current == 2)
}

@Test func switchToSameOrInvalidIsNoop() {
    var ws = Workspaces<Int>()
    ws.sync([1])
    for n in [1, 0, 10] {
        let hide = ws.switchTo(n).hide
        #expect(hide.isEmpty)
    }
    #expect(ws.current == 1)
}

@Test func moveOnlyHidesWhenLeavingVisibleWorkspace() {
    var ws = Workspaces<Int>()
    ws.sync([1])
    let results = [ws.move(1, to: 1), ws.move(1, to: 4), ws.move(1, to: 5), ws.move(99, to: 2)]
    #expect(results == [false, true, false, false])
}

@Test func windowsKeepTheirWorkspaceAcrossSwitches() {
    var ws = Workspaces<Int>()
    ws.sync([1, 2])
    _ = ws.move(2, to: 3)
    _ = ws.switchTo(3)
    let back = ws.switchTo(1)
    #expect(back.hide == [2])
    #expect(back.show == [1])
}

@Test func windowsInListsWorkspaceContent() {
    var ws = Workspaces<Int>()
    ws.sync([1, 2, 3])
    _ = ws.move(3, to: 9)
    #expect(ws.windows(in: 1) == [1, 2])
    #expect(ws.windows(in: 9) == [3])
    #expect(ws.windows(in: 5).isEmpty)
}

@Test func moveToInvalidWorkspaceIsRefused() {
    var ws = Workspaces<Int>()
    ws.sync([1])
    let results = [ws.move(1, to: 0), ws.move(1, to: 10)]
    #expect(results == [false, false])
    #expect(ws.workspace(of: 1) == 1)
}

@Test func byRecencyFollowsStackingOrderAndPutsUnknownLast() {
    #expect(byRecency([1, 2, 3, 4], stacking: [3, 9, 1]) == [3, 1, 2, 4])
}

@Test func windowsKeepTheirArrivalOrderAndAMovedOneArrivesLast() {
    var ws = Workspaces<Int>()
    ws.sync([3, 1, 2])
    ws.sync([2, 4, 1, 3])  // listed in another order: no reshuffle, the new one goes last
    #expect(ws.windows(in: 1) == [3, 1, 2, 4])
    _ = ws.move(3, to: 2)
    _ = ws.move(3, to: 1)
    #expect(ws.windows(in: 1) == [1, 2, 4, 3])
}

@Test func nextAppFollowsTheOrderAndWrapsAround() {
    #expect(nextApp(["a", "b", "c"], after: "a") == "b")
    #expect(nextApp(["a", "b", "c"], after: "c") == "a")
    #expect(nextApp(["a", "b", "c"], after: "z") == "a")  // gone meanwhile: start at the first
    #expect(nextApp(["a", "b", "c"], after: nil) == "a")  // new hold: the first
    #expect(nextApp([String](), after: "a") == nil)
}

@Test func appsKeepTheirPlaceWhileTheirWindowsComeAndGo() {
    var order = AppOrder<String>()
    #expect(order.apps(in: 2, present: ["term", "web", "mail"]) == ["term", "web", "mail"])
    order.place("mail", before: "term", in: 2)
    #expect(order.apps(in: 2, present: ["term", "web", "mail"]) == ["mail", "term", "web"])
    // mail's only window closed for a moment (a tab, a slow AX read), then back: same place.
    #expect(order.apps(in: 2, present: ["term", "web"]) == ["term", "web"])
    #expect(order.apps(in: 2, present: ["web", "term", "mail", "chat"]) == ["mail", "term", "web", "chat"])
    order.place("term", before: nil, in: 2)
    #expect(order.apps(in: 2, present: ["term", "web", "mail", "chat"]) == ["mail", "web", "chat", "term"])
    // Back without having been opened (wrkspaces relaunched): same place.
    #expect(order.apps(in: 2, present: ["web", "chat", "term"]) == ["web", "chat", "term"])
    #expect(order.apps(in: 2, present: ["mail", "term", "web", "chat"]) == ["mail", "web", "chat", "term"])
    #expect(order.apps(in: 1, present: ["web"]) == ["web"])  // each workspace has its own order
}

@Test func anOpenedAppGoesFirst() {
    var order = AppOrder([1: ["web", "old", "vpn", "chat"], 2: ["web", "vpn"]])
    order.opened("vpn", in: 1)  // known here: its old place does not count
    #expect(order.apps(in: 1, present: ["web", "chat", "vpn"]) == ["vpn", "web", "chat"])
    order.opened("new", in: 1)
    #expect(order.apps(in: 1, present: ["web", "chat", "vpn", "new"]) == ["new", "vpn", "web", "chat"])
    #expect(order.apps(in: 2, present: ["web", "vpn"]) == ["web", "vpn"])  // the other workspaces do not move
}

@Test func aMovedAppGoesLast() {
    var order = AppOrder([1: ["notes", "web", "chat"]])
    order.moved("notes", to: 1, present: ["web", "chat"])  // first here once, left since
    #expect(order.apps(in: 1, present: ["web", "chat", "notes"]) == ["web", "chat", "notes"])
    order.moved("web", to: 1, present: ["web", "chat", "notes"])  // one more window: same place
    #expect(order.apps(in: 1, present: ["web", "chat", "notes"]) == ["web", "chat", "notes"])
}

@Test func fewerWorkspacesBringTheDroppedWindowsToTheLastOne() {
    var ws = Workspaces<Int>(count: 9)
    ws.sync([1, 2, 3, 4])
    _ = ws.move(2, to: 6)
    _ = ws.move(3, to: 8)
    _ = ws.move(4, to: 9)
    _ = ws.switchTo(8)
    let show = ws.setCount(6)
    // We were on 8: we land on 6 with its window, the other dropped ones come along, shown.
    #expect(ws.count == 6 && ws.current == 6)
    #expect(ws.windows(in: 6) == [2, 3, 4])
    #expect(show == [2, 4])  // 3 was already on screen
    #expect(ws.switchTo(7).show.isEmpty)  // gone
}

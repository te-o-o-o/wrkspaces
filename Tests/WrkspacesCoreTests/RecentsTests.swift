import Testing
@testable import WrkspacesCore

/// Window and when it got the focus, in order.
private func recents(_ visits: [(Int?, Double)]) -> Recents<Int> {
    var r = Recents<Int>()
    for (w, t) in visits { r.focused(w, at: t) }
    return r
}

@Test func goingBackTwiceReturns() {
    #expect(recents([(1, 0), (2, 10)]).previous { _ in true } == 1)
    #expect(recents([(1, 0), (2, 10), (1, 20)]).previous { _ in true } == 2)
    // However fast: the second press comes before the first window counts as used.
    #expect(recents([(1, 0), (2, 10), (1, 20), (2, 20.1)]).previous { _ in true } == 1)
    #expect(recents([(1, 0), (2, 10), (1, 20), (2, 20.1), (1, 20.2)]).previous { _ in true } == 2)
}

@Test func windowsCrossedOnTheWayDoNotCount() {
    #expect(recents([(1, 0), (2, 10), (3, 10.2)]).previous { _ in true } == 1)
}

@Test func aClosedWindowGivesTheOneBefore() {
    let r = recents([(1, 0), (2, 10), (3, 20)])
    #expect(r.previous { $0 != 2 } == 1)
    #expect(r.previous { _ in false } == nil)
}

@Test func theSameNewsTwiceChangesNothing() {
    #expect(recents([(1, 0), (2, 10), (2, 10.1), (2, 20)]).previous { _ in true } == 1)
}

@Test func fromAnEmptyWorkspaceTheWindowJustLeft() {
    #expect(recents([(1, 0), (2, 10), (nil, 20)]).previous { _ in true } == 2)
}

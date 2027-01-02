import Foundation
import Testing
import WrkspacesCore

@Test func theLastCopyOpenedStays() {
    let t = Date(timeIntervalSince1970: 1000)
    #expect(lastOpened([Copy(pid: 20, launched: t), Copy(pid: 3, launched: t + 1), Copy(pid: 30, launched: nil)]) == 3)
    // Opened at the very same time: all still agree, whatever the order.
    let twins = [Copy(pid: 9, launched: t), Copy(pid: 7, launched: t)]
    #expect(lastOpened(twins) == 9)
    #expect(lastOpened(twins.reversed()) == 9)
}

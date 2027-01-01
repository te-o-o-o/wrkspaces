import Testing
import WrkspacesCore

@Test func appsAreSortedByTypeOnTheFirstLaunch() {
    func sort(_ id: String, _ category: String?, web: Bool = false) -> Int {
        firstWorkspace(bundleID: id, category: category.map { "public.app-category." + $0 }, opensWeb: web)
    }
    #expect(sort("app.zen-browser.zen", "productivity", web: true) == 1)  // a browser, whatever it says
    #expect(sort("com.mitchellh.ghostty", "developer-tools") == 2)
    #expect(sort("com.sublimetext.4", nil) == 2)  // no category: known by name
    #expect(sort("md.obsidian", "productivity") == 3)
    #expect(sort("com.apple.mail", "productivity") == 4)
    #expect(sort("com.apple.Music", "music") == 4)
    #expect(sort("com.example.unknown", nil) == 1)
    #expect(sort("com.example.game", "games") == 1)
}

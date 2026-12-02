import Foundation

/// A GitHub release the updater can install.
public struct Release: Equatable {
    public let version: String  // without the "v" of the tag
    public let zip: URL
}

/// Compares numbers, not text: "0.1.10" is newer than "0.1.9", which a string comparison gets wrong.
public func isNewer(_ a: String, than b: String) -> Bool {
    String(a.trimmingPrefix("v")).compare(String(b.trimmingPrefix("v")), options: .numeric) == .orderedDescending
}

/// Reads GitHub's `releases/latest` answer. Nil when the release has no asset by that name,
/// so a release published without its zip is simply not offered.
public func parseRelease(_ json: Data, asset: String) -> Release? {
    struct Answer: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: URL
        }
        let tag_name: String
        let assets: [Asset]
    }
    guard let answer = try? JSONDecoder().decode(Answer.self, from: json),
          let zip = answer.assets.first(where: { $0.name == asset }) else { return nil }
    return Release(version: String(answer.tag_name.trimmingPrefix("v")), zip: zip.browser_download_url)
}

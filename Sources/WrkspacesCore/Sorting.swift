import Foundation


/// Where an app's windows go on the very first launch, so that the workspaces are useful before
/// anything was set: 1 the web and whatever is not known, 2 code, 3 notes and office, 4 mail,
/// chat, music and video. Never used again: from then on a window stays where it is put.
///
/// `category` is the app's `LSApplicationCategoryType`. Many apps give none, and "productivity"
/// covers browsers as well as mail: hence `opensWeb` and the few apps named here.
public func firstWorkspace(bundleID: String, category: String?, opensWeb: Bool) -> Int {
    if let known = knownApps[bundleID] { return known }
    if opensWeb { return 1 }
    switch category?.replacingOccurrences(of: "public.app-category.", with: "") {
    case "developer-tools": return 2
    case "productivity", "business", "finance", "education", "reference": return 3
    case "social-networking", "music", "video", "entertainment": return 4
    default: return 1
    }
}

/// Only apps whose category is missing or misleading.
private let knownApps: [String: Int] = [
    "com.apple.finder": 1,  // "productivity", but used with everything
    "org.openvpn.client.app": 1,  // "developer-tools"
    "com.apple.Terminal": 2,  // "utilities"
    "com.googlecode.iterm2": 2,
    "com.sublimetext.3": 2,
    "com.sublimetext.4": 2,
    "org.jkiss.dbeaver.core.product": 2,
    "com.apple.mail": 4,  // these are "productivity" or "business"
    "com.microsoft.Outlook": 4,
    "com.microsoft.teams2": 4,
    "com.tinyspeck.slackmacgap": 4,
    "org.mozilla.thunderbird": 4,
    "us.zoom.xos": 4,
]

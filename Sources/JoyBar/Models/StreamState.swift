import Foundation

/// A snapshot of your account + stream, shown in the popover header.
struct Account: Equatable {
    var username: String
    var displayName: String
    var followerCount: Int
    var isLive: Bool
    var viewerCount: Int
    /// When the current live session started, if live. Drives the uptime label.
    var liveSince: Date?
    /// Signed CDN URL for the profile photo, if any.
    var photoURL: URL?
    /// Current stream title, shown under the header when live.
    var streamTitle: String?

    static let placeholder = Account(
        username: "—",
        displayName: "Not signed in",
        followerCount: 0,
        isLive: false,
        viewerCount: 0,
        liveSince: nil,
        photoURL: nil,
        streamTitle: nil
    )
}

/// Rolling counters for "today", the glanceable numbers RepoBar puts on its
/// repo cards. Here they summarize stream activity since local midnight.
struct DailyTotals: Equatable {
    var tips: Int = 0            // total tokens tipped today
    var newFollowers: Int = 0
    var newSubscribers: Int = 0
    var messages: Int = 0
}

/// What the menu-bar title/icon should show, derived from `Account`.
struct MenuBarSummary: Equatable {
    var isLive: Bool
    var title: String   // e.g. "42" viewers when live, empty when offline

    static let offline = MenuBarSummary(isLive: false, title: "")
}

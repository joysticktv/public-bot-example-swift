import Foundation

/// A decoded gateway update. Either a feed row (`activity`) or a live-state
/// change that updates the header/counters. `GatewayEventDecoder` produces
/// these from the raw `message` envelopes; `AppModel` applies them.
enum GatewayMessage: Equatable {
    case activity(ActivityEvent)
    case viewerCount(Int)
    case followerCount(Int)
    case subscriberCount(Int)
    case live(Bool)
    case presence(username: String, entered: Bool)   // UserPresence enter/leave
    case tipGoal(current: Int, target: Int?, title: String?, met: Bool)
    case subathon(expiresAt: Date?)                  // nil = ended
    case celebration(title: String, detail: String, symbol: String)  // milestone, etc.
}

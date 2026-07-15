import Foundation

/// A transient celebration banner (big tip / sub / goal / milestone).
struct AlertEvent: Identifiable, Equatable {
    let id = UUID()
    let title: String     // "💸 Tip"
    let detail: String    // "CamelCase tipped 100"
    let symbol: String
}

/// A "top X" leaderboard entry for the session recap.
struct Leader: Equatable {
    let name: String
    let value: Int
}

/// An active tip goal (best-effort — the target is only known once the backend
/// broadcasts a TipGoalMet, so `target` may be nil mid-goal).
struct TipGoal: Equatable {
    var current: Int
    var target: Int?
    var title: String?
    var met: Bool
}

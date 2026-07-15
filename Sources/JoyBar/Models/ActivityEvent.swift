import Foundation

/// A single item in the live activity feed. Joystick's gateway pushes these in
/// realtime over the websocket (`new_message` today; tips/follows/subs are
/// emitted by the platform and will map onto the other kinds).
struct ActivityEvent: Identifiable, Equatable {
    enum Kind: Equatable {
        case chat(text: String)
        case tip(amount: Int, note: String?)
        case follow
        case subscribe(tier: String?)
        case botAction(String)   // something JoyBar itself did (reply, greet, whisper)
    }

    let id: UUID
    let kind: Kind
    let username: String
    let timestamp: Date
    /// The chat message's server id, when this is a chat event — needed to
    /// delete/mute/ban via the moderation endpoints.
    let messageId: String?

    init(id: UUID = UUID(), kind: Kind, username: String, timestamp: Date, messageId: String? = nil) {
        self.id = id
        self.kind = kind
        self.username = username
        self.timestamp = timestamp
        self.messageId = messageId
    }

    var isBotAction: Bool {
        if case .botAction = kind { return true }
        return false
    }

    /// SF Symbol for the row's leading icon.
    var symbolName: String {
        switch kind {
        case .chat:      return "bubble.left"
        case .tip:       return "dollarsign.circle"
        case .follow:    return "person.badge.plus"
        case .subscribe: return "star.circle"
        case .botAction: return "wand.and.stars"
        }
    }

    /// One-line summary shown to the right of the username.
    var summary: String {
        switch kind {
        case .chat(let text):
            return text
        case .tip(let amount, let note):
            return note.map { "tipped \(amount) — \($0)" } ?? "tipped \(amount)"
        case .follow:
            return "followed you"
        case .subscribe(let tier):
            return tier.map { "subscribed (\($0))" } ?? "subscribed"
        case .botAction(let text):
            return text
        }
    }
}

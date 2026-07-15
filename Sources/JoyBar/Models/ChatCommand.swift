import Foundation

/// A `!command → reply` rule for the auto-responder. Editable via UserDefaults
/// (key `JOYBAR_COMMANDS`, a JSON array), with sensible example defaults.
struct ChatCommand: Codable, Identifiable, Equatable {
    // Stable identity — must NOT derive from `trigger`, or editing the trigger
    // changes the row's id and SwiftUI drops focus after each keystroke.
    var id = UUID()
    var trigger: String   // e.g. "!discord"
    var reply: String

    enum CodingKeys: String, CodingKey { case id, trigger, reply }
    init(id: UUID = UUID(), trigger: String, reply: String) {
        self.id = id; self.trigger = trigger; self.reply = reply
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()   // tolerate older saves
        trigger = try c.decode(String.self, forKey: .trigger)
        reply = try c.decode(String.self, forKey: .reply)
    }

    static let defaults: [ChatCommand] = [
        .init(trigger: "!commands", reply: "Commands: !discord, !socials"),
        .init(trigger: "!discord", reply: "Join the Discord: https://discord.gg/your-invite"),
        .init(trigger: "!socials", reply: "Find me everywhere: https://linktr.ee/you"),
    ]

    /// Load overrides from UserDefaults, else the defaults.
    static func load() -> [ChatCommand] {
        guard let data = UserDefaults.standard.data(forKey: "JOYBAR_COMMANDS"),
              let rules = try? JSONDecoder().decode([ChatCommand].self, from: data),
              !rules.isEmpty
        else { return defaults }
        return rules
    }

    static func save(_ rules: [ChatCommand]) {
        if let data = try? JSONEncoder().encode(rules) {
            UserDefaults.standard.set(data, forKey: "JOYBAR_COMMANDS")
        }
    }
}

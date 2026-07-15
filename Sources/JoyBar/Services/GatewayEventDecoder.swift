import Foundation

/// Turns a gateway `message` envelope into `GatewayMessage` updates. Pure and
/// synchronous so it's unit-testable without a socket. Envelope shapes come
/// from the backend (`serializers/message_serializer.cr`, `save_stream_event.cr`,
/// and the `StreamEvent::Type` taxonomy).
enum GatewayEventDecoder {
    static func decode(envelope: [String: Any]) -> [GatewayMessage] {
        // v2 envelope (PR #6706): flat `type` + `data` object, snake_case.
        if (envelope["v"] as? Int) == 2 { return decodeV2(envelope) }
        switch envelope["event"] as? String {
        case "ChatMessage":
            guard let text = envelope["text"] as? String else { return [] }
            let username = (envelope["author"] as? [String: Any])?["username"] as? String ?? "unknown"
            let messageId = envelope["messageId"] as? String
            return [.activity(ActivityEvent(kind: .chat(text: text), username: username,
                                            timestamp: Date(), messageId: messageId))]
        case "StreamEvent":
            return decodeStreamEvent(envelope)
        case "UserPresence":
            // Not shown in the feed (too noisy), but surfaced so the greeter can
            // welcome viewers on join. Shape: {type:"enter_stream"|"leave_stream", text:username}.
            guard let username = envelope["text"] as? String else { return [] }
            let entered = (envelope["type"] as? String) == "enter_stream"
            return [.presence(username: username, entered: entered)]
        default:
            return []
        }
    }

    /// v2 envelope: `{v:2, type:<snake_case>, id, channel_id, occurred_at, text, data:{…}}`.
    /// One flat `type` for events, presence, and chat; `data` is a real object.
    private static func decodeV2(_ env: [String: Any]) -> [GatewayMessage] {
        guard let type = env["type"] as? String else { return [] }
        let data = env["data"] as? [String: Any] ?? [:]
        let who = data["who"] as? String ?? env["text"] as? String ?? ""
        switch type {
        case "new_message", "bot_message":
            let text = data["text"] as? String ?? env["text"] as? String ?? ""
            let author = data["author"] as? [String: Any]
            let username = author?["username"] as? String ?? "unknown"
            let messageId = data["messageId"] as? String ?? data["message_id"] as? String ?? data["id"] as? String
            return [.activity(ActivityEvent(kind: .chat(text: text), username: username,
                                            timestamp: Date(), messageId: messageId))]
        case "enter_stream":
            return [.presence(username: data["username"] as? String ?? env["text"] as? String ?? "", entered: true)]
        case "leave_stream":
            return [.presence(username: data["username"] as? String ?? env["text"] as? String ?? "", entered: false)]
        case "tipped":
            return [.activity(.init(kind: .tip(amount: int(data["how_much"]), note: data["tip_menu_item"] as? String),
                                    username: who, timestamp: Date()))]
        case "followed":
            return [.activity(.init(kind: .follow, username: who, timestamp: Date()))]
        case "subscribed", "resubscribed":
            return [.activity(.init(kind: .subscribe(tier: nil), username: who, timestamp: Date()))]
        case "gifted_subscriptions":
            return [.activity(.init(kind: .subscribe(tier: "gift"), username: who, timestamp: Date()))]
        case "viewer_count_updated":
            return [.viewerCount(int(data["number_of_viewers"]))]
        case "follower_count_updated":
            return [.followerCount(int(data["number_of_followers"]))]
        case "subscriber_count_updated":
            return [.subscriberCount(int(data["number_of_subscribers"]))]
        case "tip_goal_increased":
            return [.tipGoal(current: int(data["current"]), target: nil, title: nil, met: false)]
        case "tip_goal_met":
            let target = int(data["amount"])
            return [.tipGoal(current: target, target: target, title: data["title"] as? String, met: true),
                    .celebration(title: "🎯 Tip goal reached!", detail: (data["title"] as? String) ?? "Goal met", symbol: "target")]
        case "subathon_started", "subathon_extended":
            return [.subathon(expiresAt: (data["expires_at"] as? String).flatMap(rfc3339))]
        case "subathon_ended":
            return [.subathon(expiresAt: nil)]
        case "milestone_completed":
            return [.celebration(title: "🏆 Milestone completed",
                                 detail: "\(data["who"] as? String ?? "") — \(data["title"] as? String ?? "")",
                                 symbol: "flag.checkered")]
        default:
            return []
        }
    }

    private static func decodeStreamEvent(_ envelope: [String: Any]) -> [GatewayMessage] {
        guard let type = envelope["type"] as? String else { return [] }
        let meta = metadata(from: envelope)
        let who = meta["who"] as? String ?? (envelope["text"] as? String ?? "")

        switch type {
        case "Tipped":
            return [.activity(.init(kind: .tip(amount: int(meta["how_much"]), note: meta["tip_menu_item"] as? String),
                                    username: who, timestamp: Date()))]
        case "Followed":
            return [.activity(.init(kind: .follow, username: who, timestamp: Date()))]
        case "Subscribed", "Resubscribed":
            return [.activity(.init(kind: .subscribe(tier: nil), username: who, timestamp: Date()))]
        case "GiftedSubscriptions":
            return [.activity(.init(kind: .subscribe(tier: "gift"), username: who, timestamp: Date()))]
        case "ViewerCountUpdated":
            return [.viewerCount(int(meta["number_of_viewers"]))]
        case "FollowerCountUpdated":
            return [.followerCount(int(meta["number_of_followers"]))]
        case "SubscriberCountUpdated":
            return [.subscriberCount(int(meta["number_of_subscribers"]))]
        case "Started":
            return [.live(true)]
        case "Ended":
            return [.live(false)]

        // Tip goals: Increased carries the running `current`; Met carries the
        // target `amount` + title (see backend update_tip_goal / send_tip_goal_event).
        case "TipGoalIncreased":
            return [.tipGoal(current: int(meta["current"]), target: nil, title: nil, met: false)]
        case "TipGoalMet":
            let target = int(meta["amount"])
            return [.tipGoal(current: target, target: target, title: meta["title"] as? String, met: true),
                    .celebration(title: "🎯 Tip goal reached!",
                                 detail: (meta["title"] as? String) ?? "Goal met", symbol: "target")]

        // Subathon: Started/Extended carry expires_at; Ended clears it.
        case "SubathonStarted", "SubathonExtended":
            return [.subathon(expiresAt: (meta["expires_at"] as? String).flatMap(Self.rfc3339))]
        case "SubathonEnded":
            return [.subathon(expiresAt: nil)]

        case "MilestoneCompleted":
            let title = meta["title"] as? String ?? "Milestone"
            let who = meta["who"] as? String ?? ""
            return [.celebration(title: "🏆 Milestone completed", detail: "\(who) — \(title)", symbol: "flag.checkered")]

        default:
            return []
        }
    }

    private static func rfc3339(_ string: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: string) ?? {
            formatter.formatOptions = [.withInternetDateTime]
            return formatter.date(from: string)
        }()
    }

    /// `metadata` arrives as a JSON-encoded string (`save_stream_event.cr`);
    /// tolerate an object form too.
    private static func metadata(from envelope: [String: Any]) -> [String: Any] {
        if let string = envelope["metadata"] as? String,
           let data = string.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return obj
        }
        return envelope["metadata"] as? [String: Any] ?? [:]
    }

    private static func int(_ any: Any?) -> Int {
        if let i = any as? Int { return i }
        if let d = any as? Double { return Int(d) }
        if let s = any as? String, let i = Int(s) { return i }
        return 0
    }
}

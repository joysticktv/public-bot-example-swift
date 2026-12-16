import Foundation

/// The things a bot can *do* — the write half of the Bot API v1. Each method is
/// one endpoint, kept deliberately small and commented so this file doubles as a
/// worked example of the API. Every call is bearer-authenticated and gated
/// server-side by the bot's granted scope (see the scope column in the README).
struct BotActions {
    let baseURL: URL
    let accessToken: String

    /// SendMessage (`chat:write`) — post a message to chat.
    /// `POST /api/v1/chat/messages`  body: `{"text": "..."}`  → 201 `{sent, send_mode, text}`.
    ///
    /// Who the message appears from is not a request field. It's the bot's
    /// "Messages appear from" setting, and posting as the streamer also needs
    /// the streamer to approve it on their install. Until both are true the
    /// message posts as the bot. The reply's `send_mode` (`bot_identity` or
    /// `user_identity`) says which one actually happened.
    func sendMessage(_ text: String) async throws -> SendMessageResultDTO {
        let data = try await perform("api/v1/chat/messages", method: "POST", json: ["text": text])
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(SendMessageResultDTO.self, from: data)
    }

    /// DeleteMessage (`chat:moderate`) — remove a message from chat.
    /// `DELETE /api/v1/chat/messages/:id`  → 200 `{deleted: true}`.
    func deleteMessage(id: String) async throws {
        try await perform("api/v1/chat/messages/\(id)", method: "DELETE")
    }

    /// MuteUser (`chat:moderate`) — time out the author of a message.
    /// `POST /api/v1/chat/messages/:id/mute`  → 201 `{muted: true, username}`.
    func muteAuthor(ofMessage id: String) async throws {
        try await perform("api/v1/chat/messages/\(id)/mute", method: "POST")
    }

    /// BlockUser (`chat:moderate`) — ban the author of a message.
    /// `POST /api/v1/chat/messages/:id/ban`  → 201 `{banned: true, username}`.
    func banAuthor(ofMessage id: String) async throws {
        try await perform("api/v1/chat/messages/\(id)/ban", method: "POST")
    }

    // MARK: - Whisper (`chat:whisper:write`)

    /// `POST /api/v1/chat/whispers` body `{username, text}` → 201 `{sent, username}`.
    func whisper(username: String, text: String) async throws {
        try await perform("api/v1/chat/whispers", method: "POST", json: ["username": username, "text": text])
    }

    // MARK: - Unban (`chat:moderate`)

    /// `DELETE /api/v1/chat/users/:username/ban` → 200 `{banned: false, username}`.
    func unban(username: String) async throws {
        try await perform("api/v1/chat/users/\(username)/ban", method: "DELETE")
    }

    // MARK: - Moderators (`moderators:manage`)

    /// `POST /api/v1/moderators` body `{username}` → 201 (or 200 if already a mod).
    func addModerator(username: String) async throws {
        try await perform("api/v1/moderators", method: "POST", json: ["username": username])
    }

    /// `DELETE /api/v1/moderators/:username` → 204.
    func removeModerator(username: String) async throws {
        try await perform("api/v1/moderators/\(username)", method: "DELETE")
    }

    // MARK: - Stream settings (`stream:manage`)

    /// `PUT /api/v1/me/stream` body `{stream_title?, chat_welcome_message?, tags?}`.
    /// Only the fields you pass change; tags run the moderation pipeline.
    func updateStream(title: String?, welcome: String?, tags: [String]?) async throws {
        var json: [String: Any] = [:]
        if let title { json["stream_title"] = title }
        if let welcome { json["chat_welcome_message"] = welcome }
        if let tags { json["tags"] = tags }
        try await perform("api/v1/me/stream", method: "PUT", json: json)
    }

    // MARK: - Banned words (`chat:moderate`)

    private struct BannedWords: Decodable { let bannedWords: [String] }

    /// `GET /api/v1/banned-words` → `{banned_words: [...]}`.
    func bannedWords() async throws -> [String] {
        try await words(from: perform("api/v1/banned-words", method: "GET"))
    }

    /// `POST /api/v1/banned-words` body `{word}` → the updated list.
    func addBannedWord(_ word: String) async throws -> [String] {
        try await words(from: perform("api/v1/banned-words", method: "POST", json: ["word": word]))
    }

    /// `DELETE /api/v1/banned-words` body `{word}` → the updated list.
    func removeBannedWord(_ word: String) async throws -> [String] {
        try await words(from: perform("api/v1/banned-words", method: "DELETE", json: ["word": word]))
    }

    private func words(from data: Data) -> [String] {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return (try? decoder.decode(BannedWords.self, from: data))?.bannedWords ?? []
    }

    // MARK: - Shared request plumbing

    @discardableResult
    private func perform(_ path: String, method: String, json: [String: Any]? = nil) async throws -> Data {
        var request = URLRequest(url: baseURL.appendingPathComponent(path))
        request.httpMethod = method
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("joybar/0.1", forHTTPHeaderField: "User-Agent")
        if let json {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: json)
        }

        let (data, response) = try await JoyBarNet.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard (200...299).contains(status) else {
            throw BotAPIClient.APIError.http(status: status, message: Self.message(from: data))
        }
        return data
    }

    private static func message(from data: Data) -> String {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return "" }
        if let message = obj["message"] as? String { return message }
        if let errors = obj["errors"] as? [String: Any], let first = errors.values.first {
            if let list = first as? [String], let msg = list.first { return msg }
            if let msg = first as? String { return msg }
        }
        return ""
    }
}

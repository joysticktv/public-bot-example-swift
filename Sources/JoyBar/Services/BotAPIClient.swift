import Foundation

/// Read client for the JoystickTV Bot API v1. Authenticates with the bot's
/// bearer JWT; all routes resolve the bot + streamer from the token's claims
/// and require an enabled BotInstallation on the channel.
struct BotAPIClient {
    let baseURL: URL
    let accessToken: String

    enum APIError: LocalizedError {
        case http(status: Int, message: String)

        var errorDescription: String? {
            switch self {
            case .http(let status, let message):
                return message.isEmpty ? "HTTP \(status)" : message
            }
        }
    }

    func identity() async throws -> IdentityDTO {
        try await get("api/v1/me/identity")
    }

    func stream() async throws -> StreamDTO {
        try await get("api/v1/me/stream")
    }

    func installation() async throws -> InstallationDTO {
        try await get("api/v1/me")
    }

    /// Total follower count via the paginated list's `total_items` (asking for
    /// a single row — we only want the count).
    func followerCount() async throws -> Int {
        let page: Paginated<UsernameDTO> = try await get("api/v1/followers", query: ["per_page": "1"])
        return page.pagination.totalItems
    }

    /// The channel's moderators (usernames), `moderators:read`.
    /// Followers (usernames only), `followers:read`.
    func followers(perPage: Int = 50) async throws -> [String] {
        let page: Paginated<UsernameDTO> = try await get("api/v1/followers", query: ["per_page": "\(perPage)"])
        return page.items.map(\.username)
    }

    /// Subscribers (usernames only), `subscribers:read`.
    func subscribers(perPage: Int = 50) async throws -> [String] {
        let page: Paginated<UsernameDTO> = try await get("api/v1/subscribers", query: ["per_page": "\(perPage)"])
        return page.items.map(\.username)
    }

    func moderators(perPage: Int = 100) async throws -> [String] {
        let page: Paginated<UsernameDTO> = try await get("api/v1/moderators", query: ["per_page": "\(perPage)"])
        return page.items.map(\.username)
    }

    private func get<T: Decodable>(_ path: String, query: [String: String] = [:]) async throws -> T {
        var comps = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty {
            comps.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        var request = URLRequest(url: comps.url!)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("joybar/0.1", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await JoyBarNet.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard status == 200 else {
            throw APIError.http(status: status, message: Self.errorMessage(from: data))
        }

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(T.self, from: data)
    }

    /// Pull a human-readable message out of the API's error bodies, e.g.
    /// `{"message":"Not found"}` or `{"errors":{"bot":["This bot has not been installed"]}}`.
    private static func errorMessage(from data: Data) -> String {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return "" }
        if let message = obj["message"] as? String { return message }
        if let errors = obj["errors"] as? [String: Any],
           let first = errors.values.first {
            if let list = first as? [String], let msg = list.first { return msg }
            if let msg = first as? String { return msg }
        }
        return ""
    }
}

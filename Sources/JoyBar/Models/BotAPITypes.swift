import Foundation

/// Decodable mirrors of the Bot API v1 serializers (backend
/// `serializers/api/v1/*`). Decoded with `.convertFromSnakeCase`, so the
/// snake_case JSON keys map to these camelCase properties.

/// `GET /api/v1/me/identity` — IdentitySerializer.
struct IdentityDTO: Decodable {
    let channelId: String
    let username: String
    let nickname: String?
    let photoUrl: String?
    let live: Bool
}

/// `GET /api/v1/me/stream` — StreamSerializer.
struct StreamDTO: Decodable {
    let channelId: String
    let live: Bool
    let liveAt: String?        // rfc3339, null when offline
    let streamTitle: String?
    let viewCount: Int
    let tags: [String]
    let onlinePhotoUrl: String?
    let offlinePhotoUrl: String?
}

/// `GET /api/v1/me` — InstallationSerializer.
struct InstallationDTO: Decodable {
    let channel: String
    let bot: String
    let permissions: [String]
}

/// `GET /api/v1/followers` (and other list endpoints) — for_collection envelope.
struct Paginated<Item: Decodable>: Decodable {
    let items: [Item]
    let pagination: PaginationDTO
}

struct PaginationDTO: Decodable {
    let totalItems: Int
    let totalPages: Int
    let perPage: Int
}

struct UsernameDTO: Decodable {
    let username: String
}

/// `POST /api/v1/chat/messages` → 201 `{sent, send_mode, text}`.
struct SendMessageResultDTO: Decodable {
    let sent: Bool
    /// `bot_identity` or `user_identity`: who the message actually posted as.
    let sendMode: String
    let text: String

    var postedAsStreamer: Bool { sendMode == "user_identity" }
}

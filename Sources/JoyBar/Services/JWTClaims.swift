import Foundation

/// Minimal decoder for the bot access token's JWT payload. Joystick bakes the
/// bot identity and granted scopes into the token, so we read them locally
/// instead of hitting an introspection endpoint.
///
/// Payload claims observed: `bot_id`, `channel_id`, `scope` (space-delimited),
/// plus `exp`/`nbf`/`iat`/`aud`. We do NOT verify the signature — this is only
/// to display identity/scope; the server validates the token on every call.
struct JWTClaims {
    let botID: String?
    let channelID: String?
    let scopes: [String]
    let expiresAt: Date?

    init?(jwt: String) {
        let segments = jwt.split(separator: ".")
        guard segments.count >= 2,
              let data = Self.base64URLDecode(String(segments[1])),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }

        botID = obj["bot_id"] as? String
        channelID = obj["channel_id"] as? String
        scopes = (obj["scope"] as? String)?.split(separator: " ").map(String.init) ?? []
        expiresAt = (obj["exp"] as? Double).map { Date(timeIntervalSince1970: $0) }
    }

    func hasScope(_ scope: String) -> Bool { scopes.contains(scope) }

    private static func base64URLDecode(_ input: String) -> Data? {
        var s = input.replacingOccurrences(of: "-", with: "+")
                     .replacingOccurrences(of: "_", with: "/")
        while s.count % 4 != 0 { s.append("=") }
        return Data(base64Encoded: s)
    }
}

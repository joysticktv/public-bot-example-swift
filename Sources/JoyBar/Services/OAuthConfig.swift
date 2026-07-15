import Foundation

/// OAuth settings for the public (PKCE) bot flow. Base URL + client id drive
/// everything. Read from a `JOYBAR_*` env var (dev) or UserDefaults (a
/// Finder-launched .app, set via `defaults write tv.joystick.joybar …`).
struct OAuthConfig {
    var baseURL: URL
    /// Backend API + socket host. On production the frontend (`joystick.tv`) and
    /// the API (`api.joystick.tv`) are separate hosts — the frontend's Cloudflare
    /// bot-management challenges the `/cable` WebSocket, so REST + gateway must go
    /// direct to the API subdomain. Defaults to `baseURL` (single-host dev deploys).
    var apiBaseURL: URL
    var clientID: String
    var scope: String
    var redirectPath: String
    /// Opt into the v2 event envelope (`JOYBAR_EVENT_V2=1`). Off = the v1 stream.
    var eventV2: Bool
    /// Skip TLS verification for a self-signed dev deploy (`JOYBAR_INSECURE=1`).
    var insecure: Bool

    static func fromEnvironment() -> OAuthConfig {
        let env = ProcessInfo.processInfo.environment
        func value(_ key: String) -> String? {
            env[key] ?? UserDefaults.standard.string(forKey: key)
        }
        func flag(_ key: String) -> Bool {
            ["1", "true", "yes"].contains((value(key) ?? "").lowercased())
        }
        func url(_ s: String) -> URL { URL(string: s.hasSuffix("/") ? String(s.dropLast()) : s)! }
        let base = value("JOYBAR_BASE_URL") ?? "https://joystick.tv"
        let apiBase = value("JOYBAR_API_BASE_URL") ?? base
        return OAuthConfig(
            baseURL: url(base),
            apiBaseURL: url(apiBase),
            clientID: value("JOYBAR_CLIENT_ID") ?? "",
            scope: value("JOYBAR_SCOPE") ?? "bot",
            redirectPath: value("JOYBAR_REDIRECT_PATH") ?? "/callback",
            eventV2: flag("JOYBAR_EVENT_V2"),
            insecure: flag("JOYBAR_INSECURE")
        )
    }

    /// Frontend consent page (browser).
    var authorizeURL: URL { baseURL.appendingPathComponent("oauth/authorize") }
    /// Backend token endpoint (on the API host).
    var tokenURL: URL { apiBaseURL.appendingPathComponent("api/oauth/token") }
    /// ActionCable endpoint (`/cable`) on the API host, scheme swapped to ws/wss.
    var cableURL: URL {
        var comps = URLComponents(url: apiBaseURL, resolvingAgainstBaseURL: false)!
        comps.scheme = (comps.scheme == "http") ? "ws" : "wss"
        comps.path = "/cable"
        return comps.url!
    }
}

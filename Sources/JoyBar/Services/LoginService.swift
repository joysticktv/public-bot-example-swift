import Foundation
import AppKit

/// Runs the full public-client (PKCE) login: a Swift port of the Python
/// example's `oauth.login`. Opens the system browser to the consent page,
/// catches the loopback redirect, and exchanges the code for tokens.
struct LoginService {
    enum LoginError: LocalizedError {
        case missingClientID
        case stateMismatch
        case authorizationFailed(String)
        case noCode
        case tokenExchangeFailed(Int, String)

        var errorDescription: String? {
            switch self {
            case .missingClientID:
                return "Set JOYBAR_CLIENT_ID to your public bot's OAuth client id."
            case .stateMismatch:
                return "State mismatch — possible CSRF; aborting."
            case .authorizationFailed(let e):
                return "Authorization failed: \(e)"
            case .noCode:
                return "No authorization code in the redirect."
            case .tokenExchangeFailed(let code, let body):
                return "Token exchange failed (\(code)): \(body)"
            }
        }
    }

    let config: OAuthConfig

    /// Returns the raw token-endpoint JSON on success.
    func run() async throws -> Data {
        guard !config.clientID.isEmpty else { throw LoginError.missingClientID }

        let pkce = PKCE()
        let state = UUID().uuidString

        let server = LoopbackServer()
        let port = try await server.start()
        let redirectURI = "http://127.0.0.1:\(port)\(config.redirectPath)"

        var comps = URLComponents(url: config.authorizeURL, resolvingAgainstBaseURL: false)!
        comps.queryItems = [
            .init(name: "client_id", value: config.clientID),
            .init(name: "scope", value: config.scope),
            .init(name: "state", value: state),
            .init(name: "response_type", value: "code"),
            .init(name: "code_challenge", value: pkce.challenge),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "redirect_uri", value: redirectURI),
        ]
        let authorizeURL = comps.url!

        await MainActor.run { _ = NSWorkspace.shared.open(authorizeURL) }

        let params = try await server.waitForRedirect()
        if let error = params["error"] { throw LoginError.authorizationFailed(error) }
        guard params["state"] == state else { throw LoginError.stateMismatch }
        guard let code = params["code"] else { throw LoginError.noCode }

        return try await exchange(code: code, verifier: pkce.verifier, redirectURI: redirectURI)
    }

    /// Exchange a refresh token for a fresh access/refresh pair. Joystick rotates
    /// refresh tokens, so the caller MUST persist the new pair this returns.
    func refresh(refreshToken: String) async throws -> Data {
        var request = URLRequest(url: config.tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("joybar/0.1", forHTTPHeaderField: "User-Agent")
        request.httpBody = formURLEncode([
            "grant_type": "refresh_token",
            "refresh_token": refreshToken,
            "client_id": config.clientID,
        ])

        let (data, response) = try await JoyBarNet.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard status == 200 else {
            throw LoginError.tokenExchangeFailed(status, String(data: data, encoding: .utf8) ?? "")
        }
        return data
    }

    /// Revoke the grant server-side (RFC 7009). Revoking the refresh token kills
    /// the installation's refresh grant; the short-lived access JWT then expires
    /// on its own. Best-effort — revoke returns 200 even for an unknown token.
    func revoke(refreshToken: String) async {
        var request = URLRequest(url: config.apiBaseURL.appendingPathComponent("api/oauth/revoke"))
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("joybar/0.1", forHTTPHeaderField: "User-Agent")
        request.httpBody = formURLEncode([
            "token": refreshToken,
            "token_type_hint": "refresh_token",
            "client_id": config.clientID,
        ])
        _ = try? await JoyBarNet.shared.data(for: request)
    }

    /// Introspect an access token (RFC 7662). Public clients authenticate by
    /// passing `client_id` as a form param. Returns the decoded JSON body
    /// (`active`, `scope`, `exp`, `username`, …).
    func introspect(accessToken: String) async throws -> [String: Any] {
        var request = URLRequest(url: config.apiBaseURL.appendingPathComponent("api/oauth/introspect"))
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("joybar/0.1", forHTTPHeaderField: "User-Agent")
        request.httpBody = formURLEncode(["token": accessToken, "client_id": config.clientID])

        let (data, response) = try await JoyBarNet.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard status == 200 else {
            throw LoginError.tokenExchangeFailed(status, String(data: data, encoding: .utf8) ?? "")
        }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    private func exchange(code: String, verifier: String, redirectURI: String) async throws -> Data {
        var request = URLRequest(url: config.tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("joybar/0.1", forHTTPHeaderField: "User-Agent")
        request.httpBody = formURLEncode([
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": redirectURI,
            "client_id": config.clientID,
            "code_verifier": verifier,
        ])

        let (data, response) = try await JoyBarNet.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard status == 200 else {
            throw LoginError.tokenExchangeFailed(status, String(data: data, encoding: .utf8) ?? "")
        }
        return data
    }

    private func formURLEncode(_ fields: [String: String]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let body = fields.map { key, value in
            let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(k)=\(v)"
        }.joined(separator: "&")
        return Data(body.utf8)
    }
}

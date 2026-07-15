import Foundation

/// Realtime connection to Joystick's ActionCable gateway
/// (`wss://<host>/cable`, channel `GatewayChannel`).
///
/// Auth: the `?token=` query param is the bot's bearer JWT (the cable accepts
/// `aud:"application"` tokens). The token is updatable so a rotated JWT is
/// picked up on the next (re)connect — see `AppModel.refreshTokens`.
///
/// Runs an auto-reconnecting loop with exponential backoff so a menu-bar app
/// that's open all day survives network blips and deploy restarts.
final class GatewayClient {
    struct Config {
        let cableURL: URL
        let token: String        // bearer JWT
        var eventVersion: String? = nil   // "v2" opts into the v2 envelope stream
    }

    var onMessages: (([GatewayMessage]) -> Void)?
    var onStatus: ((String) -> Void)?
    var onConnectionChange: ((Bool) -> Void)?

    private let cableURL: URL
    private var token: String
    private let identifier: String
    private var task: URLSessionWebSocketTask?
    private var runner: Task<Void, Never>?
    private var stopped = false

    private static let maxBackoff: UInt64 = 30

    init(config: Config) {
        self.cableURL = config.cableURL
        self.token = config.token
        if let version = config.eventVersion {
            self.identifier = "{\"channel\":\"GatewayChannel\",\"event_version\":\"\(version)\"}"
        } else {
            self.identifier = #"{"channel":"GatewayChannel"}"#
        }
    }

    /// Swap in a fresh token (e.g. after a bearer-token refresh). Takes effect
    /// on the next connection; call `reconnect()` to apply it immediately.
    func updateToken(_ token: String) { self.token = token }

    /// Drop the current socket; the reconnect loop re-dials with the current token.
    func reconnect() { task?.cancel(with: .goingAway, reason: nil) }

    /// Send an outbound `GatewayChannel#perform` action (e.g. `send_whisper`,
    /// `send_message`). The ActionCable frame nests the action `data` as a
    /// JSON-encoded string, matching the server's parser.
    func perform(action: String, data: [String: String]) {
        var payload = data
        payload["action"] = action
        guard let dataJSON = try? JSONSerialization.data(withJSONObject: payload),
              let dataString = String(data: dataJSON, encoding: .utf8) else { return }
        Task { await send(["command": "message", "identifier": identifier, "data": dataString]) }
    }

    func connect() {
        stopped = false
        runner = Task { [weak self] in await self?.runLoop() }
    }

    func disconnect() {
        stopped = true
        runner?.cancel()
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
    }

    /// Reconnect loop: each pass runs one socket lifetime, then backs off and
    /// retries until `disconnect()`. Backoff resets after a healthy session.
    private func runLoop() async {
        var backoff: UInt64 = 1
        while !stopped && !Task.isCancelled {
            let healthy = await runConnection()
            onConnectionChange?(false)
            if stopped || Task.isCancelled { break }
            if healthy { backoff = 1 }
            onStatus?("Reconnecting in \(backoff)s…")
            try? await Task.sleep(nanoseconds: backoff * 1_000_000_000)
            backoff = min(backoff * 2, Self.maxBackoff)
        }
    }

    /// One socket lifetime. Returns true if it confirmed a subscription (a
    /// healthy session), so the caller can reset backoff.
    private func runConnection() async -> Bool {
        var comps = URLComponents(url: cableURL, resolvingAgainstBaseURL: false)!
        comps.queryItems = [URLQueryItem(name: "token", value: token)]
        // Must offer the ActionCable subprotocol: the server negotiates
        // `actioncable-v1-json`, and URLSessionWebSocketTask rejects the
        // handshake ("bad response") if the client didn't offer it.
        let task = JoyBarNet.shared.webSocketTask(with: comps.url!, protocols: ["actioncable-v1-json"])
        self.task = task
        task.resume()

        var healthy = false
        while !stopped && !Task.isCancelled {
            do {
                let text: String
                switch try await task.receive() {
                case .string(let s): text = s
                case .data(let d): text = String(data: d, encoding: .utf8) ?? ""
                @unknown default: text = ""
                }
                if handle(text) { healthy = true }
            } catch {
                if !stopped && !Task.isCancelled {
                    onStatus?("Gateway disconnected: \(error.localizedDescription)")
                }
                break
            }
        }
        task.cancel(with: .goingAway, reason: nil)
        return healthy
    }

    /// Returns true when this frame confirms the subscription.
    @discardableResult
    private func handle(_ text: String) -> Bool {
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }

        if let type = obj["type"] as? String {
            switch type {
            case "welcome":
                Task { await send(["command": "subscribe", "identifier": identifier]) }
            case "confirm_subscription":
                onStatus?("Gateway connected")
                onConnectionChange?(true)
                return true
            case "reject_subscription":
                onStatus?("Gateway rejected subscription")
            default:
                break   // ping / disconnect / etc.
            }
            return false
        }

        if let envelope = obj["message"] as? [String: Any] {
            let messages = GatewayEventDecoder.decode(envelope: envelope)
            if !messages.isEmpty { onMessages?(messages) }
        }
        return false
    }

    private func send(_ object: [String: Any]) async {
        guard let data = try? JSONSerialization.data(withJSONObject: object),
              let text = String(data: data, encoding: .utf8) else { return }
        try? await task?.send(.string(text))
    }
}

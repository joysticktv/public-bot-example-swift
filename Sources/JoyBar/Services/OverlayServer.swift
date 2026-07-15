import Foundation
import Network

/// A tiny loopback HTTP server that serves the OBS overlay page and a live
/// `/config.json` (bearer token, cable host, enabled overlays). OBS points at
/// `http://127.0.0.1:<port>/` once; toggling overlays / rotating the token in
/// JoyBar just updates the JSON the page polls — no re-pointing.
final class OverlayServer {
    struct Test { var id: Int; var kind: String; var user: String; var amount: Int; var text: String }

    struct Config {
        var host: String = ""            // cable host, e.g. joystick.tv
        var token: String = ""           // current bearer JWT
        var overlays: [String: Bool] = [:]
        var positions: [String: String] = [:]
        var test: Test?                  // a one-shot test event the page fires once
        var media: [String: String] = [:] // key → local file path (served at /media/<key>)
        var mediaVersion: Int = 0        // bumps when any media path changes
    }

    let port: UInt16
    private var listener: NWListener?
    private var config = Config()
    private let lock = NSLock()

    init(port: UInt16 = 7842) { self.port = port }

    var isRunning: Bool { listener != nil }

    /// Update the served snapshot (called from the main actor on changes).
    func update(_ newConfig: Config) {
        lock.lock(); config = newConfig; lock.unlock()
    }

    func start() {
        guard listener == nil else { return }
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        // Bind loopback only — OBS runs on the same Mac.
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1",
                                                           port: NWEndpoint.Port(rawValue: port)!)
        guard let listener = try? NWListener(using: params) else { return }
        self.listener = listener
        listener.newConnectionHandler = { [weak self] conn in self?.handle(conn) }
        listener.start(queue: .global(qos: .userInitiated))
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func snapshot() -> Config { lock.lock(); defer { lock.unlock() }; return config }

    private func handle(_ conn: NWConnection) {
        conn.start(queue: .global())
        conn.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, _, _ in
            guard let self else { conn.cancel(); return }
            let path = (data.flatMap { String(data: $0, encoding: .utf8) }).flatMap(Self.path) ?? "/"
            let (status, type, body) = self.route(path)
            let header = "HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\n"
                + "Content-Length: \(body.count)\r\nAccess-Control-Allow-Origin: *\r\n"
                + "Cache-Control: no-store\r\nConnection: close\r\n\r\n"
            var out = Data(header.utf8); out.append(body)
            conn.send(content: out, completion: .contentProcessed { _ in conn.cancel() })
        }
    }

    private func route(_ path: String) -> (String, String, Data) {
        switch path {
        case "/", "/index.html", "/overlay":
            return ("200 OK", "text/html; charset=utf-8", Data(OverlayAssets.compositeHTML.utf8))
        case "/config.json":
            return ("200 OK", "application/json", Data(configJSON().utf8))
        default:
            if path.hasPrefix("/media/") {
                let key = String(path.dropFirst("/media/".count))
                if let filePath = snapshot().media[key], !filePath.isEmpty,
                   let bytes = try? Data(contentsOf: URL(fileURLWithPath: filePath)) {
                    return ("200 OK", Self.contentType(filePath), bytes)
                }
            }
            return ("404 Not Found", "text/plain", Data("Not found".utf8))
        }
    }

    private static func contentType(_ path: String) -> String {
        switch (path as NSString).pathExtension.lowercased() {
        case "gif":          return "image/gif"
        case "png":          return "image/png"
        case "jpg", "jpeg":  return "image/jpeg"
        case "webp":         return "image/webp"
        case "apng":         return "image/apng"
        default:             return "application/octet-stream"
        }
    }

    private func configJSON() -> String {
        let c = snapshot()
        let overlays = c.overlays.map { "\"\($0.key)\":\($0.value)" }.joined(separator: ",")
        let positions = c.positions.map { "\"\($0.key)\":\"\($0.value)\"" }.joined(separator: ",")
        let token = c.token.replacingOccurrences(of: "\"", with: "")
        var test = "null"
        if let t = c.test {
            test = "{\"id\":\(t.id),\"kind\":\"\(t.kind)\",\"user\":\"\(Self.esc(t.user))\",\"amount\":\(t.amount),\"text\":\"\(Self.esc(t.text))\"}"
        }
        // Expose which media keys are set (booleans) — not the file paths.
        let media = c.media.map { "\"\($0.key)\":\($0.value.isEmpty ? false : true)" }.joined(separator: ",")
        return "{\"host\":\"\(c.host)\",\"token\":\"\(token)\",\"overlays\":{\(overlays)},\"positions\":{\(positions)},\"test\":\(test),\"media\":{\(media)},\"mediaVer\":\(c.mediaVersion)}"
    }

    private static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }

    /// Pull the request path out of an HTTP start line: `GET /path?q HTTP/1.1`.
    private static func path(from request: String) -> String? {
        guard let line = request.split(separator: "\r\n").first else { return nil }
        let parts = line.split(separator: " ")
        guard parts.count >= 2 else { return nil }
        return String(parts[1].split(separator: "?").first ?? "/")
    }
}

import Foundation
import Network

/// A one-shot loopback HTTP listener that catches the OAuth redirect on an
/// OS-assigned port (RFC 8252 §7.3) — the Swift counterpart of the Python
/// example's `http.server`. Start it, read the port, then await the single
/// redirect that carries `?code=&state=`.
final class LoopbackServer {
    private var listener: NWListener?
    private var codeContinuation: CheckedContinuation<[String: String], Error>?
    private var pending: [String: String]?
    private var didResume = false
    private var startResumed = false
    private let lock = NSLock()

    /// Bind a random loopback port and return it once the listener is ready.
    func start() async throws -> UInt16 {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        let listener = try NWListener(using: params)
        self.listener = listener
        listener.newConnectionHandler = { [weak self] conn in self?.handle(conn) }

        return try await withCheckedThrowingContinuation { cont in
            listener.stateUpdateHandler = { [weak self] state in
                let outcome: Result<UInt16, Error>?
                switch state {
                case .ready:            outcome = .success(listener.port?.rawValue ?? 0)
                case .failed(let error): outcome = .failure(error)
                default:                outcome = nil
                }
                guard let outcome, let self else { return }
                self.lock.lock()
                let firstResume = !self.startResumed
                self.startResumed = true
                self.lock.unlock()
                if firstResume { cont.resume(with: outcome) }
            }
            listener.start(queue: .global(qos: .userInitiated))
        }
    }

    /// Await the redirect request; returns its parsed query parameters. Safe to
    /// call before or after the redirect actually lands.
    func waitForRedirect() async throws -> [String: String] {
        try await withCheckedThrowingContinuation { cont in
            lock.lock()
            if let pending {
                lock.unlock()
                cont.resume(returning: pending)
            } else {
                codeContinuation = cont
                lock.unlock()
            }
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func handle(_ conn: NWConnection) {
        conn.start(queue: .global())
        conn.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, _, _ in
            guard let self else { conn.cancel(); return }
            let params = data.flatMap { String(data: $0, encoding: .utf8) }
                .map(self.parseQuery) ?? [:]

            let body = "<html><body style='font-family:-apple-system;text-align:center;padding-top:3rem'>"
                + "<h3>Authorization received.</h3>"
                + "<p>You can close this window and return to JoyBar.</p></body></html>"
            let response = "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\n"
                + "Content-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
            conn.send(content: Data(response.utf8), completion: .contentProcessed { _ in conn.cancel() })

            self.resume(with: params)
        }
    }

    private func resume(with params: [String: String]) {
        lock.lock()
        if didResume { lock.unlock(); return }
        didResume = true
        let cont = codeContinuation
        codeContinuation = nil
        if cont == nil { pending = params }
        lock.unlock()

        cont?.resume(returning: params)
        stop()
    }

    /// Pull the query dict out of an HTTP request's start line, e.g.
    /// `GET /callback?code=abc&state=xyz HTTP/1.1`.
    private func parseQuery(from request: String) -> [String: String] {
        guard let startLine = request.split(separator: "\r\n").first else { return [:] }
        let fields = startLine.split(separator: " ")
        guard fields.count >= 2,
              let comps = URLComponents(string: "http://127.0.0.1" + fields[1]) else { return [:] }
        var dict: [String: String] = [:]
        for item in comps.queryItems ?? [] { dict[item.name] = item.value }
        return dict
    }
}

import Foundation

/// A shared URLSession that optionally trusts a self-signed certificate, for
/// pointing JoyBar at a dev deploy (`JOYBAR_INSECURE=1`). In the default
/// (secure) case it's just `URLSession.shared`. Decided once from the
/// environment at launch — never enable it against production.
enum JoyBarNet {
    static let shared: URLSession = {
        if OAuthConfig.fromEnvironment().insecure {
            return URLSession(configuration: .default, delegate: InsecureTrustDelegate(), delegateQueue: nil)
        }
        return .shared
    }()
}

/// Accepts any server trust — dev-only, gated behind `JOYBAR_INSECURE`.
private final class InsecureTrustDelegate: NSObject, URLSessionDelegate {
    func urlSession(_ session: URLSession,
                    didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }
}

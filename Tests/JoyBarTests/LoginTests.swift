import XCTest
import CryptoKit
@testable import JoyBar

final class LoginTests: XCTestCase {

    // PKCE challenge must equal base64url(SHA256(verifier)), padding stripped —
    // the same derivation the Python reference uses and Joystick verifies.
    func testPKCEChallengeMatchesS256() {
        let pkce = PKCE()
        let digest = SHA256.hash(data: Data(pkce.verifier.utf8))
        let expected = Data(digest).base64URLEncodedString()
        XCTAssertEqual(pkce.challenge, expected)
        XCTAssertEqual(pkce.challenge.count, 43)             // 256 bits → 43 base64url chars
        XCTAssertFalse(pkce.challenge.contains("="))         // padding stripped
        XCTAssertFalse(pkce.challenge.contains("+"))         // URL-safe alphabet
        XCTAssertFalse(pkce.challenge.contains("/"))
    }

    func testPKCEVerifiersAreUnique() {
        XCTAssertNotEqual(PKCE().verifier, PKCE().verifier)
    }

    // The loopback server must bind a port and hand back the redirect's query
    // params — the core of catching the OAuth code without a browser.
    func testLoopbackServerCapturesRedirectParams() async throws {
        let server = LoopbackServer()
        let port = try await server.start()
        XCTAssertGreaterThan(port, 0)

        let redirect = URL(string: "http://127.0.0.1:\(port)/callback?code=abc123&state=xyz789")!
        Task { _ = try? await URLSession.shared.data(from: redirect) }

        let params = try await server.waitForRedirect()
        XCTAssertEqual(params["code"], "abc123")
        XCTAssertEqual(params["state"], "xyz789")
    }

    // The bot JWT carries identity + scopes; we decode the payload locally
    // (no signature check) using Joystick's actual claim shape.
    func testJWTClaimsDecodeIdentityAndScopes() {
        let payload = #"{"bot_id":"bot-123","channel_id":"chan-abc","scope":"identity:read stream:read chat:write","exp":1783038674}"#
        let b64 = Data(payload.utf8).base64URLEncodedString()   // uses our URL-safe, unpadded encoder
        let jwt = "header.\(b64).sig"

        let claims = JWTClaims(jwt: jwt)
        XCTAssertNotNil(claims)
        XCTAssertEqual(claims?.botID, "bot-123")
        XCTAssertEqual(claims?.channelID, "chan-abc")
        XCTAssertEqual(claims?.scopes, ["identity:read", "stream:read", "chat:write"])
        XCTAssertTrue(claims?.hasScope("stream:read") ?? false)
        XCTAssertFalse(claims?.hasScope("followers:read") ?? true)
    }

    func testJWTClaimsRejectsMalformed() {
        XCTAssertNil(JWTClaims(jwt: "not-a-jwt"))
    }

    // Bot API v1 DTOs must decode the serializers' snake_case JSON via
    // .convertFromSnakeCase — guards against field drift vs the backend.
    func testStreamDTODecodesFromSerializerShape() throws {
        let json = """
        {"channel_id":"abc","live":true,"live_at":"2026-07-02T20:00:00Z",
         "stream_title":"hi","view_count":42,"tags":["nsfw"],
         "online_photo_url":"https://x/on.jpg","offline_photo_url":null}
        """
        let d = JSONDecoder(); d.keyDecodingStrategy = .convertFromSnakeCase
        let stream = try d.decode(StreamDTO.self, from: Data(json.utf8))
        XCTAssertTrue(stream.live)
        XCTAssertEqual(stream.viewCount, 42)
        XCTAssertEqual(stream.streamTitle, "hi")
        XCTAssertEqual(stream.channelId, "abc")
    }

    func testSendMessageResultReportsSendMode() throws {
        let d = JSONDecoder(); d.keyDecodingStrategy = .convertFromSnakeCase
        let asStreamer = try d.decode(SendMessageResultDTO.self,
            from: Data(#"{"sent":true,"send_mode":"user_identity","text":"hi"}"#.utf8))
        XCTAssertTrue(asStreamer.sent)
        XCTAssertTrue(asStreamer.postedAsStreamer)
        let asBot = try d.decode(SendMessageResultDTO.self,
            from: Data(#"{"sent":true,"send_mode":"bot_identity","text":"hi"}"#.utf8))
        XCTAssertFalse(asBot.postedAsStreamer)
    }

    // Gateway envelopes → GatewayMessage. Shapes mirror the backend
    // serializers and StreamEvent metadata (a JSON-encoded string).
    func testDecodeChatMessage() {
        let envelope: [String: Any] = [
            "event": "ChatMessage",
            "text": "hello bot",
            "messageId": "msg-42",
            "author": ["username": "nightowl"],
        ]
        let out = GatewayEventDecoder.decode(envelope: envelope)
        guard case .activity(let event)? = out.first, case .chat(let text) = event.kind else {
            return XCTFail("expected a chat activity")
        }
        XCTAssertEqual(text, "hello bot")
        XCTAssertEqual(event.username, "nightowl")
        XCTAssertEqual(event.messageId, "msg-42")   // needed for moderation
    }

    func testDecodeTippedStreamEventWithStringMetadata() {
        let envelope: [String: Any] = [
            "event": "StreamEvent",
            "type": "Tipped",
            "metadata": #"{"who":"bigtipper","what":"Tipped","how_much":100,"tip_menu_item":"keep it up!"}"#,
        ]
        let out = GatewayEventDecoder.decode(envelope: envelope)
        guard case .activity(let event)? = out.first, case .tip(let amount, let note) = event.kind else {
            return XCTFail("expected a tip activity")
        }
        XCTAssertEqual(amount, 100)
        XCTAssertEqual(note, "keep it up!")
        XCTAssertEqual(event.username, "bigtipper")
    }

    func testDecodeViewerCountUpdated() {
        let envelope: [String: Any] = [
            "event": "StreamEvent",
            "type": "ViewerCountUpdated",
            "metadata": #"{"number_of_viewers":42}"#,
        ]
        XCTAssertEqual(GatewayEventDecoder.decode(envelope: envelope), [.viewerCount(42)])
    }

    func testDecodeFollowedAndStartStop() {
        let followed: [String: Any] = ["event": "StreamEvent", "type": "Followed", "metadata": #"{"who":"quietlurker"}"#]
        guard case .activity(let e)? = GatewayEventDecoder.decode(envelope: followed).first, case .follow = e.kind else {
            return XCTFail("expected a follow")
        }
        XCTAssertEqual(e.username, "quietlurker")

        let ended: [String: Any] = ["event": "StreamEvent", "type": "Ended", "metadata": "{}"]
        XCTAssertEqual(GatewayEventDecoder.decode(envelope: ended), [.live(false)])
    }

    func testDecodeUserPresence() {
        let enter: [String: Any] = ["event": "UserPresence", "type": "enter_stream", "text": "nightowl"]
        XCTAssertEqual(GatewayEventDecoder.decode(envelope: enter), [.presence(username: "nightowl", entered: true)])
        let leave: [String: Any] = ["event": "UserPresence", "type": "leave_stream", "text": "nightowl"]
        XCTAssertEqual(GatewayEventDecoder.decode(envelope: leave), [.presence(username: "nightowl", entered: false)])
    }

    // v2 envelope (PR #6706): flat `type` + `data` object, snake_case.
    func testDecodeV2TippedEnvelope() {
        let env: [String: Any] = ["v": 2, "type": "tipped", "channel_id": "abc",
                                  "occurred_at": "2026-07-06T20:00:00Z", "text": "tipped 100",
                                  "data": ["who": "bigtipper", "how_much": 100, "tip_menu_item": "keep it up!"]]
        guard case .activity(let event)? = GatewayEventDecoder.decode(envelope: env).first,
              case .tip(let amount, let note) = event.kind else { return XCTFail("expected a tip") }
        XCTAssertEqual(amount, 100)
        XCTAssertEqual(note, "keep it up!")
        XCTAssertEqual(event.username, "bigtipper")
    }

    func testDecodeV2ChatAndPresence() {
        // Real captured v2 chat shape: message id lives in data.id (snake_case body).
        let chat: [String: Any] = ["v": 2, "type": "new_message", "text": "testing",
                                   "data": ["id": "20c6cfbc", "type": "new_message", "text": "testing",
                                            "author": ["username": "RandomUser1"], "streamer": ["username": "Streamer13"]]]
        guard case .activity(let e)? = GatewayEventDecoder.decode(envelope: chat).first,
              case .chat(let text) = e.kind else { return XCTFail("expected chat") }
        XCTAssertEqual(text, "testing"); XCTAssertEqual(e.username, "RandomUser1"); XCTAssertEqual(e.messageId, "20c6cfbc")

        let enter: [String: Any] = ["v": 2, "type": "enter_stream", "data": ["username": "lurker"]]
        XCTAssertEqual(GatewayEventDecoder.decode(envelope: enter), [.presence(username: "lurker", entered: true)])
    }

    func testDecodeV2Subathon() {
        let env: [String: Any] = ["v": 2, "type": "subathon_started", "data": ["expires_at": "2026-07-06T21:00:00Z"]]
        guard case .subathon(let expires)? = GatewayEventDecoder.decode(envelope: env).first else {
            return XCTFail("expected subathon")
        }
        XCTAssertNotNil(expires)
    }

    func testDecodeSubathonStarted() {
        let env: [String: Any] = ["event": "StreamEvent", "type": "SubathonStarted",
                                  "metadata": #"{"expires_at":"2026-07-03T20:00:00Z"}"#]
        guard case .subathon(let expires)? = GatewayEventDecoder.decode(envelope: env).first else {
            return XCTFail("expected a subathon message")
        }
        XCTAssertNotNil(expires)
    }

    func testDecodeTipGoalMet() {
        let env: [String: Any] = ["event": "StreamEvent", "type": "TipGoalMet",
                                  "metadata": #"{"what":"TipGoalMet","who":"x","title":"New toy","amount":500}"#]
        let out = GatewayEventDecoder.decode(envelope: env)
        guard case .tipGoal(let current, let target, let title, let met) = out.first else {
            return XCTFail("expected a tip goal message")
        }
        XCTAssertEqual(current, 500)
        XCTAssertEqual(target, 500)
        XCTAssertEqual(title, "New toy")
        XCTAssertTrue(met)
        XCTAssertTrue(out.contains { if case .celebration = $0 { return true }; return false })
    }

    func testFollowersEnvelopeDecodesCount() throws {
        let json = """
        {"items":[{"username":"a"}],
         "pagination":{"next_page":null,"previous_page":null,"total_items":1284,"total_pages":1284,"per_page":1}}
        """
        let d = JSONDecoder(); d.keyDecodingStrategy = .convertFromSnakeCase
        let page = try d.decode(Paginated<UsernameDTO>.self, from: Data(json.utf8))
        XCTAssertEqual(page.pagination.totalItems, 1284)
        XCTAssertEqual(page.items.first?.username, "a")
    }

    // Tokens must decode from the snake_case JSON the token endpoint (and the
    // Python tokens.json) produce.
    func testTokensDecodeFromSnakeCase() throws {
        let json = """
        {"access_token":"tok","token_type":"Bearer","expires_in":3600,"refresh_token":"ref"}
        """
        let tokens = try Tokens.decode(Data(json.utf8))
        XCTAssertEqual(tokens.accessToken, "tok")
        XCTAssertEqual(tokens.refreshToken, "ref")
        XCTAssertEqual(tokens.expiresIn, 3600)
    }
}

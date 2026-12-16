import Foundation
import Combine
import AppKit   // NSSound, NSOpenPanel
import UniformTypeIdentifiers

/// The single source of truth for the UI. Publishes account state, the activity
/// feed, and the derived menu-bar summary. Owns authentication (Keychain-backed
/// PKCE login + refresh), the Bot API reads/writes, the realtime gateway, and
/// the opt-in automations.
@MainActor
final class AppModel: ObservableObject {
    @Published var account: Account = .placeholder
    @Published var totals: DailyTotals = DailyTotals()
    @Published var events: [ActivityEvent] = []
    @Published var menuBarSummary: MenuBarSummary = .offline
    @Published var isAuthorized: Bool = false
    @Published var isBusy: Bool = false
    @Published var gatewayConnected: Bool = false
    @Published var subscriberCount: Int?      // total, from SubscriberCountUpdated (gateway only)
    @Published var botName: String?           // GET /api/v1/me
    @Published var moderators: [String] = []  // GET /api/v1/moderators
    @Published var bannedWords: [String] = [] // GET/POST/DELETE /api/v1/banned-words
    @Published var followers: [String] = []   // GET /api/v1/followers
    @Published var subscribers: [String] = [] // GET /api/v1/subscribers
    @Published var introspection: String?     // POST /api/oauth/introspect (RFC 7662)
    // Preferences — persisted so they survive relaunch.
    @Published var soundEnabled = Prefs.bool("sound", default: true) { didSet { Prefs.set("sound", soundEnabled) } }
    @Published var notificationsEnabled = Prefs.bool("notifications", default: true) { didSet { Prefs.set("notifications", notificationsEnabled) } }
    @Published var launchAtLogin: Bool = false   // backed by the system, not UserDefaults
    // Automations default off — they post to your chat, so opt in.
    @Published var commandsEnabled = Prefs.bool("commands", default: false) { didSet { Prefs.set("commands", commandsEnabled) } }
    @Published var greeterEnabled = Prefs.bool("greeter", default: false) { didSet { Prefs.set("greeter", greeterEnabled) } }
    @Published var whisperThanksEnabled = Prefs.bool("whisperThanks", default: false) { didSet { Prefs.set("whisperThanks", whisperThanksEnabled) } }
    @Published var ttsEnabled = Prefs.bool("tts", default: false) { didSet { Prefs.set("tts", ttsEnabled) } }
    @Published var statusMessage: String?
    /// Outcome of the last chat send, shown under the compose box: which
    /// transport, and (over REST) who the server says it posted as.
    @Published private(set) var lastSendResult: String?

    // Live goals + subathon
    @Published var tipGoal: TipGoal?
    @Published var subathonExpiresAt: Date?

    // Session recap (aggregated from the live event stream)
    @Published var sessionStart: Date?
    @Published var peakViewers: Int = 0
    @Published var topTipper: Leader?
    @Published var topChatter: Leader?
    private var tipsByUser: [String: Int] = [:]
    private var chatsByUser: [String: Int] = [:]

    // Chatters + user cards
    @Published var chatters: [String] = []                 // currently present (UserPresence)
    private var messagesByUser: [String: [ActivityEvent]] = [:]
    func messages(for user: String) -> [ActivityEvent] { messagesByUser[user] ?? [] }

    // Celebration alerts + TTS
    @Published var currentAlert: AlertEvent?
    private let speech = SpeechService()
    private var alertTask: Task<Void, Never>?

    // OBS overlay server (point OBS at JoyBar once; toggle overlays here).
    let overlayServer = OverlayServer()
    static let overlayKeys = ["alerts", "goal", "subathon", "chat", "viewers", "image"]
    static let mediaKeys = ["tip", "follow", "sub", "image"]  // event alert media + persistent overlay
    @Published var overlays: [String: Bool] = AppModel.loadOverlays() {
        didSet { AppModel.saveOverlays(overlays); pushOverlayConfig() }
    }
    @Published var overlayPositions: [String: String] = AppModel.loadPositions() {
        didSet { AppModel.savePositions(overlayPositions); pushOverlayConfig() }
    }
    /// Local file paths for event alert media (tip/follow/sub) + the persistent image overlay.
    @Published var overlayMedia: [String: String] = AppModel.loadMedia() {
        didSet { AppModel.saveMedia(overlayMedia); mediaVersion += 1; pushOverlayConfig() }
    }
    private var mediaVersion = 0
    var overlayURL: String { "http://127.0.0.1:\(overlayServer.port)/" }
    private var cableHost: String { config.apiBaseURL.host ?? "" }

    static let defaultPositions = ["alerts": "top-center", "goal": "bottom-center", "subathon": "top-right",
                                   "chat": "bottom-left", "viewers": "top-left", "image": "top-right"]

    private static func loadOverlays() -> [String: Bool] {
        // Everything on by default except the image overlay (nothing to show until a file is picked).
        Dictionary(uniqueKeysWithValues: overlayKeys.map { ($0, Prefs.bool("overlay.\($0)", default: $0 != "image")) })
    }
    private static func loadMedia() -> [String: String] {
        Dictionary(uniqueKeysWithValues: mediaKeys.map { ($0, Prefs.string("overlaymedia.\($0)", default: "")) })
    }
    private static func saveMedia(_ m: [String: String]) {
        m.forEach { Prefs.setString("overlaymedia.\($0.key)", $0.value) }
    }
    private static func saveOverlays(_ o: [String: Bool]) {
        o.forEach { Prefs.set("overlay.\($0.key)", $0.value) }
    }
    private static func loadPositions() -> [String: String] {
        Dictionary(uniqueKeysWithValues: overlayKeys.map {
            ($0, Prefs.string("overlaypos.\($0)", default: defaultPositions[$0] ?? "top-center"))
        })
    }
    private static func savePositions(_ p: [String: String]) {
        p.forEach { Prefs.setString("overlaypos.\($0.key)", $0.value) }
    }
    private var overlayTest: OverlayServer.Test?
    private var testCounter = 0

    private func pushOverlayConfig() {
        overlayServer.update(.init(host: cableHost, token: tokens?.accessToken ?? "",
                                   overlays: overlays, positions: overlayPositions, test: overlayTest,
                                   media: overlayMedia, mediaVersion: mediaVersion))
    }

    func resetOverlayPositions() { overlayPositions = AppModel.defaultPositions }

    /// Pick an image/GIF file for an alert (tip/follow/sub) or the image overlay.
    func chooseMedia(for key: String) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .gif, .webP]
        panel.allowsMultipleSelection = false
        panel.prompt = "Use image"
        if panel.runModal() == .OK, let url = panel.url {
            overlayMedia[key] = url.path
            if key == "image" { overlays["image"] = true }   // turn the overlay on when set
        }
    }
    func clearMedia(for key: String) { overlayMedia[key] = "" }
    func mediaName(for key: String) -> String? {
        let path = overlayMedia[key] ?? ""
        return path.isEmpty ? nil : (path as NSString).lastPathComponent
    }

    /// Inject a sample event into the live overlay (and preview) so a streamer
    /// can confirm their setup without waiting for a real one.
    func fireTestOverlay(_ kind: String) {
        testCounter += 1
        let user = ["CamelCase", "nightowl", "auroraML", "bigtipper"].randomElement()!
        overlayTest = .init(id: testCounter, kind: kind, user: user,
                            amount: [50, 100, 250].randomElement()!, text: "test message ✨")
        pushOverlayConfig()
    }

    /// Command auto-responder rules — editable in the window, persisted to UserDefaults.
    @Published var commands: [ChatCommand] = ChatCommand.load() { didSet { ChatCommand.save(commands) } }

    private var totalsDay: Date?              // local day the counters represent
    private let notifications = NotificationManager()
    private var greeted: Set<String> = []     // welcomed viewers this session
    private var thanked: Set<String> = []     // whispered followers/subs this session

    /// Whether the notification / launch-at-login controls do anything (bundled .app only).
    var notificationsAvailable: Bool { NotificationManager.isAvailable }
    var launchAtLoginAvailable: Bool { LoginItem.isAvailable }

    /// Shown on the signed-out screen when the bot's client id isn't configured.
    var configHint: String? {
        config.clientID.isEmpty
            ? "Set JOYBAR_CLIENT_ID to your bot's OAuth client id, then relaunch."
            : nil
    }

    private let keychain = KeychainStore()
    private let config = OAuthConfig.fromEnvironment()
    private var tokens: Tokens?
    private var gateway: GatewayClient?
    private var refreshTask: Task<Void, Never>?

    // Identity from the token's JWT claims.
    private(set) var botID: String?
    private(set) var channelID: String?
    @Published private(set) var scopes: [String] = []

    // Capabilities the connected token actually granted — used to scope-gate the
    // UI so JoyBar only ever offers what the bot is allowed to do.
    var canSendMessage: Bool { scopes.contains("chat:write") }
    var canModerate: Bool { scopes.contains("chat:moderate") }
    var canWhisper: Bool { scopes.contains("chat:whisper:write") }
    var canManageWords: Bool { scopes.contains("chat:moderate") }
    var canManageStream: Bool { scopes.contains("stream:manage") }
    var canManageModerators: Bool { scopes.contains("moderators:manage") }
    var canReadSubscribers: Bool { scopes.contains("subscribers:read") }

    func start() {
        notifications.requestAuthorization()
        launchAtLogin = LoginItem.isEnabled
        loadStoredTokens()
        guard isAuthorized else { return }   // signed-out UI is a static onboarding screen
        applyClaims()
        clearLiveState()
        scheduleTokenRefresh()
        Task { await refreshAccount() }
        connectGateway()
        overlayServer.start()
        pushOverlayConfig()
    }

    // MARK: - Auth

    private func loadStoredTokens() {
        if let data = keychain.load(), let t = try? Tokens.decode(data) {
            tokens = t
            isAuthorized = true
        }
    }

    /// Run the native PKCE login and persist the result.
    func signIn() async {
        guard !isBusy else { return }
        isBusy = true
        statusMessage = "Opening browser to authorize…"
        defer { isBusy = false }
        do {
            let data = try await LoginService(config: config).run()
            let saved = keychain.save(data)
            tokens = try Tokens.decode(data)
            isAuthorized = true
            statusMessage = saved ? "Signed in" : "Signed in (⚠︎ token not saved to Keychain)"
            applyClaims()
            clearLiveState()
            scheduleTokenRefresh()
            await refreshAccount()
            connectGateway()
            overlayServer.start()
            pushOverlayConfig()
        } catch {
            statusMessage = error.localizedDescription
            isAuthorized = tokens != nil
        }
    }

    func signOut() {
        // Revoke the grant server-side (RFC 7009) before dropping the token.
        if let refreshToken = tokens?.refreshToken {
            let config = self.config
            Task { await LoginService(config: config).revoke(refreshToken: refreshToken) }
        }
        gateway?.disconnect()
        gateway = nil
        gatewayConnected = false
        overlayServer.stop()
        refreshTask?.cancel()
        refreshTask = nil
        keychain.delete()
        tokens = nil
        isAuthorized = false
        statusMessage = nil
        botName = nil
        moderators = []
        bannedWords = []
        account = .placeholder
        clearLiveState()
        recomputeSummary()
    }

    // MARK: - Token refresh

    /// Proactively refresh the access token shortly before it expires (public
    /// clients get a ~4h TTL), so an all-day menu-bar app never goes stale.
    private func scheduleTokenRefresh() {
        refreshTask?.cancel()
        guard let expiry = claims?.expiresAt else { return }
        let delay = max(30, expiry.timeIntervalSinceNow - 60)
        refreshTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await self?.refreshTokens()
        }
    }

    /// Exchange the (rotating) refresh token for a fresh pair and persist it.
    @discardableResult
    private func refreshTokens() async -> Bool {
        guard let refreshToken = tokens?.refreshToken else { return false }
        do {
            let data = try await LoginService(config: config).refresh(refreshToken: refreshToken)
            keychain.save(data)
            tokens = try Tokens.decode(data)
            applyClaims()
            scheduleTokenRefresh()   // chain the next refresh off the new expiry
            if let token = tokens?.accessToken {
                gateway?.updateToken(token)   // keep the socket on the fresh token
                gateway?.reconnect()
            }
            pushOverlayConfig()   // overlays reconnect with the rotated token
            return true
        } catch {
            statusMessage = "Token refresh failed: \(error.localizedDescription)"
            return false
        }
    }

    // MARK: - Gateway (realtime)

    /// Open the ActionCable gateway, authenticated with the bot's bearer JWT
    /// (no client secret — the cable accepts `aud:"application"` tokens).
    private func connectGateway() {
        gateway?.disconnect()
        guard let token = tokens?.accessToken else { return }
        let client = GatewayClient(config: .init(cableURL: config.cableURL, token: token,
                                                 eventVersion: config.eventV2 ? "v2" : nil))
        client.onStatus = { [weak self] status in
            Task { @MainActor in self?.statusMessage = status }
        }
        client.onMessages = { [weak self] messages in
            Task { @MainActor in messages.forEach { self?.apply($0) } }
        }
        client.onConnectionChange = { [weak self] connected in
            Task { @MainActor in self?.gatewayConnected = connected }
        }
        gateway = client
        client.connect()
    }

    /// Apply one decoded gateway update to state.
    private func apply(_ message: GatewayMessage) {
        switch message {
        case .activity(let event):
            ingest(event)
        case .viewerCount(let n):
            account.viewerCount = n
            peakViewers = max(peakViewers, n)
            recomputeSummary()
        case .followerCount(let n):
            account.followerCount = n
        case .subscriberCount(let n):
            subscriberCount = n
        case .live(let live):
            account.isLive = live
            account.liveSince = live ? (account.liveSince ?? Date()) : nil
            recomputeSummary()
        case .presence(let username, let entered):
            if entered {
                if !chatters.contains(username) { chatters.append(username) }
                greet(username)
            } else {
                chatters.removeAll { $0 == username }
            }
        case .tipGoal(let current, let target, let title, let met):
            var goal = tipGoal ?? TipGoal(current: current, target: target, title: title, met: met)
            goal.current = current
            if let target { goal.target = target }
            if let title { goal.title = title }
            goal.met = met
            tipGoal = goal
        case .subathon(let expiresAt):
            subathonExpiresAt = expiresAt
        case .celebration(let title, let detail, let symbol):
            showAlert(AlertEvent(title: title, detail: detail, symbol: symbol))
        }
    }

    /// Reset all per-session live state (fresh sign-in / new session).
    private func clearLiveState() {
        events = []
        totals = DailyTotals()
        subscriberCount = nil
        tipGoal = nil
        subathonExpiresAt = nil
        peakViewers = 0
        topTipper = nil
        topChatter = nil
        tipsByUser = [:]
        chatsByUser = [:]
        chatters = []
        messagesByUser = [:]
        greeted = []
        thanked = []
        currentAlert = nil
        sessionStart = Date()
    }

    /// The bot token is a self-describing JWT — decode its claims locally rather
    /// than calling the introspection endpoint (which requires client auth a
    /// public client can't provide, and returns `invalid_client`).
    private var claims: JWTClaims? {
        guard let token = tokens?.accessToken else { return nil }
        return JWTClaims(jwt: token)
    }

    /// Reflect the token's identity + granted scopes into state. The gateway
    /// connection (and any read calls) key off `channelId` / `botId` here.
    private func applyClaims() {
        guard let claims else { return }
        botID = claims.botID
        channelID = claims.channelID
        scopes = claims.scopes
        recomputeSummary()
    }

    /// Populate the header from the Bot API v1 read endpoints: identity + live
    /// stream state + follower count, fetched concurrently.
    func refreshAccount() async {
        guard tokens != nil else { return }
        do {
            try await fetchAccount()
        } catch BotAPIClient.APIError.http(let status, _) where status == 401 {
            // Access token likely expired — refresh once and retry.
            if await refreshTokens() {
                try? await fetchAccount()
            }
        } catch {
            statusMessage = "Couldn't load channel data: \(error.localizedDescription)"
        }
        await loadExtras()
    }

    /// Best-effort extras: bot name (GET /me) and the moderator list
    /// (GET /moderators). A failure here doesn't disturb the header.
    private func loadExtras() async {
        guard let token = tokens?.accessToken else { return }
        let client = BotAPIClient(baseURL: config.apiBaseURL, accessToken: token)
        if let installation = try? await client.installation() { botName = installation.bot }
        if let mods = try? await client.moderators() { moderators = mods }
        if canManageWords, let words = try? await botActions?.bannedWords() { bannedWords = words }
    }

    // MARK: - Banned words

    func addBannedWord(_ word: String) async {
        let word = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !word.isEmpty, let actions = botActions else { return }
        do { bannedWords = try await actions.addBannedWord(word) }
        catch { statusMessage = "Couldn't add word: \(error.localizedDescription)" }
    }

    func removeBannedWord(_ word: String) async {
        guard let actions = botActions else { return }
        do { bannedWords = try await actions.removeBannedWord(word) }
        catch { statusMessage = "Couldn't remove word: \(error.localizedDescription)" }
    }

    // MARK: - Community (followers / subscribers / moderators)

    /// Load the people lists for the Community pane, each gated on its scope.
    func loadCommunity() async {
        guard let token = tokens?.accessToken else { return }
        let client = BotAPIClient(baseURL: config.apiBaseURL, accessToken: token)
        if let mods = try? await client.moderators() { moderators = mods }
        if let f = try? await client.followers() { followers = f }
        if canReadSubscribers, let s = try? await client.subscribers() { subscribers = s }
    }

    func addModerator(_ username: String) async {
        let username = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !username.isEmpty, let actions = botActions else { return }
        do {
            try await actions.addModerator(username: username)
            if !moderators.contains(username) { moderators.append(username) }
            statusMessage = "Added @\(username) as moderator"
        } catch { statusMessage = "Add moderator failed: \(error.localizedDescription)" }
    }

    func removeModerator(_ username: String) async {
        guard let actions = botActions else { return }
        do {
            try await actions.removeModerator(username: username)
            moderators.removeAll { $0 == username }
            statusMessage = "Removed @\(username) as moderator"
        } catch { statusMessage = "Remove moderator failed: \(error.localizedDescription)" }
    }

    // MARK: - Whisper / unban (username-keyed)

    func whisper(to username: String, text: String) async {
        let username = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !username.isEmpty, !text.isEmpty, let actions = botActions else { return }
        do {
            try await actions.whisper(username: username, text: text)
            statusMessage = "Whispered @\(username)"
        } catch { statusMessage = "Whisper failed: \(error.localizedDescription)" }
    }

    func unban(_ username: String) async {
        let username = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !username.isEmpty, let actions = botActions else { return }
        do {
            try await actions.unban(username: username)
            statusMessage = "Unbanned @\(username)"
        } catch { statusMessage = "Unban failed: \(error.localizedDescription)" }
    }

    // MARK: - Stream settings (stream:manage)

    func updateStream(title: String?, welcome: String?, tags: [String]?) async {
        guard let actions = botActions else { return }
        do {
            try await actions.updateStream(title: title, welcome: welcome, tags: tags)
            statusMessage = "Stream updated"
            try? await fetchAccount()
        } catch { statusMessage = "Stream update failed: \(error.localizedDescription)" }
    }

    // MARK: - Introspection (RFC 7662)

    func verifyToken() async {
        guard let token = tokens?.accessToken else { return }
        do {
            let result = try await LoginService(config: config).introspect(accessToken: token)
            introspection = Self.formatIntrospection(result)
        } catch { introspection = "Introspection failed: \(error.localizedDescription)" }
    }

    private static func formatIntrospection(_ dict: [String: Any]) -> String {
        let active = (dict["active"] as? Bool) ?? false
        var lines = ["active: \(active)"]
        if let username = dict["username"] as? String { lines.append("username: \(username)") }
        if let scope = dict["scope"] as? String { lines.append("scope: \(scope)") }
        if let exp = dict["exp"] as? Double {
            lines.append("expires: \(Date(timeIntervalSince1970: exp).formatted())")
        }
        return lines.joined(separator: "\n")
    }

    private func fetchAccount() async throws {
        guard let token = tokens?.accessToken else { return }
        let client = BotAPIClient(baseURL: config.apiBaseURL, accessToken: token)
        async let identity = client.identity()
        async let stream = client.stream()
        async let followers = client.followerCount()
        let (id, st, count) = try await (identity, stream, followers)
        account = Account(
            username: id.username,
            displayName: id.nickname ?? id.username,
            followerCount: count,
            isLive: st.live,
            viewerCount: st.viewCount,
            liveSince: st.liveAt.flatMap(Self.parseRFC3339),
            photoURL: id.photoUrl.flatMap(URL.init(string:)),
            streamTitle: st.streamTitle
        )
        recomputeSummary()
        statusMessage = st.live ? "Live · \(st.viewCount) watching" : "Offline"
    }

    private static func parseRFC3339(_ string: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: string) ?? {
            formatter.formatOptions = [.withInternetDateTime]
            return formatter.date(from: string)
        }()
    }

    // MARK: - Feed

    /// Prepend a live event and keep the feed bounded.
    func ingest(_ event: ActivityEvent) {
        rolloverTotalsIfNewDay(event.timestamp)
        events.insert(event, at: 0)
        if events.count > 100 { events.removeLast(events.count - 100) }
        switch event.kind {
        case .chat(let text):
            totals.messages += 1
            trackChatter(event)
            respondToCommand(text)
        case .tip(let a, _):
            totals.tips += a
            trackTipper(event.username, a)
            celebrate(event, .tip, "💸 Tip")
        case .follow:
            totals.newFollowers += 1
            celebrate(event, .follow, "➕ New follower")
            thank(event.username, "following")
        case .subscribe:
            totals.newSubscribers += 1
            celebrate(event, .subscribe, "⭐️ New subscriber")
            thank(event.username, "subscribing")
        case .botAction:
            break   // JoyBar's own action — shown in the feed, no counter
        }
    }

    // MARK: - Session recap tracking

    private func trackChatter(_ event: ActivityEvent) {
        chatsByUser[event.username, default: 0] += 1
        messagesByUser[event.username, default: []].append(event)
        if let top = chatsByUser.max(by: { $0.value < $1.value }) {
            topChatter = Leader(name: top.key, value: top.value)
        }
    }

    private func trackTipper(_ user: String, _ amount: Int) {
        tipsByUser[user, default: 0] += amount
        if let top = tipsByUser.max(by: { $0.value < $1.value }) {
            topTipper = Leader(name: top.key, value: top.value)
        }
    }

    /// Record something JoyBar's bot just did, so automations are visible in-app
    /// (the bot's own messages don't echo back over the gateway).
    private func logBotAction(_ text: String) {
        ingest(ActivityEvent(kind: .botAction(text), username: "JoyBar", timestamp: Date()))
    }

    // MARK: - Automations

    /// Command auto-responder: reply to a recognized `!command` (ReadMessages + SendMessage).
    private func respondToCommand(_ text: String) {
        guard commandsEnabled, canSendMessage else { return }
        let first = text.trimmingCharacters(in: .whitespaces).split(separator: " ").first.map(String.init)?.lowercased()
        guard let trigger = first,
              let command = commands.first(where: { $0.trigger.lowercased() == trigger }) else { return }
        logBotAction("replied to \(command.trigger)")
        Task { await sendChat(command.reply) }
    }

    /// Auto-greeter: welcome each viewer once per session on join (ViewUserPresence + SendMessage).
    private func greet(_ username: String) {
        guard greeterEnabled, canSendMessage, !greeted.contains(username) else { return }
        greeted.insert(username)
        logBotAction("greeted @\(username)")
        Task { await sendChat("Welcome, @\(username)! 👋") }
    }

    /// Thank-you whisper on a new follow/sub, once per user per session (SendWhisper).
    private func thank(_ username: String, _ reason: String) {
        guard whisperThanksEnabled, canWhisper, let channelID, !thanked.contains(username) else { return }
        thanked.insert(username)
        logBotAction("whispered @\(username)")
        gateway?.perform(action: "send_whisper",
                         data: ["channelId": channelID, "username": username,
                                "text": "Thanks for \(reason)! 💜"])
    }

    /// Sound + notification + in-app banner + optional TTS for a celebratory event.
    private func celebrate(_ event: ActivityEvent, _ sound: EventSound, _ title: String) {
        let detail = "\(event.username) \(event.summary)"
        play(sound)
        if notificationsEnabled { notifications.notify(title: title, body: detail) }
        showAlert(AlertEvent(title: title, detail: detail, symbol: event.symbolName))
        if ttsEnabled { speech.speak(spokenText(for: event)) }
    }

    /// Show a transient celebration banner; auto-dismiss after a few seconds.
    private func showAlert(_ alert: AlertEvent) {
        currentAlert = alert
        alertTask?.cancel()
        alertTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run { self?.currentAlert = nil }
        }
    }

    private func spokenText(for event: ActivityEvent) -> String {
        switch event.kind {
        case .tip(let amount, _): return "\(event.username) tipped \(amount)"
        case .follow:             return "\(event.username) followed"
        case .subscribe:          return "\(event.username) subscribed"
        default:                  return "\(event.username) \(event.summary)"
        }
    }

    // MARK: - Bot actions (write side)

    private var botActions: BotActions? {
        guard let token = tokens?.accessToken else { return nil }
        return BotActions(baseURL: config.apiBaseURL, accessToken: token)
    }

    /// How a chat message goes out. Both run the same server-side pipeline
    /// (chat rules, rate limit, send mode), so the message looks the same in chat.
    enum ChatTransport: String, CaseIterable, Identifiable {
        case rest = "REST"
        case gateway = "Gateway"
        var id: String { rawValue }
    }

    /// Post a message to chat (SendMessage). It appears from the bot or from
    /// the streamer depending on the bot's "Messages appear from" setting and
    /// whether the streamer approved posting as them; JoyBar can't pick per message.
    func sendChat(_ text: String, via transport: ChatTransport = .rest) async {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        switch transport {
        case .rest:
            guard let actions = botActions else { return }
            do {
                let result = try await actions.sendMessage(text)
                let who = result.postedAsStreamer ? "the streamer" : "the bot"
                lastSendResult = "Last send: REST, as \(who) (\(result.sendMode))"
                statusMessage = "Sent over REST as \(who) (send_mode: \(result.sendMode))"
            } catch {
                lastSendResult = "Last send: REST, failed: \(error.localizedDescription)"
                statusMessage = "Send failed: \(error.localizedDescription)"
            }
        case .gateway:
            // `GatewayChannel#perform("send_message")` with the channel and text.
            // The socket sends no acknowledgement. A message posted as the
            // streamer comes back on the feed as a normal chat message from them.
            guard gatewayConnected, let channelID, let gateway else {
                lastSendResult = "Last send: Gateway, not connected"
                statusMessage = "Gateway not connected"
                return
            }
            gateway.perform(action: "send_message", data: ["channelId": channelID, "text": text])
            lastSendResult = "Last send: Gateway (the socket doesn't say who it posted as; check chat)"
            statusMessage = "Sent over the gateway (no reply on the socket; check chat for who it's from)"
        }
    }

    /// Delete a chat message (DeleteMessage). Optimistically drops it from the feed.
    func deleteMessage(_ event: ActivityEvent) async {
        guard let id = event.messageId, let actions = botActions else { return }
        do {
            try await actions.deleteMessage(id: id)
            events.removeAll { $0.id == event.id }
            statusMessage = "Message deleted"
        } catch {
            statusMessage = "Delete failed: \(error.localizedDescription)"
        }
    }

    /// Time out a message's author (MuteUser).
    func muteAuthor(_ event: ActivityEvent) async {
        guard let id = event.messageId, let actions = botActions else { return }
        do {
            try await actions.muteAuthor(ofMessage: id)
            statusMessage = "Muted @\(event.username)"
        } catch {
            statusMessage = "Mute failed: \(error.localizedDescription)"
        }
    }

    /// Un-timeout a user (MuteUser permission). Gateway-only — no REST endpoint,
    /// and keyed by username rather than a message id.
    func unmuteAuthor(_ event: ActivityEvent) {
        guard canModerate, let channelID else { return }
        gateway?.perform(action: "unmute_user",
                         data: ["channelId": channelID, "username": event.username])
        statusMessage = "Unmuted @\(event.username)"
    }

    /// Ban a message's author (BlockUser).
    func banAuthor(_ event: ActivityEvent) async {
        guard let id = event.messageId, let actions = botActions else { return }
        do {
            try await actions.banAuthor(ofMessage: id)
            statusMessage = "Banned @\(event.username)"
        } catch {
            statusMessage = "Ban failed: \(error.localizedDescription)"
        }
    }

    func addCommand() { commands.append(ChatCommand(trigger: "!command", reply: "response")) }
    func deleteCommand(id: UUID) { commands.removeAll { $0.id == id } }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LoginItem.setEnabled(enabled)
            launchAtLogin = enabled
        } catch {
            launchAtLogin = LoginItem.isEnabled
            statusMessage = "Launch at login failed: \(error.localizedDescription)"
        }
    }

    /// "Today" counters reset at local midnight — zero them the first time an
    /// event lands on a new calendar day.
    private func rolloverTotalsIfNewDay(_ when: Date) {
        let day = Calendar.current.startOfDay(for: when)
        if totalsDay != day {
            totalsDay = day
            totals = DailyTotals()
        }
    }

    private enum EventSound { case tip, follow, subscribe }

    /// A soft chime on the celebratory events (not chat — too frequent).
    private func play(_ sound: EventSound) {
        guard soundEnabled else { return }
        let name: String
        switch sound {
        case .tip:       name = "Glass"
        case .subscribe: name = "Hero"
        case .follow:    name = "Pop"
        }
        NSSound(named: name)?.play()
    }

    private func recomputeSummary() {
        menuBarSummary = MenuBarSummary(
            isLive: account.isLive,
            title: account.isLive ? "\(account.viewerCount)" : ""
        )
    }
}

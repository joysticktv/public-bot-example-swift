import SwiftUI
import AppKit
import WebKit

/// A live preview of the overlay page (in `?preview=1` demo mode, so it doesn't
/// open a second gateway socket). Transparent background over a dark stage.
struct OverlayPreview: NSViewRepresentable {
    let url: String
    func makeNSView(context: Context) -> WKWebView {
        let web = WKWebView()
        web.setValue(false, forKey: "drawsBackground")   // transparent, show the stage behind
        web.load(request())
        return web
    }
    func updateNSView(_ web: WKWebView, context: Context) {
        if web.url?.absoluteString != previewURL { web.load(request()) }
    }
    private var previewURL: String { url + "?preview=1" }
    private func request() -> URLRequest { URLRequest(url: URL(string: previewURL)!) }
}

/// A compact 3×3 anchor picker — tap a cell to place an overlay.
struct PositionPicker: View {
    @Binding var value: String
    private let grid = [["top-left", "top-center", "top-right"],
                        ["mid-left", "mid-center", "mid-right"],
                        ["bottom-left", "bottom-center", "bottom-right"]]
    var body: some View {
        VStack(spacing: 3) {
            ForEach(grid, id: \.self) { row in
                HStack(spacing: 3) {
                    ForEach(row, id: \.self) { pos in
                        Button { value = pos } label: {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(value == pos ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary.opacity(0.22)))
                                .frame(width: 15, height: 11)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .fixedSize()
    }
}

/// A native vibrancy backing (Finder-style translucent sidebar / window).
struct VisualEffectView: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    var blending: NSVisualEffectView.BlendingMode = .behindWindow
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blending
        view.state = .active
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
        view.blendingMode = blending
    }
}

/// The full JoyBar window: a sidebar of sections, each a detail pane. This is
/// where the activity feed, moderation, automations, and settings live — the
/// popover stays a glance.
struct MainWindowView: View {
    @ObservedObject var model: AppModel
    @State private var section: Pane = .activity

    enum Pane: String, CaseIterable, Identifiable {
        case activity = "Activity"
        case chatters = "Chatters"
        case community = "Community"
        case session = "Session"
        case overlays = "Overlays"
        case automations = "Automations"
        case moderation = "Moderation"
        case settings = "Settings"
        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .activity: return "bolt.horizontal.circle.fill"
            case .chatters: return "person.2.fill"
            case .community: return "person.3.fill"
            case .session: return "chart.bar.fill"
            case .overlays: return "square.stack.3d.up.fill"
            case .automations: return "wand.and.stars"
            case .moderation: return "hand.raised.fill"
            case .settings: return "gearshape.fill"
            }
        }
        var tint: Color {
            switch self {
            case .activity: return .blue
            case .chatters: return .teal
            case .community: return .pink
            case .session: return .green
            case .overlays: return .indigo
            case .automations: return .purple
            case .moderation: return .orange
            case .settings: return .gray
            }
        }
    }

    /// Panes shown depend on the token's grants (Moderation needs `chat:moderate`).
    private var panes: [Pane] {
        Pane.allCases.filter { $0 != .moderation || model.canManageWords }
    }

    var body: some View {
        if model.isAuthorized {
            NavigationSplitView {
                sidebar
                    .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
                    .toolbar(removing: .sidebarToggle)
            } detail: {
                Group {
                    switch section {
                    case .activity: ActivityPane(model: model)
                    case .chatters: ChattersPane(model: model)
                    case .community: CommunityPane(model: model)
                    case .session: SessionPane(model: model)
                    case .overlays: OverlaysPane(model: model)
                    case .automations: AutomationsPane(model: model)
                    case .moderation: ModerationPane(model: model)
                    case .settings: SettingsPane(model: model)
                    }
                }
                .frame(minWidth: 460, minHeight: 460)
                .background(VisualEffectView(material: .windowBackground).ignoresSafeArea())
                .overlay(alignment: .top) {
                    if let alert = model.currentAlert { AlertBanner(alert: alert) }
                }
                .animation(.spring(duration: 0.35), value: model.currentAlert)
            }
            .navigationSplitViewStyle(.balanced)
        } else {
            SignedOutView(model: model).frame(width: 340)
        }
    }

    private var sidebar: some View {
        List(selection: $section) {
            ForEach(panes) { s in
                Label {
                    Text(s.rawValue)
                } icon: {
                    Image(systemName: s.symbol).foregroundStyle(s.tint)
                }
                .tag(s)
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .background(VisualEffectView(material: .sidebar).ignoresSafeArea())
        // Small clearance for the floating traffic lights; keep it tight so the
        // first item sits just under them (Finder-style), aligned with the header.
        .safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: 6) }
    }
}

/// Activity: header + full feed (with moderation) + compose.
struct ActivityPane: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            HeaderView(account: model.account, subscriberCount: model.subscriberCount)
            Divider()
            TotalsView(totals: model.totals)
            if model.tipGoal != nil || model.subathonExpiresAt != nil {
                Divider()
                GoalsBar(model: model)
            }
            Divider()
            ActivityFeedView(model: model)
            if model.canSendMessage {
                Divider()
                ComposeView(model: model)
            }
        }
    }
}

/// Live tip-goal progress + subathon countdown, shown when either is active.
struct GoalsBar: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 6) {
            if let goal = model.tipGoal {
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(goal.title ?? "Tip goal").font(.caption).bold()
                        Spacer()
                        Text(goal.target.map { "\(goal.current) / \($0)" } ?? "\(goal.current) raised")
                            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    }
                    if let target = goal.target, target > 0 {
                        ProgressView(value: min(1, Double(goal.current) / Double(target)))
                            .tint(goal.met ? .green : .accentColor)
                    }
                }
            }
            if let expires = model.subathonExpiresAt {
                TimelineView(.periodic(from: Date(), by: 1)) { context in
                    let remaining = max(0, Int(expires.timeIntervalSince(context.date)))
                    HStack {
                        Image(systemName: "timer").foregroundStyle(.pink)
                        Text("Subathon").font(.caption).bold()
                        Spacer()
                        Text(Self.clock(remaining)).font(.caption).monospacedDigit()
                            .foregroundStyle(remaining == 0 ? Color.secondary : Color.pink)
                    }
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
    }

    static func clock(_ seconds: Int) -> String {
        let h = seconds / 3600, m = (seconds % 3600) / 60, s = seconds % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

/// A transient celebration banner over the top of the window.
struct AlertBanner: View {
    let alert: AlertEvent

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: alert.symbol).font(.title3).foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 1) {
                Text(alert.title).font(.callout).bold()
                Text(alert.detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.tint.opacity(0.4)))
        .shadow(radius: 8, y: 2)
        .padding(12)
        .transition(.move(edge: .top).combined(with: .opacity))
        .id(alert.id)
    }
}

/// Automations: opt-in toggles + the editable command-rules table.
struct AutomationsPane: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Form {
            Section {
                Text("Automations post to your chat, so they're off by default and only appear for permissions your bot was granted.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if model.canSendMessage {
                Section("Chat") {
                    Toggle("Auto-respond to commands", isOn: $model.commandsEnabled)
                    Toggle("Greet viewers on join", isOn: $model.greeterEnabled)
                }
            }
            if model.canWhisper {
                Section("Whispers") {
                    Toggle("Whisper thanks to new followers & subs", isOn: $model.whisperThanksEnabled)
                }
            }
            if model.canSendMessage {
                Section("Command rules") {
                    ForEach($model.commands) { $command in
                        HStack(spacing: 8) {
                            TextField("!trigger", text: $command.trigger).frame(width: 120)
                            Image(systemName: "arrow.right").foregroundStyle(.tertiary)
                            TextField("reply", text: $command.reply)
                            Button(role: .destructive) {
                                model.deleteCommand(id: command.id)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .foregroundStyle(.red)
                            .help("Delete this command")
                        }
                    }
                    Button {
                        model.addCommand()
                    } label: {
                        Label("Add command", systemImage: "plus")
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }
}

/// Moderation: the channel's banned chat words (list / add / remove).
/// Gated by `stream:manage`.
struct ModerationPane: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Form {
            Section {
                Text("Words that are automatically blocked from chat on your channel.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Add a word") {
                // Isolated leaf view: it does NOT observe the model, so the live
                // event stream can't re-render (and un-focus) the text field.
                AddWordField { word in
                    Task { await model.addBannedWord(word) }
                }
            }
            Section("Banned words (\(model.bannedWords.count))") {
                if model.bannedWords.isEmpty {
                    Text("None").foregroundStyle(.secondary)
                } else {
                    ForEach(model.bannedWords, id: \.self) { word in
                        HStack {
                            Text(word)
                            Spacer()
                            Button(role: .destructive) {
                                Task { await model.removeBannedWord(word) }
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless).foregroundStyle(.red)
                        }
                    }
                }
            }

            if model.canModerate {
                Section("Unban a user") {
                    AddWordField(placeholder: "username", buttonTitle: "Unban") { name in
                        Task { await model.unban(name) }
                    }
                }
            }

            if model.canWhisper {
                Section("Send a whisper") {
                    WhisperField { username, text in
                        Task { await model.whisper(to: username, text: text) }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }
}

/// A self-contained "type a word + Add" input. Owns its text so nothing outside
/// re-renders it mid-typing; refocuses after adding for rapid entry.
struct AddWordField: View {
    var placeholder = "word or phrase"
    var buttonTitle = "Add"
    let onAdd: (String) -> Void
    @State private var word = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            TextField(placeholder, text: $word)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit(submit)
            Button(buttonTitle, action: submit)
                .buttonStyle(.borderedProminent)
                .disabled(word.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private func submit() {
        let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        word = ""
        focused = true
        onAdd(trimmed)
    }
}

/// Community: the people around the channel — moderators (with add/remove),
/// subscribers, and followers. Each section is gated on the token's scope.
struct CommunityPane: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Form {
            Section("Moderators (\(model.moderators.count))") {
                if model.canManageModerators {
                    // Isolated leaf so the live event stream can't un-focus the field.
                    AddWordField(placeholder: "username to add", buttonTitle: "Add") { name in
                        Task { await model.addModerator(name) }
                    }
                }
                if model.moderators.isEmpty {
                    Text("None").foregroundStyle(.secondary)
                } else {
                    ForEach(model.moderators, id: \.self) { name in
                        HStack {
                            Label("@\(name)", systemImage: "shield.lefthalf.filled")
                            Spacer()
                            if model.canManageModerators {
                                Button(role: .destructive) {
                                    Task { await model.removeModerator(name) }
                                } label: { Image(systemName: "trash") }
                                    .buttonStyle(.borderless).foregroundStyle(.red)
                            }
                        }
                    }
                }
            }

            Section("Subscribers (\(model.subscribers.count))") {
                if !model.canReadSubscribers {
                    Text("Requires the subscribers:read scope.")
                        .font(.caption).foregroundStyle(.secondary)
                } else if model.subscribers.isEmpty {
                    Text("None").foregroundStyle(.secondary)
                } else {
                    ForEach(model.subscribers, id: \.self) { name in
                        Label("@\(name)", systemImage: "star.fill").font(.callout)
                    }
                }
            }

            Section("Followers (\(model.followers.count))") {
                if model.followers.isEmpty {
                    Text("None").foregroundStyle(.secondary)
                } else {
                    ForEach(model.followers, id: \.self) { name in
                        Label("@\(name)", systemImage: "person.fill").font(.callout)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .task { await model.loadCommunity() }
    }
}

/// A self-contained "whisper a user" composer (username + message). Owns its
/// state so nothing outside re-renders it mid-typing.
struct WhisperField: View {
    let onSend: (String, String) -> Void
    @State private var username = ""
    @State private var text = ""

    var body: some View {
        VStack(spacing: 8) {
            TextField("username", text: $username).textFieldStyle(.roundedBorder)
            HStack(spacing: 8) {
                TextField("message", text: $text).textFieldStyle(.roundedBorder).onSubmit(send)
                Button("Whisper", action: send)
                    .buttonStyle(.borderedProminent)
                    .disabled(username.trimmingCharacters(in: .whitespaces).isEmpty
                        || text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private func send() {
        let u = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !u.isEmpty, !t.isEmpty else { return }
        text = ""
        onSend(u, t)
    }
}

/// A self-contained stream-settings editor (title / welcome / tags). Owns its
/// drafts so the live event stream can't re-render it mid-typing.
struct StreamSettingsEditor: View {
    let onSave: (String?, String?, [String]?) -> Void
    @State private var title = ""
    @State private var welcome = ""
    @State private var tags = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Stream title", text: $title).textFieldStyle(.roundedBorder)
            TextField("Chat welcome message", text: $welcome).textFieldStyle(.roundedBorder)
            TextField("Tags (comma-separated)", text: $tags).textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button("Save", action: save).buttonStyle(.borderedProminent).disabled(isEmpty)
            }
            Text("Only filled fields are sent. Tags land as “Needs Review” until approved.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var isEmpty: Bool {
        title.trimmingCharacters(in: .whitespaces).isEmpty
            && welcome.trimmingCharacters(in: .whitespaces).isEmpty
            && tags.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private func save() {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let w = welcome.trimmingCharacters(in: .whitespacesAndNewlines)
        let tagList = tags.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        onSave(t.isEmpty ? nil : t, w.isEmpty ? nil : w, tagList.isEmpty ? nil : tagList)
    }
}

/// Chatters: who's currently present, with click-through user cards.
struct ChattersPane: View {
    @ObservedObject var model: AppModel
    @State private var card: CardUser?

    var body: some View {
        Form {
            Section {
                Text("Viewers currently in your stream (from presence events).")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Present (\(model.chatters.count))") {
                if model.chatters.isEmpty {
                    Text("No one here yet").foregroundStyle(.secondary)
                } else {
                    ForEach(model.chatters.sorted(), id: \.self) { name in
                        Button { card = CardUser(name: name) } label: {
                            HStack {
                                Image(systemName: "person.circle").foregroundStyle(.teal)
                                Text("@\(name)")
                                Spacer()
                                Text("\(model.messages(for: name).count) msgs")
                                    .font(.caption).foregroundStyle(.secondary)
                                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .formStyle(.grouped).scrollContentBackground(.hidden)
        .sheet(item: $card) { UserCard(model: model, user: $0.name) }
    }
}

struct CardUser: Identifiable { let id = UUID(); let name: String }

/// A user card: this viewer's session messages + quick moderation.
struct UserCard: View {
    @ObservedObject var model: AppModel
    let user: String
    @Environment(\.dismiss) private var dismiss

    private var latestModeratable: ActivityEvent? {
        model.messages(for: user).last { $0.messageId != nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "person.circle.fill").font(.largeTitle).foregroundStyle(.teal)
                VStack(alignment: .leading, spacing: 2) {
                    Text("@\(user)").font(.title3).bold()
                    Text("\(model.messages(for: user).count) messages this session")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }
            }
            if model.canModerate, let target = latestModeratable {
                HStack {
                    Button("Mute") { Task { await model.muteAuthor(target) } }
                    Button("Unmute") { model.unmuteAuthor(target) }
                    Button("Ban", role: .destructive) { Task { await model.banAuthor(target); dismiss() } }
                }
                .controlSize(.small)
            }
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(model.messages(for: user).reversed()) { event in
                        Text(event.summary).font(.callout)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 380, height: 440)
    }
}

/// Session: a live recap aggregated from the event stream.
struct SessionPane: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Form {
            Section {
                Text("A live recap of this session, aggregated from events.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Session") {
                if let start = model.sessionStart {
                    TimelineView(.periodic(from: Date(), by: 1)) { context in
                        LabeledContent("Duration",
                                       value: GoalsBar.clock(max(0, Int(context.date.timeIntervalSince(start)))))
                    }
                }
                LabeledContent("Peak viewers", value: "\(model.peakViewers)")
            }
            Section("Totals") {
                LabeledContent("Tips", value: "\(model.totals.tips)")
                LabeledContent("New followers", value: "\(model.totals.newFollowers)")
                LabeledContent("New subscribers", value: "\(model.totals.newSubscribers)")
                LabeledContent("Chat messages", value: "\(model.totals.messages)")
            }
            Section("Top of the session") {
                LabeledContent("Top tipper", value: model.topTipper.map { "@\($0.name) · \($0.value)" } ?? "—")
                LabeledContent("Top chatter", value: model.topChatter.map { "@\($0.name) · \($0.value)" } ?? "—")
            }
        }
        .formStyle(.grouped).scrollContentBackground(.hidden)
    }
}

/// Overlays: point OBS at JoyBar once, toggle overlays here.
struct OverlaysPane: View {
    @ObservedObject var model: AppModel
    @State private var copied = false

    private let rows: [(key: String, title: String, subtitle: String, symbol: String)] = [
        ("alerts", "Alerts", "Pop-ups for tips, follows and subs", "bell.badge.fill"),
        ("goal", "Tip goal", "Progress bar that fills as tips land", "target"),
        ("subathon", "Subathon timer", "Live countdown while a subathon runs", "timer"),
        ("chat", "Chat", "On-screen chat messages", "bubble.left.and.bubble.right.fill"),
        ("viewers", "Live + viewers", "LIVE badge and viewer count", "dot.radiowaves.left.and.right"),
        ("image", "Image overlay", "A logo, frame or image you pick", "photo.fill"),
    ]

    @ViewBuilder private func mediaRow(_ key: String, _ title: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            if let name = model.mediaName(for: key) {
                Text(name).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                Button { model.clearMedia(for: key) } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.borderless).foregroundStyle(.secondary)
            } else {
                Text("None").font(.caption).foregroundStyle(.tertiary)
            }
            Button("Choose…") { model.chooseMedia(for: key) }
        }
    }

    var body: some View {
        Form {
            Section("Preview") {
                ZStack {
                    LinearGradient(colors: [Color(red: 0.09, green: 0.07, blue: 0.16), Color(red: 0.04, green: 0.04, blue: 0.08)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    OverlayPreview(url: model.overlayURL)
                }
                .frame(height: 340)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .listRowInsets(EdgeInsets())
                Text("Demo events on a dark canvas — a preview of what OBS renders. Position and toggle overlays below.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Send a test") {
                HStack {
                    Button("💸 Tip") { model.fireTestOverlay("tip") }
                    Button("➕ Follow") { model.fireTestOverlay("follow") }
                    Button("⭐️ Sub") { model.fireTestOverlay("sub") }
                    Button("💬 Chat") { model.fireTestOverlay("chat") }
                }
                Text("Fires a sample event into the preview and OBS — no real tip needed.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Text("Add one **Browser Source** in OBS pointed at the URL below. Everything you switch on here appears in it live — you only point OBS once.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("OBS browser source URL") {
                HStack(spacing: 8) {
                    Text(model.overlayURL)
                        .font(.system(.body, design: .monospaced))
                        .textSelection(.enabled)
                        .lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button(copied ? "Copied" : "Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(model.overlayURL, forType: .string)
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                    }
                }
                LabeledContent("Server") {
                    HStack(spacing: 5) {
                        Circle().fill(model.overlayServer.isRunning ? Color.green : Color.gray).frame(width: 7, height: 7)
                        Text(model.overlayServer.isRunning ? "Running on port \(model.overlayServer.port)" : "Stopped")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Section("Overlays") {
                ForEach(rows, id: \.key) { row in
                    HStack(spacing: 12) {
                        Toggle(isOn: Binding(
                            get: { model.overlays[row.key] ?? false },
                            set: { model.overlays[row.key] = $0 }
                        )) {
                            Label {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(row.title)
                                    Text(row.subtitle).font(.caption).foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: row.symbol).foregroundStyle(.indigo)
                            }
                        }
                        PositionPicker(value: Binding(
                            get: { model.overlayPositions[row.key] ?? "top-center" },
                            set: { model.overlayPositions[row.key] = $0 }
                        ))
                        .opacity(model.overlays[row.key] == true ? 1 : 0.35)
                    }
                }
                Button("Reset positions") { model.resetOverlayPositions() }
                    .foregroundStyle(.secondary)
            }
            Section("Alert media (image / GIF)") {
                mediaRow("tip", "💸 Tip")
                mediaRow("follow", "➕ Follow")
                mediaRow("sub", "⭐️ Sub")
                Text("Shown with the alert when the event fires — GIFs animate. Leave empty for the default look.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Image overlay") {
                mediaRow("image", "Logo / image")
                Text("A persistent image on your stream (position it with the grid above).")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped).scrollContentBackground(.hidden)
    }
}

/// Settings: preferences, account, connection, and the granted-scope list.
struct SettingsPane: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Form {
            Section("Alerts") {
                Toggle("Play sounds on tips / follows / subs", isOn: $model.soundEnabled)
                Toggle("Speak alerts aloud (TTS)", isOn: $model.ttsEnabled)
                if model.notificationsAvailable {
                    Toggle("Show notifications", isOn: $model.notificationsEnabled)
                }
                if model.launchAtLoginAvailable {
                    Toggle("Launch at login", isOn: Binding(
                        get: { model.launchAtLogin },
                        set: { model.setLaunchAtLogin($0) }
                    ))
                }
            }

            Section("Connection") {
                LabeledContent("Gateway") {
                    ConnectionBadge(connected: model.gatewayConnected)
                }
                if let status = model.statusMessage {
                    LabeledContent("Status", value: status)
                }
                Button("Refresh") { Task { await model.refreshAccount() } }
            }

            Section("Granted permissions") {
                if model.scopes.isEmpty {
                    Text("—").foregroundStyle(.secondary)
                } else {
                    ForEach(model.scopes, id: \.self) { scope in
                        Label(scope, systemImage: "checkmark.seal").font(.callout)
                    }
                }
            }

            if model.canManageStream {
                Section("Stream settings") {
                    StreamSettingsEditor { title, welcome, tags in
                        Task { await model.updateStream(title: title, welcome: welcome, tags: tags) }
                    }
                }
            }

            Section("Token") {
                Button("Verify token (introspect)") { Task { await model.verifyToken() } }
                if let info = model.introspection {
                    Text(info).font(.callout.monospaced()).textSelection(.enabled)
                }
            }

            Section("Account") {
                LabeledContent("Signed in as", value: "@\(model.account.username)")
                if let bot = model.botName {
                    LabeledContent("Bot", value: bot)
                }
                Button("Sign Out", role: .destructive) { model.signOut() }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }
}

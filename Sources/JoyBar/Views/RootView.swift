import SwiftUI

// Shared building blocks used by both the menu-bar popover (MenuBarPopoverView)
// and the full window (MainWindowView).

/// First-run / signed-out state: what JoyBar is and a single clear action.
struct SignedOutView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "gamecontroller.fill")
                .font(.system(size: 38))
                .foregroundStyle(.tint)
                .padding(.top, 4)
            Text("JoyBar").font(.title2).bold()
            Text("Your JoystickTV stream and chat, at a glance in the menu bar.")
                .font(.callout).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 7) {
                feature("dot.radiowaves.left.and.right", "Live status, viewers & follower count")
                feature("bubble.left.and.bubble.right", "Chat, tips, follows & subs in real time")
                feature("bolt.horizontal", "Stays signed in and refreshes itself")
            }
            .padding(.vertical, 2)

            if model.isBusy {
                ProgressView().controlSize(.small).padding(.vertical, 4)
            } else {
                Button { Task { await model.signIn() } } label: {
                    Text("Sign in with JoystickTV").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(model.configHint != nil)
            }

            if let hint = model.configHint {
                Text(hint)
                    .font(.caption2).foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
            } else if let status = model.statusMessage {
                Text(status)
                    .font(.caption2).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
            }

            Button("Quit JoyBar") { NSApplication.shared.terminate(nil) }
                .buttonStyle(.link).font(.caption2)
                .padding(.top, 2)
        }
        .padding(20)
    }

    private func feature(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.caption).foregroundStyle(.tint).frame(width: 18)
            Text(text).font(.caption).foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
    }
}

/// Account + live status. The green/gray dot, viewer count, and a live-ticking
/// uptime are the glance.
struct HeaderView: View {
    let account: Account
    let subscriberCount: Int?

    var body: some View {
        HStack(spacing: 10) {
            avatar
            VStack(alignment: .leading, spacing: 2) {
                Text(account.displayName).font(.headline)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
                if account.isLive, let title = account.streamTitle, !title.isEmpty {
                    Text(title).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                HStack(spacing: 4) {
                    Circle()
                        .fill(account.isLive ? Color.green : Color.gray)
                        .frame(width: 8, height: 8)
                    Text(account.isLive ? "LIVE" : "Offline")
                        .font(.caption).bold()
                        .foregroundStyle(account.isLive ? .green : .secondary)
                }
                if account.isLive {
                    // Re-render each minute so the uptime label stays current.
                    TimelineView(.periodic(from: Date(), by: 60)) { context in
                        Text("\(account.viewerCount) watching · \(uptime(asOf: context.date))")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(12)
    }

    @ViewBuilder private var avatar: some View {
        let placeholder = Image(systemName: "person.crop.circle.fill")
            .font(.system(size: 34)).foregroundStyle(.secondary)
        Group {
            if let url = account.photoURL {
                AsyncImage(url: url) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() }
                    else { placeholder }
                }
            } else {
                placeholder
            }
        }
        .frame(width: 40, height: 40)
        .clipShape(Circle())
    }

    private var subtitle: String {
        var parts = ["@\(account.username)", "\(account.followerCount) followers"]
        if let subs = subscriberCount { parts.append("\(subs) subscribers") }
        return parts.joined(separator: " · ")
    }

    private func uptime(asOf now: Date) -> String {
        guard let since = account.liveSince else { return "" }
        let mins = max(0, Int(now.timeIntervalSince(since) / 60))
        return "\(mins / 60)h \(mins % 60)m"
    }
}

/// "Today" counters — the glanceable numbers.
struct TotalsView: View {
    let totals: DailyTotals

    var body: some View {
        HStack {
            stat("\(totals.tips)", "tips")
            stat("\(totals.newFollowers)", "followers")
            stat("\(totals.newSubscribers)", "subs")
            stat("\(totals.messages)", "chats")
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 1) {
            Text(value).font(.system(.body, design: .rounded)).bold()
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

struct ActivityFeedView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Activity")
                .font(.caption).bold().foregroundStyle(.secondary)
                .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 4)
            if model.events.isEmpty {
                Spacer(minLength: 0)
                VStack(spacing: 4) {
                    Text("Waiting for events…").font(.callout).foregroundStyle(.secondary)
                    Text("Chat, tips, follows and subs will appear here live.")
                        .font(.caption).foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                Spacer(minLength: 0)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(model.events) { EventRow(event: $0, model: model) }
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

struct EventRow: View {
    let event: ActivityEvent
    @ObservedObject var model: AppModel
    @State private var hovering = false

    /// Moderation is offered only for chat messages, and only when the token
    /// granted `chat:moderate` — the UI mirrors the bot's actual permissions.
    private var canModerate: Bool { event.messageId != nil && model.canModerate }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: event.symbolName)
                .font(.body)
                .foregroundStyle(event.isBotAction ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.username).font(.callout).bold()
                    .foregroundStyle(event.isBotAction ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                Text(event.summary).font(.callout).foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            if canModerate && hovering {
                moderationMenu
            } else {
                // Ticks each minute so "2m" stays honest without resetting scroll.
                TimelineView(.periodic(from: Date(), by: 60)) { context in
                    Text(Self.relative(event.timestamp, asOf: context.date))
                        .font(.caption).foregroundStyle(.tertiary)
                        .monospacedDigit()
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 7)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .contextMenu { if canModerate { moderationButtons } }
    }

    private var moderationMenu: some View {
        Menu {
            moderationButtons
        } label: {
            Image(systemName: "ellipsis.circle").font(.caption2)
        }
        .menuStyle(.button).buttonStyle(.borderless).menuIndicator(.hidden).fixedSize()
    }

    @ViewBuilder private var moderationButtons: some View {
        Button("Delete message") { Task { await model.deleteMessage(event) } }
        Button("Mute @\(event.username)") { Task { await model.muteAuthor(event) } }
        Button("Unmute @\(event.username)") { model.unmuteAuthor(event) }
        Button("Ban @\(event.username)", role: .destructive) { Task { await model.banAuthor(event) } }
    }

    static func relative(_ date: Date, asOf now: Date) -> String {
        let s = max(0, Int(now.timeIntervalSince(date)))
        switch s {
        case ..<10:     return "now"
        case ..<60:     return "\(s)s"
        case ..<3600:   return "\(s / 60)m"
        case ..<86400:  return "\(s / 3600)h"
        default:        return "\(s / 86400)d"
        }
    }
}

/// Post a message to chat over REST or the gateway (SendMessage). Shown only when the token
/// granted `chat:write`.
struct ComposeView: View {
    @ObservedObject var model: AppModel
    @State private var text = ""
    @State private var sending = false
    @State private var transport: AppModel.ChatTransport = .rest

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                // REST or the realtime gateway: two ways to send the same message.
                Picker("Send via", selection: $transport) {
                    ForEach(AppModel.ChatTransport.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .help("Send over REST (POST /api/v1/chat/messages) or the gateway (send_message)")
                TextField("Message to chat…", text: $text)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.large)
                    .onSubmit(send)
                Button(action: send) {
                    Image(systemName: "paperplane.fill")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty || sending)
            }
            if let result = model.lastSendResult {
                Text(result)
                    .font(.caption2).foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
    }

    private func send() {
        let toSend = text
        guard !toSend.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        text = ""
        sending = true
        Task {
            await model.sendChat(toSend, via: transport)
            sending = false
        }
    }
}

/// Small live/idle connection indicator, reused by the popover and window.
struct ConnectionBadge: View {
    let connected: Bool
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(connected ? Color.green : Color.yellow).frame(width: 7, height: 7)
            Text(connected ? "Live" : "Connecting…").font(.caption2).foregroundStyle(.secondary)
        }
    }
}

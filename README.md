> [!IMPORTANT]
> This application is meant to be an example with real functionality to allow developers to better understand our API.
> This repo is not actively maintained, and has not been tested in any sort of real production use.

# JoyBar

A native macOS **menu-bar app for JoystickTV** — an at-a-glance view of your
stream and chat, inspired by [RepoBar](https://github.com/steipete/RepoBar)'s
take on GitHub.

Where RepoBar is a *pull* dashboard of repo stats, JoyBar is *push*: it rides
Joystick's realtime gateway (`wss://<host>/cable`, `GatewayChannel`) so it
reflects what's happening in your chat **right now**. It also doubles as a
**reference implementation of the JoystickTV bot API** — the code exercises the
whole surface, and the UI only ever offers what your bot's token was granted.

## Two surfaces

- **Menu-bar popover** — a glance: avatar, LIVE/offline + viewers + uptime,
  today's tips/followers/subs/chats, and a button into the window.
- **Window** — the full app: **Activity** (live feed, moderation, quick-send),
  **Automations**, **Moderation** (banned words), and **Settings**.

The menu-bar icon shows a live dot + viewer count when you're streaming.

## Auth (clean public client — nothing secret ships)

- **Native PKCE login** (`LoginService` + `LoopbackServer` + `PKCE`) — Sign In
  opens your browser, catches the redirect on a random loopback port, and
  exchanges the code for tokens. No client secret.
- **Keychain storage** (`KeychainStore`) with a stable identity from the signed
  `.app`. **Sign Out revokes the grant** server-side (`POST /api/oauth/revoke`,
  RFC 7009).
- **Token refresh** — public access tokens live ~4h; JoyBar refreshes
  proactively (before expiry) and reactively (on a `401`), persisting each
  rotated pair, so it never goes stale.
- **JWT claims** are decoded locally (`JWTClaims`) for identity + granted scopes.
- **Realtime gateway uses the bearer JWT** (the cable accepts `aud:"application"`
  tokens) — no secret. The socket rotates its token on refresh, auto-reconnects
  with backoff.

## Bot API tour (what this demonstrates)

Each capability maps to a granted **scope** and a small, commented spot in the
code, so the repo reads as a worked reference:

| Scope (permission) | What JoyBar does | Where in the code |
|---|---|---|
| (install) | bot name + granted permissions | `BotAPIClient.installation()` → `GET /api/v1/me` |
| `identity:read` | header: username / nickname / avatar | `BotAPIClient.identity()` → `GET /api/v1/me/identity` |
| `stream:read` | live status, viewer count, title | `BotAPIClient.stream()` → `GET /api/v1/me/stream` |
| `followers:read` | follower total | `BotAPIClient.followerCount()` → `GET /api/v1/followers` |
| `moderators:read` | moderator list (Settings) | `BotAPIClient.moderators()` → `GET /api/v1/moderators` |
| `chat:read` | chat in the live feed | `GatewayEventDecoder` (`ChatMessage`) |
| `stream:read` (events) | tips / follows / subs / viewer count | `GatewayEventDecoder` (`StreamEvent`) |
| `subscribers:read` | subscriber count | `GatewayEventDecoder` (`SubscriberCountUpdated`) |
| `chat:write` | quick-send box (REST or gateway) · command auto-responder · viewer greeter | `BotActions.sendMessage()` → `POST /api/v1/chat/messages`; `GatewayClient.perform("send_message", …)` |
| `chat:moderate` | Delete / Mute / Unmute / Ban on a chat row | `BotActions.*` (REST) + `GatewayClient.perform("unmute_user")` |
| `chat:whisper:write` | thank-you whisper to new followers/subs | `GatewayClient.perform("send_whisper", …)` (socket-only) |
| `stream:manage` | banned-words moderation pane (list/add/remove) | `BotActions.bannedWords()` / `addBannedWord()` / `removeBannedWord()` → `/api/v1/banned-words` |
| `ViewUserPresence` | greet viewers on join | `GatewayEventDecoder` (`UserPresence`) → `AppModel.greet` |

**Posting as the streamer.** A message can appear from the bot or from the
streamer, but that isn't chosen per message: a `send_mode` field in the request
is ignored. It comes from the bot's **Messages appear from** setting in its app
settings on joystick.tv, and posting as the streamer also needs each streamer to
approve it on their install (at install, or through the reauthorize prompt sent
when the setting changes). Until both are in place, messages post as the bot.
The REST reply's `send_mode` (`bot_identity` / `user_identity`) says which one
happened, and JoyBar shows it in the status line. The gateway sends no reply;
a message posted as the streamer comes back on the feed as their own chat.

**Two transports, both shown:** REST (`BotAPIClient` reads, `BotActions` writes)
over bearer JWT, and the realtime gateway (`GatewayClient`) over ActionCable.

**Scope-gated UI** — the compose box, moderation actions, and Moderation pane
only appear when the token actually granted the matching scope
(`AppModel.canSendMessage` / `canModerate` / `canWhisper` / `canManageWords`), so
the app never offers what the bot can't do.

**Automations** (opt-in, in Settings — default off, since they post to your
chat, and persisted): a `!command → reply` auto-responder (editable rules in the
Automations pane), a join greeter, and thank-you whispers — the classic "why
build a bot" flows, built on the same `BotActions` + gateway plumbing. When one
fires, JoyBar logs it into the feed so you can see the bot act.

## Configure & run

Config is read from a `JOYBAR_*` env var, else UserDefaults, else a default —
only `JOYBAR_*` keys (no legacy aliases). At minimum set your bot's client id.

Dev (env-configured):

```bash
export JOYBAR_BASE_URL=https://joystick.tv       # your deploy
export JOYBAR_CLIENT_ID=<your public bot's client id>
swift build && swift run
```

Click the menu-bar icon → **Sign In**, approve in the browser, and you're live.

### Build a signed .app

```bash
./build-app.sh          # → JoyBar.app, code-signed, with an icon
```

A menu-bar-agent bundle (`LSUIElement`, bundle id `tv.joystick.joybar`) signed
with a stable identity — which gives a durable Keychain identity and enables
notifications + launch-at-login. A Finder-launched app has no shell env, so
configure it once via UserDefaults:

```bash
defaults write tv.joystick.joybar JOYBAR_BASE_URL  https://joystick.tv
defaults write tv.joystick.joybar JOYBAR_CLIENT_ID <client id>
```

## Architecture

AppKit shell, SwiftUI content — the same split RepoBar uses.

```
main.swift            NSApplication bootstrap (.accessory agent)
AppDelegate           lifecycle → builds AppModel + MenuBarController
MenuBarController      NSStatusItem + NSPopover (glance) + NSWindow (dashboard)
AppModel              @MainActor store: state, feed, auth, automations
Models/               Account · DailyTotals · MenuBarSummary · ActivityEvent
                      GatewayMessage · Tokens · ChatCommand · BotAPITypes
Services/
  OAuthConfig         base URL / client id / scope
  PKCE                S256 verifier + challenge (CryptoKit)
  LoopbackServer      one-shot NWListener that catches the redirect
  LoginService        PKCE login · token refresh · revoke
  KeychainStore       token storage in the login Keychain
  JWTClaims           local decode of bot_id / channel_id / scopes
  BotAPIClient        Bot API v1 reads
  BotActions          Bot API v1 writes (send / moderate / banned words)
  GatewayClient       ActionCable gateway (bearer JWT, auto-reconnect)
  GatewayEventDecoder envelope → GatewayMessage (unit-tested)
  NotificationManager native notifications (bundle-only)
  LoginItem           launch at login via SMAppService (bundle-only)
  Prefs               persisted on/off preferences
Views/
  MenuBarPopoverView  minimal glance
  MainWindowView      Activity / Automations / Moderation / Settings panes
  RootView            shared building blocks (header, feed, compose, …)
Tests/                PKCE · loopback capture · JWT · gateway decode · DTOs
```

## Test

```bash
swift test
```

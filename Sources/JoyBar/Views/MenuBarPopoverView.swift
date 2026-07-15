import SwiftUI

/// The menu-bar popover: a minimal glance. Live status + today's totals + a
/// button into the full window. Everything detailed/configurable lives in
/// `MainWindowView`.
struct MenuBarPopoverView: View {
    @ObservedObject var model: AppModel
    let onOpenWindow: () -> Void

    var body: some View {
        Group {
            if model.isAuthorized {
                dashboard
            } else {
                SignedOutView(model: model)
            }
        }
        .frame(width: 300)
    }

    private var dashboard: some View {
        VStack(spacing: 0) {
            HeaderView(account: model.account, subscriberCount: model.subscriberCount)
            Divider()
            TotalsView(totals: model.totals)
            Divider()
            HStack {
                ConnectionBadge(connected: model.gatewayConnected)
                Spacer()
                Button("Open JoyBar") { onOpenWindow() }
                    .font(.caption2).buttonStyle(.link)
                Button("Quit") { NSApplication.shared.terminate(nil) }
                    .font(.caption2).buttonStyle(.link)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
        }
    }
}

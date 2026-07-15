import AppKit
import SwiftUI
import Combine

/// AppKit menu-bar plumbing: an `NSStatusItem` whose title reflects live state,
/// a minimal `NSPopover` glance, and a full `NSWindow` dashboard opened on
/// demand. RepoBar uses the same AppKit-shell / SwiftUI-content split.
@MainActor
final class MenuBarController: NSObject, NSWindowDelegate {
    private let statusItem: NSStatusItem
    private let popover = NSPopover()
    private let model: AppModel
    private var window: NSWindow?
    private var cancellables = Set<AnyCancellable>()

    init(model: AppModel) {
        self.model = model
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        popover.behavior = .transient
        let hosting = NSHostingController(
            rootView: MenuBarPopoverView(model: model, onOpenWindow: { [weak self] in self?.showWindow() }))
        // Size the popover to the SwiftUI content instead of a fixed frame, so
        // there's no empty gap above a short glance.
        hosting.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hosting

        if let button = statusItem.button {
            button.action = #selector(togglePopover)
            button.target = self
        }

        // Reflect the model's summary in the menu-bar title as it changes.
        model.$menuBarSummary
            .receive(on: RunLoop.main)
            .sink { [weak self] summary in self?.render(summary) }
            .store(in: &cancellables)

        render(model.menuBarSummary)
    }

    private func render(_ summary: MenuBarSummary) {
        guard let button = statusItem.button else { return }
        let symbol = summary.isLive ? "dot.radiowaves.left.and.right" : "gamecontroller"
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "JoyBar")
        button.image?.isTemplate = true
        button.title = summary.title.isEmpty ? "" : " \(summary.title)"
        button.imagePosition = .imageLeading
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    /// Open (or focus) the full dashboard window. Created lazily and reused.
    /// We flip to `.regular` while it's open so the window can take keyboard
    /// focus (text fields, the command editor); back to `.accessory` on close.
    func showWindow() {
        popover.performClose(nil)
        if window == nil {
            let hosting = NSHostingController(rootView: MainWindowView(model: model))
            let win = NSWindow(contentViewController: hosting)
            win.title = ""
            win.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            // Unified look: sidebar runs full-height with the traffic lights
            // floating over it, no separate title-bar chrome.
            win.titlebarAppearsTransparent = true
            win.titleVisibility = .hidden
            // Non-opaque so the sidebar's behind-window vibrancy shows the desktop.
            win.isOpaque = false
            win.backgroundColor = .clear
            win.isReleasedWhenClosed = false
            win.delegate = self
            // Open as large as the screen usably allows.
            if let frame = NSScreen.main?.visibleFrame {
                win.setFrame(frame, display: true)
            } else {
                win.setContentSize(NSSize(width: 1100, height: 780))
                win.center()
            }
            window = win
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        // Back to a pure menu-bar agent when the window is dismissed.
        NSApp.setActivationPolicy(.accessory)
    }
}

import AppKit

// JoyBar is a menu-bar agent: no Dock icon, no main window — just an
// NSStatusItem. `.accessory` gives us that activation policy. We're on the main
// thread at process launch, so assume the main actor for the AppKit setup.
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}

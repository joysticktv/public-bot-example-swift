import AppKit

/// Owns the app lifecycle. Builds the model and the menu-bar controller, then
/// kicks the model off so it starts loading tokens and (eventually) streaming
/// live events from Joystick.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var menuBar: MenuBarController?
    private let model = AppModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        menuBar = MenuBarController(model: model)
        model.start()
    }
}

import Foundation
import UserNotifications

/// Native notifications for celebratory events. Only active in a bundled `.app`
/// — `UNUserNotificationCenter` requires a bundle identifier, so under `swift
/// run` (no bundle) this is a safe no-op.
struct NotificationManager {
    static var isAvailable: Bool { Bundle.main.bundleIdentifier != nil }

    func requestAuthorization() {
        guard Self.isAvailable else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func notify(title: String, body: String) {
        guard Self.isAvailable else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}

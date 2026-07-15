import Foundation

/// Tiny UserDefaults wrapper for persisted on/off preferences, so toggles
/// (sounds, notifications, automations) survive relaunch.
enum Prefs {
    static func bool(_ key: String, default def: Bool) -> Bool {
        UserDefaults.standard.object(forKey: "pref.\(key)") as? Bool ?? def
    }
    static func set(_ key: String, _ value: Bool) {
        UserDefaults.standard.set(value, forKey: "pref.\(key)")
    }
    static func string(_ key: String, default def: String) -> String {
        UserDefaults.standard.string(forKey: "pref.\(key)") ?? def
    }
    static func setString(_ key: String, _ value: String) {
        UserDefaults.standard.set(value, forKey: "pref.\(key)")
    }
}

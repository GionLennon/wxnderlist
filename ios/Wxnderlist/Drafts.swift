import Foundation

/// What's written and not yet added: kept per list (its add field) and per to-do (its comment
/// field), so leaving the screen or the app doesn't lose it. Adding or clearing it removes it.
/// Abkürzung: in UserDefaults, on this device only, and not cleared on sign-out; move it into the
/// store if drafts should follow an account.
enum Drafts {
    private static let prefix = "draft."

    static func text(_ key: String) -> String { UserDefaults.standard.string(forKey: prefix + key) ?? "" }

    static func save(_ key: String, _ text: String) {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            UserDefaults.standard.removeObject(forKey: prefix + key)
        } else {
            UserDefaults.standard.set(text, forKey: prefix + key)
        }
    }
}

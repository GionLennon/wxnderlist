import Foundation

/// A change the server refused, put back to what the server last had (`SyncEngine.revert`).
/// The app says so, so a choice that jumps back says why. For settings it names what was refused.
public struct Refusal: Sendable, Equatable {
    public let type: EntityType
    /// For settings: each refused key and the value that was refused.
    public let settings: [String: String]
    /// The server's reason: its message, or a field's error ("is not allowed for theme").
    public let reason: String?
    public let status: Int

    public init(type: EntityType, settings: [String: String] = [:], reason: String?, status: Int) {
        self.type = type
        self.settings = settings
        self.reason = reason
        self.status = status
    }

    /// The reason in an API error's body: `message`, else the first field error.
    public static func reason(_ error: ApiError) -> String? {
        if let message = error.message { return message }
        let fields = error.body["fields"]?.objectValue ?? [:]
        for key in fields.keys.sorted() {
            if let first = fields[key]?.arrayValue?.first?.stringValue { return first }
        }
        return error.code
    }

    /// What the app shows. A setting the server doesn't allow (an older server that doesn't know
    /// a newer theme) says the server may need updating; anything else gives the server's reason.
    public var message: String {
        let key = ["theme", "appearance", "font"].first { settings[$0] != nil } ?? settings.keys.sorted().first
        if let key, key.hasPrefix("group_by"), reason?.hasPrefix("is not") == true {
            return "The server doesn't know Group By, so it wasn't saved. The server may need updating."
        }
        if let key, let value = settings[key] {
            let shown = Self.shown(key, value)
            let what = switch key {
            case "theme": String(localized: "the theme “\(shown)”")
            case "appearance": String(localized: "the appearance “\(shown)”")
            case "font": String(localized: "the font “\(shown)”")
            default: "the \(key.replacingOccurrences(of: "_", with: " ")) “\(shown)”"
            }
            if reason?.hasPrefix("is not allowed") == true {
                return String(localized: "The server doesn't know \(what), so it wasn't saved. The server may need updating.")
            }
            return String(localized: "The server didn't save \(what)") + (reason.map { ": \($0)." } ?? ".")
        }
        return String(localized: "The server didn't save a change") + (reason.map { ": \($0)." } ?? ".")
    }

    static func shown(_ key: String, _ value: String) -> String {
        key == "theme" ? value : value.prefix(1).uppercased() + value.dropFirst()
    }
}

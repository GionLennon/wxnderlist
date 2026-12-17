import Foundation

/// What Settings calls a setting's values, in the order it lists them: the same on the Mac, the
/// iPhone and the web (the `labels` in fixtures/settings.json).
public enum SettingOptions {
    public struct Option: Equatable, Hashable, Sendable {
        public let label: String
        public let value: String
        public init(_ label: String, _ value: String) { (self.label, self.value) = (label, value) }
    }

    public static let smartList = [Option("Always", "show"), Option("Automatic", "auto"), Option("Never", "hide")]
    public static let newTodos = [Option("Top of list", "top"), Option("Bottom of list", "bottom")]
    public static let weekStart = [Option("Monday", "monday"), Option("Sunday", "sunday"), Option("Saturday", "saturday")]
    public static let badge = [Option("Overdue and today", "overdue_today"), Option("Inbox", "inbox"), Option("Off", "off")]
    /// The theme's own font first; a menu draws a line under it.
    public static let font = [Option("Theme default", "theme"), Option("Rounded", "rounded"), Option("Grotesk", "grotesk"), Option("Serif", "serif"), Option("Mono", "mono")]
    public static let appearance = [Option("System", "system"), Option("Light", "light"), Option("Dark", "dark")]

    /// The options for a setting's key (every `smart_list.*` has the same ones); nil when it isn't a choice.
    public static func of(_ key: String) -> [Option]? {
        if key.hasPrefix("smart_list.") { return smartList }
        return switch key {
        case "new_todo_position": newTodos
        case "start_week": weekStart
        case "badge": badge
        case "font": font
        case "appearance": appearance
        default: nil
        }
    }
}

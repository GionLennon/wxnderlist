import Foundation

/// The line an empty Inbox or smart list shows above its ruled lines: what shows up there
/// and how something gets there. The same words on every client (fixtures/empty_states.json,
/// which the web's Wx.EmptyState reads). Ordinary lists show the ruled lines alone.
public enum EmptyState {
    public static let inbox = String(localized: "To-dos without a list land here. Type one in the box to add it.")

    public static func text(for smart: Store.SmartList) -> String {
        switch smart {
        case .today: String(localized: "To-dos due today show up here, from all your lists. Add one here and it's due today.")
        case .tomorrow: String(localized: "To-dos due tomorrow show up here. Add one here and it's due tomorrow.")
        case .starred: String(localized: "Starred to-dos from all your lists show up here. Star one to add it.")
        case .assigned: String(localized: "To-dos someone assigns to you show up here, from all your lists.")
        case .agents: String(localized: "To-dos assigned to agents show up here, by what they're doing. Assign one to an agent to add it.")
        case .all: String(localized: "Every open to-do from all your lists shows up here.")
        case .completed: String(localized: "To-dos you complete show up here.")
        }
    }

    /// The line for a place, or nil (an ordinary list: the ruled lines alone).
    public static func text(isInbox: Bool) -> String? { isInbox ? inbox : nil }
}

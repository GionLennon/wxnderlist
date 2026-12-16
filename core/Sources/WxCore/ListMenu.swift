import Foundation

/// The menu behind a list's ⋯, the same items on the Mac and the iPhone. Each client draws it with its own stock menu (an `NSMenu`, a SwiftUI
/// `Menu`) from these sections; a separator goes between each two.
///
///   1. Group By ▸ (where the view has choices: `Grouping.choices`), Sort By ▸ (lists only).
///   2. Show History, Share… (lists other than the Inbox).
///   3. Copy as Text, Share as Text… (lists).
///   4. Delete List…, Leave List… or Leave Folder… (`ListLeaving`; never the Inbox), asked first.
///
/// Sections with nothing in them aren't there (so no separator beside them). No subtitles or
/// values: the current choice shows only as the check inside its submenu.
public enum ListMenu {
    public enum Item: Equatable, Sendable {
        case groupBy, sortBy, showHistory, share, copyAsText, shareAsText
        case leave(ListLeaving)

        /// Its words (title case, as both platforms' menus write them).
        public var title: String {
            switch self {
            case .groupBy: "Group By"
            case .sortBy: "Sort By"
            case .showHistory: "Show History"
            case .share: "Share…"
            case .copyAsText: "Copy as Text"
            case .shareAsText: "Share as Text…"
            case .leave(.delete): "Delete List…"
            case .leave(.leaveList): "Leave List…"
            case .leave(.leaveFolder): "Leave Folder…"
            }
        }

        /// Its SF Symbol.
        public var symbol: String {
            switch self {
            case .groupBy: "rectangle.3.group"
            case .sortBy: "arrow.up.arrow.down"
            case .showHistory: "clock.arrow.circlepath"
            case .share: "person.badge.plus"
            case .copyAsText: "doc.on.doc"
            case .shareAsText: "square.and.arrow.up"
            case .leave(.delete): "trash"
            case .leave: "rectangle.portrait.and.arrow.right"
            }
        }

        /// Deletes or leaves (drawn as destructive where the platform does).
        public var destructive: Bool { if case .leave = self { true } else { false } }
    }

    /// What the open view is, for its menu.
    public enum Subject: Equatable, Sendable {
        /// A list: the Inbox or not, and what Delete or Leave does for me (nil: nothing).
        case list(inbox: Bool, leaving: ListLeaving?)
        case smart(Store.SmartList)
    }

    /// The menu's sections, in order, the empty ones left out. Empty: no ⋯ at all.
    public static func sections(_ subject: Subject) -> [[Item]] {
        let choices: [Grouping]
        var view: [Item] = [], people: [Item] = [], text: [Item] = [], leave: [Item] = []
        switch subject {
        case .list(let inbox, let leaving):
            choices = Grouping.choices(smart: nil)
            if !choices.isEmpty { view.append(.groupBy) }
            view.append(.sortBy)
            if !inbox { people = [.showHistory, .share] }
            text = [.copyAsText, .shareAsText]
            // The Inbox is never deleted or left (its owner's ListLeaving is .delete).
            if !inbox, let leaving { leave = [.leave(leaving)] }
        case .smart(let kind):
            choices = Grouping.choices(smart: kind)
            if !choices.isEmpty { view.append(.groupBy) }
        }
        return [view, people, text, leave].filter { !$0.isEmpty }
    }

    /// Sort By's choices, as stored (`list_preferences.sort`), with their words. The Inbox is never
    /// shared: its "shared" order is "Manual order", and it has no "My own order".
    public static func sortChoices(inbox: Bool) -> [(value: String, title: String)] {
        inbox
            ? [("shared", "Manual Order"), ("alpha", "Alphabetically"), ("recent", "Newest First")]
            : [("shared", "Shared Order"), ("alpha", "Alphabetically"), ("recent", "Newest First"), ("manual", "My Own Order")]
    }

    /// The sort choice that's checked: the stored one (the Inbox's "manual" is its one manual order).
    public static func checkedSort(_ stored: String?, inbox: Bool) -> String {
        let sort = stored ?? "shared"
        return inbox && sort == "manual" ? "shared" : sort
    }
}

import Foundation
import GRDB

extension ListRecord {
    /// The name to show: "Inbox", or the list's title.
    public var displayName: String { isInbox ? String(localized: "Inbox") : title }

    /// The list's symbol (when it has no `emoji`).
    public var symbol: String { "list.bullet" }

    /// The emoji its title starts with, drawn as its icon in the sidebar (nil: `symbol`).
    public var emoji: String? { isInbox ? nil : ListTitle.split(title).emoji }

    /// The name beside its icon in the sidebar: without the emoji that's its icon.
    public var sidebarName: String { isInbox ? String(localized: "Inbox") : ListTitle.split(title).name }
}

/// A list titled with an emoji first ("🏡 Home") shows that emoji as its icon
/// and the rest as its name ("Home"), in the sidebar. The server does the
/// same (`Wx.ListTitle`); both pass fixtures/list_titles.json.
public enum ListTitle {
    /// The emoji the title starts with and the name after it (whitespace at its
    /// start dropped), or nil and the title as it is. A title that's only an
    /// emoji stays as it is: it'd have no name.
    public static func split(_ title: String) -> (emoji: String?, name: String) {
        guard let first = title.first, isEmoji(first) else { return (nil, title) }
        let name = title.dropFirst().drop { $0.isWhitespace }
        return name.isEmpty ? (nil, title) : (String(first), String(name))
    }

    /// An emoji drawn as a picture: one shown that way by default (🏡), or one
    /// made so with more after it (❤️, 1️⃣, 👍🏽, 🏳️‍🌈). Not a digit, # or ©.
    static func isEmoji(_ c: Character) -> Bool {
        guard let first = c.unicodeScalars.first else { return false }
        if first.properties.isEmojiPresentation { return true }
        return first.properties.isEmoji && c.unicodeScalars.count > 1
            && c.unicodeScalars.dropFirst().contains { $0.value == 0xFE0F || $0.value == 0x20E3 || $0.value == 0x200D || $0.properties.isEmojiModifier }
    }
}

extension Store {
    /// Columns from encrypted lists, which are gone. Kept registered: databases
    /// that ran it have the columns, and a shipped migration never changes.
    static func registerEncryptedListsMigration(_ migrator: inout DatabaseMigrator) {
        migrator.registerMigration("v18 encrypted lists") { db in
            try db.alter(table: "lists") { t in
                t.add(column: "encrypted", .boolean)
                t.add(column: "key_generation", .integer)
            }
        }
    }

    /// The same: a column from encrypted files, unused now.
    static func registerFileKeysMigration(_ migrator: inout DatabaseMigrator) {
        migrator.registerMigration("v19 file keys") { db in
            try db.alter(table: "files") { t in t.add(column: "content_key", .text) }
        }
    }
}

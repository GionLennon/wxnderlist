import Foundation

/// Finding a list by what someone typed (`wx add Garden …`): its link (`ListLink`), its id (or the start or end
/// of one), its title, or its title without the emoji in front ("Garden" finds
/// "🔊 Garden", so renaming a list with an emoji doesn't break scripts). The Inbox is
/// "Inbox" whatever it's called.
public enum ListLookup {
    public struct Result: Equatable, Sendable {
        /// What it matched: one is an answer, several need an id.
        public var matches: [ListRecord]
        /// Nothing matched: lists whose names contain what was typed, to suggest.
        public var suggestions: [ListRecord]
    }

    public static func find(_ query: String, in lists: [ListRecord], idMatches: (String, String) -> Bool) -> Result {
        let typed = query.trimmingCharacters(in: .whitespaces)
        if let id = ListLink.id(from: typed) { return Result(matches: lists.filter { $0.id.lowercased() == id }, suggestions: []) }
        let lower = typed.lowercased()
        let byID = lists.filter { idMatches($0.id, typed) }
        if !byID.isEmpty { return Result(matches: byID, suggestions: []) }
        // The whole title first (two lists may differ only by their emoji), then the name beside the emoji.
        let exact = lists.filter { $0.title.lowercased() == lower || ($0.isInbox && lower == "inbox") }
        if !exact.isEmpty { return Result(matches: exact, suggestions: []) }
        let named = lists.filter { $0.sidebarName.lowercased() == ListTitle.split(typed).name.lowercased() && !typed.isEmpty }
        if !named.isEmpty { return Result(matches: named, suggestions: []) }
        let close = lower.isEmpty ? [] : lists.filter { $0.displayName.lowercased().contains(lower) || lower.contains($0.sidebarName.lowercased()) && !$0.sidebarName.isEmpty }
        return Result(matches: [], suggestions: Array(close.prefix(3)))
    }
}

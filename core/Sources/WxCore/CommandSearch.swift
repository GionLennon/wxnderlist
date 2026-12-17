import Foundation
import GRDB

/// ⌘K is commands and search in one field. What it shows for a query is laid
/// out here so every client agrees (fixtures/command_search.json, shared with
/// Wx.CommandBar on the server):
/// - nothing typed: `defaults` (CommandBar.defaults: the selection's main commands,
///   Add, Go to);
/// - ">" first: commands only;
/// - otherwise: up to 3 commands, then lists whose name holds every word (5 at
///   most), then items (8 at most), then "Show all results" when there are items,
///   and last, always, adding what's typed as a to-do (quick add).
public enum CommandSearch {
    public enum Result: Equatable, Sendable {
        case command(Command)
        case list(id: String, title: String)
        /// An item: its title, its list's name, and where the words matched
        /// ("task", "page", "comment", "subtask") with a snippet.
        case item(taskID: String, title: String, listTitle: String, matched: String, snippet: String)
        case showAll(String)
        /// Add what's typed as a to-do (the add bar's reading of dates and #tags).
        case add(String)

        public var id: String {
            switch self {
            case .command(let c): "command:\(c.id)"
            case .list(let id, _): "list:\(id)"
            case .item(let id, _, _, _, _): "item:\(id)"
            case .showAll(let q): "all:\(q)"
            case .add(let q): "add:\(q)"
            }
        }
    }

    public struct Hit: Sendable {
        public var taskID, title, listTitle, matched, snippet: String
        public init(taskID: String, title: String, listTitle: String, matched: String, snippet: String) {
            self.taskID = taskID; self.title = title; self.listTitle = listTitle; self.matched = matched; self.snippet = snippet
        }
    }

    public static let commandLimit = 3, listLimit = 5, itemLimit = 8

    /// The words a query searches for (none for a ">" query or an empty one).
    public static func searchWords(_ query: String) -> String? {
        let q = query.trimmingCharacters(in: .whitespaces)
        return q.isEmpty || q.hasPrefix(">") ? nil : q
    }

    public static func results(_ query: String, commands: [Command], defaults: [Result], lists: [(id: String, title: String)], hits: [Hit]) -> [Result] {
        let q = query.trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return defaults }
        if q.hasPrefix(">") { return CommandBar.matches(String(q.dropFirst()), in: commands).map(Result.command) }
        let words = q.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        var out = CommandBar.matches(q, in: commands, limit: commandLimit).map(Result.command)
        out += lists.filter { l in words.allSatisfy { l.title.lowercased().contains($0) } }.prefix(listLimit).map { Result.list(id: $0.id, title: $0.title) }
        out += hits.prefix(itemLimit).map { Result.item(taskID: $0.taskID, title: $0.title, listTitle: $0.listTitle, matched: $0.matched, snippet: $0.snippet) }
        if !hits.isEmpty { out.append(.showAll(q)) }
        out.append(.add(q))
        return out
    }
}

extension Store {
    /// Subtask titles in the search index (they find their to-do).
    static func registerSubtaskSearchMigration(_ migrator: inout DatabaseMigrator) {
        migrator.registerMigration("v13 subtask search") { db in
            try db.execute(sql: """
                CREATE TRIGGER search_subtasks_insert AFTER INSERT ON subtasks BEGIN
                    INSERT INTO search (kind, row_id, task_id, body) VALUES ('subtask', new.id, new.task_id, new.title);
                END;
                CREATE TRIGGER search_subtasks_update AFTER UPDATE OF title, task_id ON subtasks BEGIN
                    DELETE FROM search WHERE kind = 'subtask' AND row_id = old.id;
                    INSERT INTO search (kind, row_id, task_id, body) VALUES ('subtask', new.id, new.task_id, new.title);
                END;
                CREATE TRIGGER search_subtasks_delete AFTER DELETE ON subtasks BEGIN
                    DELETE FROM search WHERE kind = 'subtask' AND row_id = old.id;
                END;
                INSERT INTO search (kind, row_id, task_id, body) SELECT 'subtask', id, task_id, title FROM subtasks;
                """)
        }
    }

    /// ⌘K's item hits for a query: the search, with each item's list name.
    public func commandHits(_ query: String) -> [CommandSearch.Hit] {
        guard let words = CommandSearch.searchWords(query) else { return [] }
        let titles = Dictionary(((try? lists()) ?? []).map { ($0.id, $0.isInbox ? String(localized: "Inbox") : $0.title) }, uniquingKeysWith: { a, _ in a })
        return ((try? search(words, limit: CommandSearch.itemLimit + 1)) ?? []).compactMap { hit in
            guard let list = titles[hit.task.listID] else { return nil }
            return CommandSearch.Hit(taskID: hit.task.id, title: hit.task.title, listTitle: list, matched: hit.kind, snippet: hit.snippet)
        }
    }
}

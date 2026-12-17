import Foundation
import GRDB

/// Local full-text search (SQLite FTS5) over to-do titles, pages' text,
/// subtask titles and comments. Triggers keep the index current, so
/// sync and local edits never need to think about it. Old note rows are still
/// indexed (the triggers are a migration) but never match: notes are gone. Search is per device and
/// works offline; the server isn't involved.
extension Store {
    static func registerSearchMigration(_ migrator: inout DatabaseMigrator) {
        migrator.registerMigration("v5 search") { db in
            try db.execute(sql: """
                CREATE VIRTUAL TABLE search USING fts5(
                    kind UNINDEXED, row_id UNINDEXED, task_id UNINDEXED, body,
                    tokenize = 'unicode61 remove_diacritics 2'
                );
                """)
            for (table, column, taskColumn, kind) in [
                ("tasks", "title", "id", "task"), ("notes", "plain_text", "task_id", "note"), ("comments", "text", "task_id", "comment"),
            ] {
                try db.execute(sql: """
                    CREATE TRIGGER search_\(table)_insert AFTER INSERT ON \(table) BEGIN
                        INSERT INTO search (kind, row_id, task_id, body) VALUES ('\(kind)', new.id, new.\(taskColumn), new.\(column));
                    END;
                    CREATE TRIGGER search_\(table)_update AFTER UPDATE OF \(column), \(taskColumn) ON \(table) BEGIN
                        DELETE FROM search WHERE kind = '\(kind)' AND row_id = old.id;
                        INSERT INTO search (kind, row_id, task_id, body) VALUES ('\(kind)', new.id, new.\(taskColumn), new.\(column));
                    END;
                    CREATE TRIGGER search_\(table)_delete AFTER DELETE ON \(table) BEGIN
                        DELETE FROM search WHERE kind = '\(kind)' AND row_id = old.id;
                    END;
                    INSERT INTO search (kind, row_id, task_id, body) SELECT '\(kind)', id, \(taskColumn), \(column) FROM \(table);
                    """)
            }
        }
    }

    /// A page's text in the search index (it finds its to-do): the page is
    /// where a to-do's writing lives now.
    static func registerPageSearchMigration(_ migrator: inout DatabaseMigrator) {
        migrator.registerMigration("v22 page search") { db in
            try db.execute(sql: """
                CREATE TRIGGER search_pages_insert AFTER INSERT ON pages BEGIN
                    INSERT INTO search (kind, row_id, task_id, body) VALUES ('page', new.id, new.task_id, new.plain_text);
                END;
                CREATE TRIGGER search_pages_update AFTER UPDATE OF plain_text, task_id ON pages BEGIN
                    DELETE FROM search WHERE kind = 'page' AND row_id = old.id;
                    INSERT INTO search (kind, row_id, task_id, body) VALUES ('page', new.id, new.task_id, new.plain_text);
                END;
                CREATE TRIGGER search_pages_delete AFTER DELETE ON pages BEGIN
                    DELETE FROM search WHERE kind = 'page' AND row_id = old.id;
                END;
                INSERT INTO search (kind, row_id, task_id, body) SELECT 'page', id, task_id, plain_text FROM pages;
                """)
        }
    }

    public struct SearchHit: Sendable {
        public let task: TaskRecord
        /// Where it matched: "task", "page", "subtask" or "comment", with a snippet.
        public let kind: String
        public let snippet: String
    }

    /// To-dos matching every word of `query` (each as a prefix): open ones first, then
    /// completed ones (as the web's search), each best first.
    public func search(_ query: String, limit: Int = 50) throws -> [SearchHit] {
        let words = query.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        guard !words.isEmpty else { return [] }
        let match = words.map { "\"\($0.replacingOccurrences(of: "\"", with: ""))\"*" }.joined(separator: " ")
        // Only lists I've accepted: an invitation's list is downloaded but hidden.
        let open = Set(try lists().map(\.id))
        return try read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT s.kind, s.task_id, snippet(search, 3, '[', ']', '…', 8) AS snippet
                FROM search s JOIN tasks t ON t.id = s.task_id
                WHERE search MATCH ? AND s.kind != 'note' ORDER BY t.completed, rank LIMIT ?
                """, arguments: [match, limit * 3])
            var seen = Set<String>()
            var hits: [SearchHit] = []
            for row in rows {
                let taskID: String = row["task_id"]
                guard seen.insert(taskID).inserted, let task = try TaskRecord.fetchOne(db, key: taskID), open.contains(task.listID) else { continue }
                hits.append(SearchHit(task: task, kind: row["kind"], snippet: row["snippet"]))
                if hits.count == limit { break }
            }
            return hits
        }
    }

    /// To-dos with `#tag` in their title, page, subtasks or comments.
    public func tagged(_ tag: String) throws -> [TaskRecord] {
        let tag = tag.trimmingCharacters(in: CharacterSet(charactersIn: "#")).lowercased()
        let open = Set(try lists().map(\.id))
        return try read { db in
            let rows = try Row.fetchAll(db, sql: "SELECT task_id, body FROM search WHERE search MATCH ? AND kind != 'note'", arguments: ["\"\(tag)\""])
            var ids: [String] = []
            for row in rows {
                let id: String = row["task_id"]
                if !ids.contains(id), QuickAdd.hashtags(in: row["body"]).contains(tag) { ids.append(id) }
            }
            return try TaskRecord.fetchAll(db, keys: ids).filter { open.contains($0.listID) }.sorted { $0.position < $1.position }
        }
    }

    /// Every hashtag in use, alphabetically.
    public func tags() throws -> [String] {
        let open = Set(try lists().map(\.id))
        return try read { db in
            let rows = try Row.fetchAll(db, sql: "SELECT s.body, t.list_id FROM search s JOIN tasks t ON t.id = s.task_id WHERE s.body LIKE '%#%' AND s.kind != 'note'")
            let bodies = rows.filter { open.contains($0["list_id"] as String) }.map { $0["body"] as String }
            return Array(Set(bodies.flatMap(QuickAdd.hashtags(in:)))).sorted()
        }
    }
}

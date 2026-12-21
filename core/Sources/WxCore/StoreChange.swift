import Foundation
import GRDB
import Synchronization

/// What a committed change can show, so an app draws again only what it can affect
/// (docs/ui-state.md, "What a change redraws"). In order: each covers the ones before it.
public enum StoreChange: Int, Comparable, Sendable {
    /// Sync's own notes: revisions, what waits to be sent and what it's merged from.
    case bookkeeping
    /// The writing on to-dos' pages too. Only the open page shows it: a page item's
    /// (its row shows its text) is `everything`.
    case pages
    /// Anything else.
    case everything

    public static func < (a: StoreChange, b: StoreChange) -> Bool { a.rawValue < b.rawValue }
}

extension Store {
    /// Like `observe`, and says what the change can show.
    public func observeChanges(_ onChange: @escaping @Sendable (StoreChange) -> Void) -> StoreObserver {
        let watcher = ChangeWatcher(onChange)
        db.add(transactionObserver: watcher, extent: .observerLifetime)
        return StoreObserver(AnyDatabaseCancellable { watcher.cancel() })
    }
}

/// Sorts each transaction's writes into a `StoreChange`. GRDB calls it on the store's queue.
private final class ChangeWatcher: TransactionObserver, @unchecked Sendable {
    private let onChange: @Sendable (StoreChange) -> Void
    private let cancelled = Atomic<Bool>(false)
    /// The transaction's change so far (nil: nothing written).
    private var change: StoreChange?
    /// Pages whose writing changed (rowids).
    private var pages = Set<Int64>()
    /// Tables the statement being run updates only sync's columns of.
    private var syncColumnsOnly = Set<String>()

    init(_ onChange: @escaping @Sendable (StoreChange) -> Void) { self.onChange = onChange }

    func cancel() { cancelled.store(true, ordering: .relaxed) }

    /// Tables only sync reads.
    private static let syncTables: Set<String> = ["bases", "pending", "sent_creates"]

    /// Columns only sync reads (History looks at a revision too: it follows every change).
    private static func isSyncs(_ column: String, of table: String) -> Bool {
        column == "revision" || table == "pages" && (column == "created_at" || column == "updated_at")
    }

    /// Called before each statement: the only place that says which columns it updates.
    func observes(eventsOfKind kind: DatabaseEventKind) -> Bool {
        if case .update(let table, let columns) = kind {
            if columns.allSatisfy({ Self.isSyncs($0, of: table) }) { syncColumnsOnly.insert(table) } else { syncColumnsOnly.remove(table) }
        }
        return true
    }

    func databaseDidChange() { all() }

    func databaseDidChange(with event: DatabaseEvent) {
        let table = event.tableName
        // The search index follows the other tables (its triggers).
        if Self.syncTables.contains(table) || table.hasPrefix("search") || event.kind == .update && syncColumnsOnly.contains(table) {
            change = max(change ?? .bookkeeping, .bookkeeping)
        } else if table == "pages", event.kind != .delete {
            change = max(change ?? .pages, .pages)
            pages.insert(event.rowID)
        } else {
            all()
        }
    }

    /// Nothing more to learn from this transaction.
    private func all() {
        change = .everything
        stopObservingDatabaseChangesUntilNextTransaction()
    }

    func databaseDidCommit(_ db: Database) {
        guard var change else { return }
        if change == .pages, !Self.onlyToDos(db, pages) { change = .everything }
        self.change = nil
        pages = []
        if !cancelled.load(ordering: .relaxed) { onChange(change) }
    }

    func databaseDidRollback(_ db: Database) {
        change = nil
        pages = []
    }

    /// Whether these pages are all on to-dos, links and files: a page item's row (kind "note" in
    /// older rows) shows its page's text.
    private static func onlyToDos(_ db: Database, _ pages: Set<Int64>) -> Bool {
        let marks = databaseQuestionMarks(count: pages.count)
        let count = try? Int.fetchOne(db, sql: """
            SELECT COUNT(*) FROM pages p JOIN tasks t ON t.id = p.task_id WHERE p.rowid IN (\(marks)) AND COALESCE(t.kind, 'todo') NOT IN ('page', 'note')
            """, arguments: StatementArguments(pages))
        return count == pages.count
    }
}

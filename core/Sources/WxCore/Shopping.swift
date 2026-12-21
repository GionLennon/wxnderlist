import Foundation

/// Shopping lists: a list with the switch on groups by aisle, and keeps what was ticked as its catalogue
/// (typing the name again brings it back instead of adding it twice). The twin of the server's
/// `Wx.Reuse` and the shopping parts of `Wx.Tasks`.
extension Store {
    /// The to-do in a list with this name (case, accents and spaces ignored): an open one first, else a
    /// ticked one, else nil.
    public func shoppingMatch(inList listID: String, title: String) throws -> TaskRecord? {
        let key = Aisles.key(title)
        guard !key.isEmpty else { return nil }
        let matches = try tasks(inList: listID).filter { $0.kind == .todo && Aisles.key($0.title) == key }
        return matches.first { !$0.completed } ?? matches.first
    }

    /// The aisle a new to-do named `title` belongs in: what an item of that name in the list has (so a
    /// correction is remembered), else the name's guess, else "other".
    public func aisleForNew(inList listID: String, title: String) throws -> String {
        if let found = try shoppingMatch(inList: listID, title: title), Aisles.isValid(found.aisle) { return found.aisle! }
        return Aisles.guess(title) ?? "other"
    }

    /// Titles of the ticked to-dos, each name once, the latest first: what the add field suggests.
    public func shoppingCatalogue(inList listID: String) throws -> [String] {
        var seen = Set<String>()
        return try tasks(inList: listID).filter { $0.kind == .todo && $0.completed }
            .sorted { ($0.updatedAt ?? "") > ($1.updatedAt ?? "") }
            .map(\.title).filter { seen.insert(Aisles.key($0)).inserted }
    }

    public func isShopping(_ listID: String) -> Bool { ((try? lists()) ?? []).first { $0.id == listID }?.shopping ?? false }
}

extension SyncEngine {
    /// The Shopping list switch. Turning it on gives the to-dos that have no aisle one (their name's guess).
    public func setShopping(_ listID: String, _ on: Bool) throws {
        try edit(ListRecord.self, listID) { $0.shopping = on }
        guard on else { return }
        for t in try store.tasks(inList: listID) where t.kind == .todo && !Aisles.isValid(t.aisle) {
            let aisle = Aisles.guess(t.title) ?? "other"
            try edit(TaskRecord.self, t.id) { $0.aisle = aisle }
        }
    }

    /// What adding `title` to a shopping list does when the name is already there: a ticked one comes back
    /// (reopened), an open one is only pointed at. Nil when the name is new (or the list isn't a shopping list).
    public enum ShoppingMatch: Equatable, Sendable {
        case reopened(TaskRecord)
        case alreadyOpen(TaskRecord)
        /// Open already, and the amount asked for now was added to it.
        case added(TaskRecord)
    }

    public func reuseInShopping(listID: String, title: String, amount: String? = nil) throws -> ShoppingMatch? {
        guard store.isShopping(listID), let found = try store.shoppingMatch(inList: listID, title: title) else { return nil }
        if found.completed {
            try completeTask(found.id, false)
            // It comes back with what's asked for now, not with last time's amount.
            if found.amount != amount { try updateTask(found.id) { $0.amount = amount } }
            return .reopened(try task(found.id))
        }
        if let amount {
            let total = Amounts.merge(found.amount, amount)
            try updateTask(found.id) { $0.amount = total }
            return .added(try task(found.id))
        }
        return .alreadyOpen(found)
    }
}

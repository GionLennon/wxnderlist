import Foundation

/// Where a to-do goes when it's starred or unstarred (fixtures/star_position.json,
/// shared with the server's Wx.StarPlacement). Only open to-dos count.
///
/// - Starring puts it first.
/// - Unstarring one of the starred ones at the top of the list puts it right after
///   them. One further down (not in that group) stays where it is.
public enum StarPlacement {
    public struct Item: Sendable, Equatable {
        public let id: String
        public let position: String
        public let starred: Bool

        public init(id: String, position: String, starred: Bool) {
            self.id = id
            self.position = position
            self.starred = starred
        }
    }

    /// The new position for `id`, or nil when it stays where it is.
    /// `open` is the list's open to-dos in order, before the change.
    public static func position(for id: String, starred: Bool, open: [Item]) throws -> String? {
        let others = open.filter { $0.id != id }
        if starred {
            // Already first: nothing to do.
            if open.first?.id == id { return nil }
            return try SyncEngine.key(between: nil, others.first?.position)
        }
        // Not one of the starred ones at the top: it stays where it is.
        guard open.prefix(while: { $0.starred }).contains(where: { $0.id == id }) else { return nil }
        // The starred ones at the top, not counting this one.
        let top = others.prefix { $0.starred }
        guard let last = top.last else { return nil }
        let next = others.dropFirst(top.count).first
        // Already right after them: nothing to do.
        if let i = open.firstIndex(where: { $0.id == id }), i == top.count { return nil }
        return try SyncEngine.key(between: last.position, next?.position)
    }

    /// Where a new to-do goes when new ones go at the top (the fixture's `new_at_top`): first,
    /// unless the list begins with starred ones and it isn't starred: right after them.
    /// `open`: the list's open to-dos in order; `first`: its first position (done ones too).
    public static func newAtTop(starred: Bool, open: [Item], first: String?) throws -> String {
        let top = starred ? [] : Array(open.prefix { $0.starred })
        guard let last = top.last else { return try FractionalIndex.keyBefore(first) }
        return try SyncEngine.key(between: last.position, open.dropFirst(top.count).first?.position)
    }
}

extension SyncEngine {
    /// Stars or unstars a to-do, and moves it the way StarPlacement says.
    func starPosition(_ task: TaskRecord, starred: Bool) throws -> String? {
        guard !task.completed else { return nil }
        let open = try store.tasks(inList: task.listID)
            .filter { !$0.completed }
            .map { StarPlacement.Item(id: $0.id, position: $0.position, starred: $0.starred) }
        return try StarPlacement.position(for: task.id, starred: starred, open: open)
    }

    /// In a list I've sorted by hand, a new to-do at the top goes there in my own order too
    /// (after the starred ones it begins with), not below everything I've placed.
    func placeNewInPrivateOrder(_ task: TaskRecord) throws {
        guard let pref = try store.preference(forList: task.listID), pref.sort == "manual" else { return }
        let open = try store.sortedTasks(inList: task.listID).filter { !$0.completed && $0.id != task.id }
        let top = task.starred ? [] : open.prefix { $0.starred }
        try reorderTaskPrivately(task.id, top.last.map { .after($0.id) } ?? .top)
    }

    /// In a list I've sorted by hand, starring moves it in my own order too, by the same rule.
    func starInPrivateOrder(_ task: TaskRecord, starred: Bool) throws {
        guard !task.completed, let pref = try store.preference(forList: task.listID), pref.sort == "manual" else { return }
        let open = try store.sortedTasks(inList: task.listID).filter { !$0.completed }
        let others = open.filter { $0.id != task.id }
        // Unstarring one that isn't in the starred group at the top: it stays.
        if !starred, !open.prefix(while: { $0.starred || $0.id == task.id }).contains(where: { $0.id == task.id }) { return }
        let index = starred ? 0 : others.prefix { $0.starred }.count
        if open.firstIndex(where: { $0.id == task.id }) == index { return }
        if index == 0 {
            try reorderTaskPrivately(task.id, .top)
        } else {
            try reorderTaskPrivately(task.id, .after(others[index - 1].id))
        }
    }
}

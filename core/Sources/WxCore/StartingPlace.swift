import Foundation

/// Where a new account starts on a client with a sidebar (the Mac; the web's Wx.StartingPlace):
/// the Inbox when something's in it, else the first other list with to-dos (the Welcome list),
/// else the Inbox. Nil while the Inbox hasn't arrived (the first sync): wait. The same rule
/// as the web (fixtures/starting_place.json).
public enum StartingPlace {
    public struct List: Sendable, Equatable {
        public let id: String
        public let isInbox: Bool
        /// Open to-dos in it.
        public let open: Int
        public init(id: String, isInbox: Bool, open: Int) { self.id = id; self.isInbox = isInbox; self.open = open }
    }

    /// The list to open, from the account's lists in sidebar order.
    public static func forNewAccount(_ lists: [List]) -> String? {
        guard let inbox = lists.first(where: \.isInbox) else { return nil }
        if inbox.open > 0 { return inbox.id }
        return lists.first { !$0.isInbox && $0.open > 0 }?.id ?? inbox.id
    }

    /// Whether that's the last word: some list has to-dos. Until then the first sync may still be
    /// bringing them (a list arrives before what's in it), so a client keeps looking.
    public static func isFinal(_ lists: [List]) -> Bool { lists.contains { $0.open > 0 } }

    /// A store's lists in sidebar order and their open to-dos.
    public static func lists(in store: Store) -> [List] {
        ((try? store.lists()) ?? []).map { list in
            List(id: list.id, isInbox: list.isInbox, open: ((try? store.sortedTasks(inList: list.id)) ?? []).filter { !$0.completed }.count)
        }
    }
}

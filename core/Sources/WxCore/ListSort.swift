import Foundation

/// How a list's to-dos are sorted for one person (`list_preferences.sort`): the shared order,
/// alphabetically, newest first, by due date, or their own order. The server's `Wx.ListSort` has the
/// same rules (fixtures/list_sort.json). A value this version doesn't know shows the shared order.
public enum ListSort {
    public static let values = ["shared", "alpha", "recent", "due", "manual"]

    /// `items` in the shared order. `due`: the earliest date first, no date last, the shared order between
    /// equal dates. `manual`: `manualOrder`'s in that order, then the rest newest first.
    public static func sorted<T>(_ items: [T], sort: String?, manualOrder: [String],
                                 id: (T) -> String, title: (T) -> String, due: (T) -> String?) -> [T] {
        switch sort {
        case "alpha":
            return items.sorted { (title($0).lowercased(), id($0)) < (title($1).lowercased(), id($1)) }
        case "recent":
            return items.sorted { id($0) > id($1) }
        case "due":
            // Swift's sort isn't stable: the shared order breaks ties by its index.
            return items.enumerated().sorted { a, b in
                switch (due(a.element), due(b.element)) {
                case let (x?, y?) where x != y: x < y
                case (_?, nil): true
                case (nil, _?): false
                default: a.offset < b.offset
                }
            }.map(\.element)
        case "manual":
            let rank = Dictionary(manualOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
            let ranked = items.filter { rank[id($0)] != nil }.sorted { rank[id($0)]! < rank[id($1)]! }
            let rest = items.filter { rank[id($0)] == nil }.sorted { id($0) > id($1) }
            return ranked + rest
        default:
            return items
        }
    }
}

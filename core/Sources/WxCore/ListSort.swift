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
            let keys = Dictionary(items.map { (id($0), titleKey(title($0))) }, uniquingKeysWith: { a, _ in a })
            return items.sorted { a, b in
                let (x, y) = (keys[id(a)]!, keys[id(b)]!)
                return x != y ? x.lexicographicallyPrecedes(y) : id(a) < id(b)
            }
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

    /// One run of a title as it sorts: digits by their value, then text (`Wx.ListSort.title_key`).
    public enum TitleRun: Comparable, Sendable {
        /// Digits: how many without leading zeros, those digits, how many with them.
        case number(Int, String, Int)
        case text(String)
    }

    /// A title as it sorts alphabetically: without case, each run of digits by its value
    /// (2 before 10; 7 before 007), digits before letters.
    public static func titleKey(_ title: String) -> [TitleRun] {
        var runs: [TitleRun] = []
        var run = "", digits = false
        func end() {
            guard !run.isEmpty else { return }
            if digits {
                let value = String(run.drop { $0 == "0" })
                runs.append(.number(value.utf8.count, value, run.utf8.count))
            } else {
                runs.append(.text(run))
            }
            run = ""
        }
        for c in title.lowercased().unicodeScalars {
            let digit = ("0"..."9").contains(c)
            if digit != digits { end(); digits = digit }
            run.unicodeScalars.append(c)
        }
        end()
        return runs
    }
}

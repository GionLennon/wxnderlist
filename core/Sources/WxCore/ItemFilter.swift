import Foundation

/// The filter pills above a list. A list whose open items have tags: All, then one per tag
/// ("#home"). Otherwise: All, To-dos, Pages, Links, then one per file type present (PDF, JPG…),
/// only kinds that are there. A list with both (tags, and items of two kinds or more) shows its
/// tags, and its All pill is a menu ("All tags", "All types") that switches to the kinds.
/// `fixtures/item_filters.json`; the web's is `Wx.Web.item_bar`.
public enum ItemFilter: Hashable, Sendable {
    /// All, showing tags if there are any.
    case all
    /// All, showing the kinds (in a list with tags too).
    case allTypes
    case todos, pages, links
    case files(String)
    case tag(String)

    public var id: String {
        switch self {
        case .all: "all"
        case .allTypes: "types"
        case .todos: "todos"
        case .pages: "pages"
        case .links: "links"
        case .files(let ext): "file:\(ext)"
        case .tag(let tag): "tag:\(tag)"
        }
    }

    public init(id: String) {
        switch id {
        case "types": self = .allTypes
        case "todos": self = .todos
        case "pages", "notes": self = .pages  // "notes": what it was called
        case "links": self = .links
        case let s where s.hasPrefix("file:"): self = .files(String(s.dropFirst(5)))
        case let s where s.hasPrefix("tag:"): self = .tag(String(s.dropFirst(4)).lowercased())
        default: self = .all
        }
    }

    /// A pill's words (the All pill's depend on the bar: see `Bar`).
    public var label: String {
        switch self {
        case .all, .allTypes: String(localized: "All")
        case .todos: String(localized: "To-dos")
        case .pages: String(localized: "Pages")
        case .links: String(localized: "Links")
        case .files(let ext): ext
        case .tag(let tag): "#" + tag
        }
    }

    /// The title a new to-do gets with this filter picked: a tag picked adds its "#tag" at the
    /// end, unless the title has it already (in any letters); any other filter leaves it as it
    /// is (fixtures/item_filters.json "adding"; the web's is `Wx.Web.adding_with_filter`).
    public func adding(_ title: String) -> String {
        guard case .tag(let tag) = self, !QuickAdd.hashtags(in: title).contains(tag) else { return title }
        return title.isEmpty ? "#" + tag : title + " #" + tag
    }

    /// A filter of the kinds (not a tag, not All).
    var isType: Bool {
        switch self {
        case .allTypes, .todos, .pages, .links, .files: true
        case .all, .tag: false
        }
    }

    /// The file type an item shows: its first file's extension, upper-cased ("PDF").
    public static func fileType(_ task: TaskRecord, store: Store) -> String? {
        guard task.kind == .file, let file = try? store.files(forTask: task.id).first else { return nil }
        let ext = (file.name as NSString).pathExtension.uppercased()
        return ext.isEmpty ? "FILE" : ext
    }

    /// What the pills need to know of an item.
    public struct Item: Equatable, Sendable {
        public var kind: TaskRecord.Kind
        public var title: String
        public var fileType: String?
        public var completed: Bool

        public init(kind: TaskRecord.Kind, title: String, fileType: String? = nil, completed: Bool = false) {
            self.kind = kind; self.title = title; self.fileType = fileType; self.completed = completed
        }

        public init(_ task: TaskRecord, store: Store) {
            self.init(kind: task.kind, title: task.title, fileType: ItemFilter.fileType(task, store: store), completed: task.completed)
        }

        /// Its tags: the hashtags in its title.
        var tags: [String] { QuickAdd.hashtags(in: title) }
    }

    public func matches(_ item: Item) -> Bool {
        switch self {
        case .all, .allTypes: true
        case .todos: item.kind == .todo
        case .pages: item.kind == .page
        case .links: item.kind == .link
        case .files(let ext): item.fileType == ext
        case .tag(let tag): item.tags.contains(tag)
        }
    }

    public func matches(_ task: TaskRecord, store: Store) -> Bool {
        switch self {
        case .all, .allTypes: true
        case .files: matches(Item(task, store: store))
        default: matches(Item(kind: task.kind, title: task.title))
        }
    }

    public struct Pill: Equatable, Sendable {
        public var filter: ItemFilter
        public var label: String
        public var count: Int
    }

    /// A list's pills, and the one that's on.
    public struct Bar: Equatable, Sendable {
        /// None: nothing to filter (no tags, and every item the same kind).
        public var pills: [Pill]
        /// The pill that's on: the chosen one while it has a pill, otherwise All (a filter whose
        /// pill went away never hides items).
        public var selected: ItemFilter
        /// The All pill is a menu: "All tags" (`.all`) or "All types" (`.allTypes`).
        public var switchable: Bool
        /// Showing tags (not the kinds).
        public var tags: Bool
    }

    /// The pills for a list's items, with counts (All first). Only open items count:
    /// completed ones are tucked away at the bottom.
    public static func bar(for items: [Item], chosen: ItemFilter) -> Bar {
        let open = items.filter { !$0.completed }
        var tagCounts: [String: Int] = [:]
        for item in open { for tag in item.tags { tagCounts[tag, default: 0] += 1 } }
        var types: [Pill] = []
        for (filter, kind) in [(ItemFilter.todos, TaskRecord.Kind.todo), (.pages, .page), (.links, .link)] {
            let n = open.filter { $0.kind == kind }.count
            if n > 0 { types.append(Pill(filter: filter, label: filter.label, count: n)) }
        }
        let fileTypes = open.compactMap(\.fileType)
        for ext in Set(fileTypes).sorted() { types.append(Pill(filter: .files(ext), label: ext, count: fileTypes.filter { $0 == ext }.count)) }
        // Kinds to filter: two or more (only to-dos, say, is nothing to filter).
        let hasTypes = types.count > 1, hasTags = !tagCounts.isEmpty
        let switchable = hasTags && hasTypes
        let showTags = hasTags && !(hasTypes && chosen.isType)
        let pills: [Pill]
        if showTags {
            pills = [Pill(filter: .all, label: switchable ? String(localized: "All tags") : String(localized: "All"), count: open.count)]
                + tagCounts.keys.sorted().map { Pill(filter: .tag($0), label: "#" + $0, count: tagCounts[$0] ?? 0) }
        } else if hasTypes {
            pills = [Pill(filter: switchable ? .allTypes : .all, label: switchable ? String(localized: "All types") : String(localized: "All"), count: open.count)] + types
        } else {
            pills = []
        }
        let selected = pills.contains { $0.filter == chosen } ? chosen : (pills.first?.filter ?? .all)
        return Bar(pills: pills, selected: selected, switchable: switchable, tags: showTags)
    }

    public static func bar(for tasks: [TaskRecord], chosen: ItemFilter, store: Store) -> Bar {
        bar(for: tasks.map { Item($0, store: store) }, chosen: chosen)
    }

    /// Which views have the filter pills: every list (nil) and every smart list but Agents (its
    /// row is its scope switcher) and Completed (the pills count open items, and it has none).
    /// A view with pills still shows the row only when its `bar` has pills.
    public static func filters(smart: Store.SmartList?) -> Bool {
        switch smart {
        case .agents?, .completed?: false
        default: true
        }
    }

    /// The filter that applies (see `Bar.selected`).
    public static func applied(_ chosen: ItemFilter, for tasks: [TaskRecord], store: Store) -> ItemFilter {
        guard chosen != .all else { return .all }
        return bar(for: tasks, chosen: chosen, store: store).selected
    }
}

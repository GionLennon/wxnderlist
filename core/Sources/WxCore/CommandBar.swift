import Foundation

/// The ⌘K command bar (the design's): every action, searchable, acting on the
/// selected item. The list and the matching are here so every client offers the
/// same commands; each client runs a command by its `id`.
public struct Command: Equatable, Sendable, Identifiable {
    public let id: String
    public let label: String
    public let glyph: String
    public let hint: String

    public init(_ id: String, _ label: String, _ glyph: String, _ hint: String = "") {
        self.id = id
        self.label = label
        self.glyph = glyph
        self.hint = hint
    }
}

public enum CommandBar {
    /// What a command can act on, and where you are.
    public struct Context: Sendable {
        public var selected: TaskRecord?
        /// Every list (moves skip the selected item's own).
        public var lists: [ListRecord]
        public var themes: [String]
        public var soundOn: Bool
        public var sidebarHidden: Bool
        /// What's open: "list:<id>" or "smart:<kind>" (nil: nothing yet).
        public var here: String?
        /// A link on the clipboard (its address), offered as "Add link from clipboard".
        public var clipboardURL: String?
        /// The lists opened last, newest first (ids): Go to offers them.
        public var recentLists: [String]
        /// The `appearance` setting ("system", "light", "dark") and the `font` setting ("theme" or a font), as stored.
        public var appearance: String
        public var font: String

        public init(selected: TaskRecord?, lists: [ListRecord], themes: [String] = Theme.all.map(\.name), soundOn: Bool,
                    sidebarHidden: Bool = false, here: String? = nil, clipboardURL: String? = nil, recentLists: [String] = [],
                    appearance: String = "system", font: String = "theme") {
            self.selected = selected
            self.lists = lists
            self.themes = themes
            self.soundOn = soundOn
            self.sidebarHidden = sidebarHidden
            self.here = here
            self.clipboardURL = clipboardURL
            self.recentLists = recentLists
            self.appearance = appearance
            self.font = font
        }

        /// Where something new goes: the open list, else the Inbox (a smart list adds there).
        public var addTo: ListRecord? {
            if let here, here.hasPrefix("list:"), let open = lists.first(where: { "list:" + $0.id == here }) { return open }
            return lists.first(where: \.isInbox)
        }
    }

    /// A list's name in a command ("Inbox" for the Inbox).
    public static func name(_ list: ListRecord) -> String { list.isInbox ? String(localized: "Inbox") : list.title }

    /// The places Go to offers, in order: [id, label, glyph]. `go:inbox` and the smart lists.
    static let places: [(id: String, label: String, glyph: String)] = [
        ("go:inbox", String(localized: "Go to Inbox"), "▥"), ("go:today", String(localized: "Go to Today"), "◷"), ("go:starred", String(localized: "Go to Starred"), "★"),
        ("go:assigned", String(localized: "Go to Assigned to me"), "☺"), ("go:tomorrow", String(localized: "Go to Tomorrow"), "◶"), ("go:all", String(localized: "Go to All"), "▤"),
        ("go:completed", String(localized: "Go to Completed"), "✓"),
    ]

    /// The id of what's open as a place ("go:today", "go:inbox"), to skip it in Go to.
    static func herePlace(_ c: Context) -> String? {
        guard let here = c.here else { return nil }
        if here.hasPrefix("smart:") { return "go:" + here.dropFirst(6) }
        if let inbox = c.lists.first(where: \.isInbox), here == "list:" + inbox.id { return "go:inbox" }
        return nil
    }

    /// The link command: from the clipboard when it holds an address, else "Add link…".
    static func linkCommand(_ c: Context) -> Command {
        if let url = c.clipboardURL, let host = URL(string: url)?.host {
            return Command("add-link-clipboard", String(localized: "Add link from clipboard: \(host.hasPrefix("www.") ? String(host.dropFirst(4)) : host)"), "↗")
        }
        return Command("add-link", String(localized: "Add link…"), "↗")
    }

    /// Every command for this context: all can be typed for. The selected item's
    /// first, then Add, Go to, and the rest (sidebar, shortcuts, sound, themes).
    public static func commands(_ c: Context) -> [Command] {
        var out: [Command] = []
        if let sel = c.selected {
            if sel.kind == .todo { out.append(Command("complete", sel.completed ? String(localized: "Mark “\(sel.title)” not done") : String(localized: "Complete “\(sel.title)”"), "✓", "⌘↩")) }
            out.append(Command("star", sel.starred ? String(localized: "Unstar") : String(localized: "Star"), "★", "S"))
            out.append(Command("drill:due", String(localized: "Due…"), "◷"))
            out.append(Command("drill:move", String(localized: "Move to…"), "→"))
            out.append(Command("delete", String(localized: "Delete"), "⌫", "⌫"))
            out.append(Command("rename", String(localized: "Rename"), "Aa", "↩"))
            out.append(Command("quicklook", "Quick Look", "◎", "Space"))
            out.append(Command("link", String(localized: "Link to another item…"), "∞"))
            if sel.kind != .todo { out.append(Command("totodo", String(localized: "Turn into to-do"), "☐")) }
            if sel.kind == .todo { out.append(Command("indent", String(localized: "Make it a subtask of the item above"), "⇥", "Tab")) }
            out += dueCommands(sel)
            for list in c.lists where list.id != sel.listID {
                out.append(Command("move:\(list.id)", String(localized: "Move to \(name(list))"), "→"))
            }
        }
        out.append(Command("new-todo", String(localized: "New to-do"), "+"))
        out.append(Command("new-page", String(localized: "New page"), "✎"))
        out.append(linkCommand(c))
        out.append(Command("add-file", String(localized: "Add file…"), "▭"))
        out.append(Command("new-list", String(localized: "New list"), "≡"))
        let skip = herePlace(c)
        for p in places where p.id != skip { out.append(Command(p.id, p.label, p.glyph)) }
        out.append(Command("sidebar", c.sidebarHidden ? String(localized: "Show sidebar") : String(localized: "Hide sidebar"), "▤"))
        out.append(Command("help", "Keyboard shortcuts", "?", "?"))
        out.append(Command("sound", c.soundOn ? String(localized: "Turn completion sound off") : String(localized: "Turn completion sound on"), "♪"))
        out.append(Command("drill:theme", String(localized: "Theme…"), "◐"))
        for name in c.themes { out.append(Command("theme:\(name)", String(localized: "Theme: \(name)"), "◐")) }
        // Mode and font, as Settings ▸ Appearance offers them (the current one marked ✓).
        out.append(Command("drill:appearance", String(localized: "Appearance…"), "◑"))
        out += appearances.map { Command("appearance:\($0.value)", String(localized: "Appearance: \($0.label)"), "◑", c.appearance == $0.value ? "✓" : "") }
        out.append(Command("drill:font", String(localized: "Font…"), "Aa"))
        out += fonts.map { Command("font:\($0.value)", String(localized: "Font: \($0.label)"), "Aa", c.font == $0.value ? "✓" : "") }
        return out
    }

    /// The due dates a drill-in and a typed "due" offer.
    static func dueCommands(_ sel: TaskRecord) -> [Command] {
        var out = [Command("due-today", String(localized: "Due today"), "◷"), Command("due-tomorrow", String(localized: "Due tomorrow"), "◷"),
                   Command("due-next-week", String(localized: "Due next week"), "◷"), Command("due-pick", String(localized: "Pick a due date…"), "◷")]
        if sel.dueDate != nil { out.append(Command("due-none", String(localized: "Remove the due date"), "◷")) }
        return out
    }

    /// What ⌘K shows with nothing typed (Recent goes above, from the client):
    /// - an item selected: its main commands (Complete, Star, Due…, Move to…, Delete),
    ///   New to-do and New page, then Go to: the first two places and the last list opened;
    /// - nothing selected: Add (to-do, page, link, file, list), then Go to: three places
    ///   and the two lists opened last.
    /// Go to skips where you are; its lists are list results.
    public static func defaults(_ c: Context) -> [CommandSearch.Result] {
        let all = commands(c)
        let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let item = c.selected == nil ? [] : ["complete", "star", "drill:due", "drill:move", "delete"]
        let add = c.selected == nil ? ["new-todo", "new-page", linkCommand(c).id, "add-file", "new-list"] : ["new-todo", "new-page"]
        let skip = herePlace(c)
        let go = places.map(\.id).prefix(4).filter { $0 != skip }.prefix(c.selected == nil ? 3 : 2)
        var out = (item + add + go).compactMap { byID[$0] }.map(CommandSearch.Result.command)
        let open = c.here.flatMap { $0.hasPrefix("list:") ? String($0.dropFirst(5)) : nil }
        let lists = c.recentLists.compactMap { id in c.lists.first { $0.id == id && !$0.isInbox && $0.id != open } }
        out += lists.prefix(c.selected == nil ? 2 : 1).map { CommandSearch.Result.list(id: $0.id, title: $0.title) }
        return out
    }

    /// A drill-in's choices: "due" (dates), "move" (lists but the item's own), "theme",
    /// "add-to" (lists, for quick add to another list: `addto:<id>`). Labels are short,
    /// the drill-in's title says what they do.
    public static func drill(_ id: String, _ c: Context) -> [Command] {
        switch id {
        case "due":
            guard let sel = c.selected else { return [] }
            let short = ["due-today": String(localized: "Today"), "due-tomorrow": String(localized: "Tomorrow"), "due-next-week": String(localized: "Next week"), "due-pick": String(localized: "Pick a date…"), "due-none": String(localized: "No due date")]
            return dueCommands(sel).map { Command($0.id, short[$0.id] ?? $0.label, $0.glyph) }
        case "move":
            guard let sel = c.selected else { return [] }
            return c.lists.filter { $0.id != sel.listID }.map { Command("move:\($0.id)", name($0), "→") }
        case "theme":
            return c.themes.map { Command("theme:\($0)", $0, "◐") }
        case "add-to":
            return c.lists.map { Command("addto:\($0.id)", name($0), "≡") }
        case "appearance":
            return appearances.map { Command("appearance:\($0.value)", $0.label, "◑", c.appearance == $0.value ? "✓" : "") }
        case "font":
            return fonts.map { Command("font:\($0.value)", $0.label, "Aa", c.font == $0.value ? "✓" : "") }
        default:
            return []
        }
    }

    /// The `appearance` setting's choices.
    public static let appearances: [(value: String, label: String)] = [("system", String(localized: "System")), ("light", String(localized: "Light")), ("dark", String(localized: "Dark"))]
    /// The `font` setting's choices: the theme's, then each font (Theme.Font).
    public static let fonts: [(value: String, label: String)] = [("theme", String(localized: "The theme’s"))] + Theme.Font.allCases.map { ($0.rawValue, $0.label) }

    /// A drill-in's title ("Move to", "Due", "Theme", "Add to").
    public static func drillTitle(_ id: String) -> String {
        switch id {
        case "due": String(localized: "Due")
        case "move": String(localized: "Move to")
        case "theme": String(localized: "Theme")
        case "appearance": String(localized: "Appearance")
        case "font": String(localized: "Font")
        case "add-to": String(localized: "Add to")
        default: id
        }
    }

    /// Every command whose label holds all the words (case-insensitive), `limit` at most.
    /// With no words: all of them (`defaults` is what an empty bar shows).
    public static func matches(_ query: String, in commands: [Command], limit: Int = 8) -> [Command] {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        return Array(commands.filter { command in
            let label = command.label.lowercased()
            return words.allSatisfy { label.contains($0) }
        }.prefix(limit))
    }

    /// The keyboard cheat sheet (?), shared by every client.
    public static let shortcuts: [(what: String, keys: String)] = [
        ("Command bar", "⌘K"), ("Keyboard shortcuts", "?"),
        ("Move the selection", "↑ ↓"), ("Quick Look", "Space"),
        ("Complete a to-do", "⌘↩"), ("Rename", "↩"),
        ("Star", "S"), ("Make it a subtask of the item above", "Tab"),
        ("Delete", "⌫"), ("Close, or deselect", "Esc"),
    ]
}

/// Each command's and item's icon, on the Mac and the iPhone (the web's are `cmd_icon` in app_live.ex).
extension CommandBar {
    /// A command's icon: the SF Symbols the rest of the app uses for the same things (lists and
    /// places as the sidebar draws them).
    public static func symbol(command id: String, done: Bool) -> String {
        if id.hasPrefix("move:") { return "arrow.right" }
        if id.hasPrefix("theme:") { return "paintpalette" }
        if id.hasPrefix("addto:") { return "list.bullet" }
        if id.hasPrefix("font:") || id == "drill:font" { return "textformat" }
        if id == "appearance:light" { return "sun.max" }
        if id == "appearance:dark" { return "moon" }
        if id.hasPrefix("appearance:") || id == "drill:appearance" { return "circle.lefthalf.filled" }
        return switch id {
        case "new-todo": "plus"
        case "add-link": "link.badge.plus"
        case "add-link-clipboard": "doc.on.clipboard"
        case "add-file": "paperclip"
        case "new-list": "list.bullet"
        case "go:inbox": "tray"
        case "go:today": "calendar"
        case "go:starred": "star"
        case "go:assigned": "person"
        case "go:tomorrow": "calendar.day.timeline.right"
        case "go:all": "tray.full"
        case "go:completed": "checkmark.circle"
        case "drill:due", "due-next-week": "calendar"
        case "due-pick": "calendar.badge.plus"
        case "drill:move": "arrow.right"
        case "drill:theme": "paintpalette"
        case "complete": done ? "circle" : "checkmark.circle"
        case "star": "star"
        case "quicklook": "eye"
        case "rename": "character.cursor.ibeam"
        case "due-today", "due-tomorrow": "calendar"
        case "due-none": "calendar.badge.minus"
        case "totodo": "checkmark.square"
        case "link": "link"
        case "indent": "arrow.right.to.line"
        case "delete": "trash"
        case "new-page": "doc.text"
        case "sidebar": "sidebar.left"
        case "help": "keyboard"
        default: "command"
        }
    }

    public static func symbol(item kind: TaskRecord.Kind) -> String {
        switch kind {
        case .todo: "circle"
        case .page: "doc.text"
        case .link: "link"
        case .file: "doc"
        }
    }
}

import Foundation

/// A link to a to-do (Copy Link in a to-do's menus): `wx://task/<id>`. Ids are UUIDv7 and the
/// same on every server, so the link needs nothing else. Reading one accepts that,
/// `wxnderlist://task/<id>` (the widget's), the web's `/app/tasks/<id>` and
/// `/app/lists/<list>?task=<id>`, and a bare id. fixtures/task_links.json; the server's
/// `Wx.TaskLink` reads the same.
public enum TaskLink {
    /// What Copy Link copies.
    public static let scheme = "wx"
    /// Both open the apps: `wx` (what's copied, short) and `wxnderlist` (the widget, older links).
    public static let schemes: Set<String> = ["wx", "wxnderlist"]

    public static func string(for id: String) -> String { "\(scheme)://task/\(id)" }
    public static func url(for id: String) -> URL { URL(string: string(for: id))! }
    /// The web app's page for it, on whichever server.
    public static func webPath(for id: String) -> String { "/app/tasks/\(id)" }

    /// The to-do's id (lowercase) in a link, a web address or a bare id; nil for anything else.
    public static func id(from text: String) -> String? {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // A Markdown autolink: <wx://task/…>.
        if s.hasPrefix("<"), s.hasSuffix(">") { s = String(s.dropFirst().dropLast()) }
        if let id = uuid(s) { return id }
        guard let parts = URLComponents(string: s), let scheme = parts.scheme?.lowercased() else { return nil }
        let path = parts.path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        if schemes.contains(scheme) {
            guard parts.host?.lowercased() == "task", path.count == 1 else { return nil }
            return uuid(path[0])
        }
        guard scheme == "https" || scheme == "http" else { return nil }
        if path.count == 3, path[0] == "app", path[1] == "tasks" { return uuid(path[2]) }
        if path.first == "app", let task = parts.queryItems?.first(where: { $0.name == "task" })?.value { return uuid(task) }
        return nil
    }

    /// What Copy Link puts on the pasteboard as text: one to-do's link alone; several,
    /// a line each, "Title — link".
    public static func text(for tasks: [(id: String, title: String)]) -> String {
        if tasks.count == 1 { return string(for: tasks[0].id) }
        return tasks.map { "\($0.title) — \(string(for: $0.id))" }.joined(separator: "\n")
    }

    /// The to-dos a reference names (wx task, the MCP tools): a link or a whole id names
    /// exactly that to-do; otherwise an id's start or end (4 or more characters) or the
    /// exact title, ignoring case.
    public static func matching(_ query: String, in tasks: [TaskRecord]) -> [TaskRecord] {
        if let id = id(from: query) { return tasks.filter { $0.id.lowercased() == id } }
        let q = query.lowercased()
        return tasks.filter { (query.count >= 4 && ($0.id.hasPrefix(query) || $0.id.hasSuffix(query))) || $0.title.lowercased() == q }
    }

    static func uuid(_ s: String) -> String? {
        guard s.count == 36, UUID(uuidString: s) != nil else { return nil }
        return s.lowercased()
    }
}

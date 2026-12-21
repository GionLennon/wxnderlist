import Foundation

/// A link to a list (Copy Link in a list's menus): `wx://list/<id>`, made and read as a to-do's is
/// (`TaskLink`). It opens the list for someone who's on it; it lets nobody in (an invite link does).
/// fixtures/list_links.json; the server's `Wx.ListLink` reads the same.
public enum ListLink {
    public static func string(for id: String) -> String { "\(TaskLink.scheme)://list/\(id)" }
    public static func url(for id: String) -> URL { URL(string: string(for: id))! }
    /// The web app's page for it, on whichever server.
    public static func webPath(for id: String) -> String { "/app/lists/\(id)" }

    /// The list's id (lowercase) in a link, a web address or a bare id; nil for anything else.
    public static func id(from text: String) -> String? {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("<"), s.hasSuffix(">") { s = String(s.dropFirst().dropLast()) }
        if let id = TaskLink.uuid(s) { return id }
        guard let parts = URLComponents(string: s), let scheme = parts.scheme?.lowercased() else { return nil }
        let path = parts.path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        if TaskLink.schemes.contains(scheme) {
            return parts.host?.lowercased() == "list" && path.count == 1 ? TaskLink.uuid(path[0]) : nil
        }
        guard scheme == "https" || scheme == "http", path.count == 3, path[0] == "app", path[1] == "lists" else { return nil }
        return TaskLink.uuid(path[2])
    }

    /// Is it a list's link, in either of the apps' schemes?
    public static func isListLink(_ url: URL) -> Bool {
        TaskLink.schemes.contains(url.scheme?.lowercased() ?? "") && url.host?.lowercased() == "list"
    }
}

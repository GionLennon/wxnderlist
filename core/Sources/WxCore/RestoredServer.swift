import Foundation
import GRDB

/// Someone's own server that was put back from a backup (docs/self-hosting.md, "If the machine
/// breaks"). It says so when an app connects: `restored` in the join's reply, new after each
/// restore (`Wx.SelfHosted.restored/0`; ours never has one). What this device has can be newer
/// than what the server has, so the app asks before anything is sent or fetched: export it,
/// sign out and in again, or keep going.
public enum RestoredServer {
    public static let title = "This server was restored from a backup"
    public static let message = """
        This device may have changes the server lost. Sign out and in again to match the server. \
        What only this device has is lost then, so export it first if you need it.

        If you keep going, to-dos the server doesn't have go away here too, and others can look different on your other devices.
        """
    public static let exportButton = "Export First…"
    public static let signOutButton = "Sign Out"
    public static let keepGoingButton = "Keep Going"
    /// The exported file's name.
    public static let fileName = "Wxnderlist on this device.md"

    /// Nothing syncs until the person has chosen.
    struct Waiting: LocalizedError {
        var errorDescription: String? { RestoredServer.title }
    }

    static let key = "server_restored"

    /// Whether to ask: the server says it was restored, and this device had synced with it before
    /// that. A device that's just signed in has nothing to lose: it only remembers.
    public static func asks(_ store: Store, restored: String?) throws -> Bool {
        guard let restored, !restored.isEmpty, try store.meta(key) != restored else { return false }
        if try store.read({ db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM roots") }) ?? 0 > 0 { return true }
        try store.setMeta(key, restored)
        return false
    }
}

extension SyncCoordinator {
    /// `ask` runs when the server was restored and this device was here before (RestoredServer),
    /// again on each try to connect until `keepGoing` or signing out. Set it before `start()`.
    public func onRestoredServer(_ ask: @escaping @Sendable (_ restored: String) -> Void) async {
        let store = engine.store
        await transport.beforeSyncing { reply in
            guard let restored = reply["restored"]?.stringValue, try RestoredServer.asks(store, restored: restored) else { return }
            ask(restored)
            throw RestoredServer.Waiting()
        }
    }

    /// Syncs with the restored server as it is, and doesn't ask about this restore again.
    public func keepGoing(afterRestore restored: String) throws {
        try engine.store.setMeta(RestoredServer.key, restored)
        nudgeToWalk()
    }
}

extension Store {
    /// Everything on this device as text people can read (Markdown): each list with its to-dos,
    /// their dates, subtasks, writing, links, files' names and comments.
    public func everythingAsText() throws -> String {
        let names = Dictionary(try fetchAll(UserRecord.self).map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        var lines: [String] = []
        for list in try lists() {
            lines += ["# \(list.title)", ""]
            for task in try sortedTasks(inList: list.id) {
                let more = [task.starred ? "starred" : nil, task.dueDate.map { "due \($0)" }, task.assigneeID.flatMap { names[$0] }.map { "for \($0)" }].compactMap { $0 }
                lines.append((task.kind == .todo ? "- [\(task.completed ? "x" : " ")] " : "- ") + task.title + (more.isEmpty ? "" : " (\(more.joined(separator: ", ")))"))
                for subtask in try subtasks(forTask: task.id) { lines.append("  - [\(subtask.completed ? "x" : " ")] \(subtask.title)") }
                func add(_ text: String) { lines += text.split(separator: "\n", omittingEmptySubsequences: true).map { "  \($0)" } }
                if let page = try page(forTask: task.id) { add(page.plainText) }
                for link in try links(forTask: task.id) { add([link.title, link.url].compactMap { $0 }.joined(separator: ": ")) }
                for file in try files(forTask: task.id) { add("File: \(file.name)") }
                for comment in try comments(forTask: task.id) { add("\(names[comment.authorID] ?? "Someone"): \(comment.text)") }
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }
}

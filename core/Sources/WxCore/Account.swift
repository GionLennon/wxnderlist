import Foundation

extension SyncEngine {
    /// Everything this user can see, from the server, as JSON.
    public func export() async throws -> JSONValue {
        guard !isOffline else { throw EngineError.offline }
        return try await withNetworkLock { try await transport.request("GET", "/export", [:]) }
    }

    /// Step one of deleting the account: the server emails a code. Returns the
    /// address it went to, and the code itself from a development server.
    public func requestAccountDeletion() async throws -> (email: String, devCode: String?) {
        guard !isOffline else { throw EngineError.offline }
        let reply = try await withNetworkLock { try await transport.request("POST", "/users/\(userID)/deletion_code", [:]) }
        return (reply["email"]?.stringValue ?? "", reply["dev_code"]?.stringValue)
    }

    /// Deletes the account on the server, with the code from `requestAccountDeletion()`.
    /// Owned lists and shared folders go to the longest-standing member (editors
    /// first) or are deleted when nobody else is on them. The caller should forget
    /// the local database afterwards.
    public func deleteAccount(code: String) async throws {
        guard !isOffline else { throw EngineError.offline }
        try await withNetworkLock { _ = try await transport.request("DELETE", "/users/\(userID)", ["code": .string(code)]) }
    }

    /// Deletes an account with no email (docs/guests.md), which has nobody to send a code to: the
    /// question was enough, and the server answers with the code itself.
    public func deleteGuestAccount() async throws {
        try await deleteAccount(code: try await requestAccountDeletion().devCode ?? "")
    }
}

extension Store {
    /// A list as plain text, for Copy List as Text: the title, then
    /// one line per to-do (open first, then completed), with its subtasks
    /// indented under it (fixtures/list_as_text.json).
    public func listAsText(_ listID: String, includeCompleted: Bool = false) throws -> String {
        guard let list = try fetch(ListRecord.self, id: listID) else { return "" }
        var lines = [list.title]
        for t in try sortedTasks(inList: listID) where includeCompleted || !t.completed {
            var line = "\(t.completed ? "☑" : "☐") \(t.title)"
            if let due = t.dueDate { line += " (due \(due))" }
            if t.starred { line += " ★" }
            lines.append(line)
            for s in try subtasks(forTask: t.id) { lines.append("    \(s.completed ? "☑" : "☐") \(s.title)") }
        }
        return lines.joined(separator: "\n")
    }
}

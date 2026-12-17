import Foundation

/// What happened to a to-do or list, who did it and when, and going back.
/// History lives on the server (it isn't part of sync), so it needs a connection.
/// `ActivityFeed.items(history:)` draws entries the way the activity draws events.
public struct HistoryEntry: Sendable, Identifiable, Equatable {
    public let id: String
    public let entity: String
    public let entityID: String
    public let action: String
    public let actor: String
    public let text: String
    public let at: String
    public var actorID: String?
    /// "oauth:Claude": what an assistant did as the actor.
    public var via: String?
    public var taskID: String?
    public var listID: String?
    /// What it is by name: a to-do's or subtask's title, a file's name, a comment.
    public var title: String?
    /// What changed, without the to-do's or list's own name ("starred"); older servers send only `text`.
    public var change: String?
    /// Each changed field's new value.
    public var changes: [String: JSONValue] = [:]
    /// The to-do and list it's in, as they are now.
    public var taskTitle: String?
    public var listTitle: String?
    public var taskDone = false
    public var taskComments = 0

    /// An entry as GET /history sends it.
    public init(json e: JSONValue) {
        id = e["id"]?.stringValue ?? ""
        entity = e["entity"]?.stringValue ?? ""
        entityID = e["entity_id"]?.stringValue ?? ""
        action = e["action"]?.stringValue ?? ""
        actor = e["actor"]?.stringValue ?? String(localized: "Someone")
        text = e["text"]?.stringValue ?? ""
        at = e["at"]?.stringValue ?? ""
        actorID = e["actor_id"]?.stringValue
        via = e["via"]?.stringValue
        taskID = e["task_id"]?.stringValue
        listID = e["list_id"]?.stringValue
        title = e["title"]?.stringValue
        change = e["change"]?.stringValue
        for c in e["changes"]?.arrayValue ?? [] {
            if let field = c["field"]?.stringValue { changes[field] = c["to"] ?? .null }
        }
        taskTitle = e["task_title"]?.stringValue
        listTitle = e["list_title"]?.stringValue
        taskDone = e["task_done"]?.boolValue ?? false
        taskComments = e["task_comments"]?.intValue ?? 0
    }

    /// The server's times ("2026-12-11T14:58:00.250000Z", microseconds or none).
    public static func date(_ s: String) -> Date? {
        if let d = try? Date(s, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) { return d }
        return try? Date(s, strategy: Date.ISO8601FormatStyle())
    }

    /// "Ann renamed the to-do from “pack” to “pack bags”".
    public var sentence: String { "\(actor) \(text)" }
    /// Only to-dos, lists, notes and comments can be put back.
    public var restorable: Bool { ["task", "list", "note", "comment"].contains(entity) }
}

extension SyncEngine {
    public func history(task taskID: String) async throws -> [HistoryEntry] {
        try await history(["task_id": .string(taskID)])
    }

    public func history(list listID: String) async throws -> [HistoryEntry] {
        try await history(["list_id": .string(listID)])
    }

    /// History as the server sends it, newest first: each entry also has
    /// actor_id, task_id and changes (field, from, to). `wx mcp`'s activity tool.
    public func historyObjects(task taskID: String) async throws -> [JSONValue] {
        try await historyObjects(["task_id": .string(taskID)])
    }

    public func historyObjects(list listID: String) async throws -> [JSONValue] {
        try await historyObjects(["list_id": .string(listID)])
    }

    private func historyObjects(_ params: JSONValue) async throws -> [JSONValue] {
        guard !isOffline else { throw EngineError.offline }
        return try await withNetworkLock {
            try await transport.request("GET", "/history", params)["history"]?.arrayValue ?? []
        }
    }

    private func history(_ params: JSONValue) async throws -> [HistoryEntry] {
        guard !isOffline else { throw EngineError.offline }
        return try await withNetworkLock {
            let reply = try await transport.request("GET", "/history", params)
            return (reply["history"]?.arrayValue ?? []).map(HistoryEntry.init(json:))
        }
    }

    /// Puts a to-do, list title, note or comment back the way it was in this entry.
    public func restore(_ entry: HistoryEntry) async throws { try await restore(entryID: entry.id) }

    public func restore(entryID: String) async throws {
        guard !isOffline else { throw EngineError.offline }
        try await withNetworkLock { _ = try await transport.request("POST", "/history/\(entryID)/restore", [:]) }
        try await sync()
    }

    /// Puts a whole list back the way it was at a moment (an entry's time).
    public func restoreList(_ listID: String, to moment: String) async throws {
        guard !isOffline else { throw EngineError.offline }
        try await withNetworkLock { _ = try await transport.request("POST", "/lists/\(listID)/restore", ["at": .string(moment)]) }
        try await sync()
    }
}

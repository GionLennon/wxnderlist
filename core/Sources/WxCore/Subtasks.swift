import Foundation
import GRDB

/// A subtask: a title and a checkbox under a to-do, one level deep, ordered by
/// a fractional position. Like notes and comments it copies `list_id` down and
/// syncs as a child of the list. Subtasks don't appear in smart lists, and
/// completing the to-do leaves them as they are. (Checklists in notes are
/// separate: Markdown, not subtasks, and not counted on the row.)
public struct SubtaskRecord: SyncRecord {
    public static let entityType = EntityType.subtask
    public static let databaseTableName = "subtasks"
    public static let editableFields = ["title", "completed", "position"]
    public var id: String
    public var revision: Int
    /// When the server made it and last changed it (its clock, ISO 8601; never edited here).
    /// Nil until the server has answered, and on rows saved before v20.
    public var createdAt: String? = nil
    public var updatedAt: String? = nil
    public var taskID: String
    public var listID: String
    public var title: String
    public var completed: Bool
    public var position: String
    public var createdByID: String?

    public init(id: String, revision: Int, taskID: String, listID: String, title: String, completed: Bool, position: String, createdByID: String?) {
        self.id = id
        self.revision = revision
        self.taskID = taskID
        self.listID = listID
        self.title = title
        self.completed = completed
        self.position = position
        self.createdByID = createdByID
    }

    enum CodingKeys: String, CodingKey {
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case id, revision, title, completed, position
        case taskID = "task_id"
        case listID = "list_id"
        case createdByID = "created_by_id"
    }
}

extension Store {
    static func registerSubtaskMigration(_ migrator: inout DatabaseMigrator) {
        migrator.registerMigration("v9 subtasks") { db in
            try db.create(table: "subtasks") { t in
                t.primaryKey("id", .text)
                t.column("revision", .integer).notNull()
                t.column("task_id", .text).notNull().indexed()
                t.column("list_id", .text).notNull().indexed()
                t.column("title", .text).notNull()
                t.column("completed", .boolean).notNull()
                t.column("position", .text).notNull()
                t.column("created_by_id", .text)
            }
        }
    }

    /// A to-do's subtasks in order (position, then id: bytewise, as everywhere).
    public func subtasks(forTask taskID: String) throws -> [SubtaskRecord] {
        try read { db in
            try SubtaskRecord.fetchAll(db, sql: "SELECT * FROM subtasks WHERE task_id = ? ORDER BY position COLLATE BINARY, id", arguments: [taskID])
        }
    }

    /// Done and total, for the row's "1/4" chip.
    public func subtaskProgress(forTask taskID: String) throws -> (done: Int, total: Int) {
        let all = try subtasks(forTask: taskID)
        return (all.filter(\.completed).count, all.count)
    }
}

extension SyncEngine {
    /// Adds a subtask at the end (or before another one).
    @discardableResult
    public func addSubtask(to taskID: String, title: String, completed: Bool = false, placement: Placement = .bottom, id: String = UUIDv7.generate()) throws -> SubtaskRecord {
        let task = try task(taskID)
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw EngineError.invalid(String(localized: "A subtask needs a title")) }
        let ordered = try store.subtasks(forTask: taskID).map { (id: $0.id, key: $0.position) }
        let position = try Self.key(for: placement, moving: id, among: ordered)
        let subtask = SubtaskRecord(id: id, revision: 0, taskID: task.id, listID: task.listID, title: title, completed: completed, position: position, createdByID: userID)
        try insertNew(subtask)
        return subtask
    }

    public func renameSubtask(_ id: String, title: String) throws {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw EngineError.invalid(String(localized: "A subtask needs a title")) }
        try edit(SubtaskRecord.self, id) { $0.title = title }
    }

    public func setSubtask(_ id: String, completed: Bool) throws {
        try edit(SubtaskRecord.self, id) { $0.completed = completed }
    }

    public func reorderSubtask(_ id: String, _ placement: Placement) throws {
        guard let subtask = try store.fetch(SubtaskRecord.self, id: id) else { throw EngineError.notFound(id) }
        let ordered = try store.subtasks(forTask: subtask.taskID).map { (id: $0.id, key: $0.position) }
        let (position, respaced) = try Self.placing(placement, moving: id, among: ordered)
        for other in respaced { try edit(SubtaskRecord.self, other.id) { $0.position = other.key } }
        try edit(SubtaskRecord.self, id) { $0.position = position }
    }

    public func deleteSubtask(_ id: String) throws {
        try deleteEntity(SubtaskRecord.self, id)
    }

    /// Tab: the to-do becomes the last subtask of the one above it (one level
    /// deep, so a to-do with subtasks of its own can't be nested). Its title and
    /// tick carry over; the to-do itself is deleted (undoable like any delete).
    @discardableResult
    public func nestTask(_ id: String, under parentID: String) throws -> SubtaskRecord {
        let child = try task(id)
        guard id != parentID else { throw EngineError.invalid(String(localized: "A to-do can't be its own subtask")) }
        guard try store.subtasks(forTask: id).isEmpty else { throw EngineError.invalid(String(localized: "A to-do with subtasks can't become a subtask")) }
        let subtask = try addSubtaskOnPage(to: parentID, title: child.title, completed: child.completed)
        try deleteTask(id)
        return subtask
    }

    /// Shift-Tab: a subtask becomes a to-do right below its parent.
    @discardableResult
    public func promoteSubtask(_ id: String) throws -> TaskRecord {
        guard let subtask = try store.fetch(SubtaskRecord.self, id: id) else { throw EngineError.notFound(id) }
        let task = try createTask(listID: subtask.listID, title: subtask.title)
        try reorderTask(task.id, .after(subtask.taskID))
        if subtask.completed { try completeTask(task.id) }
        try deleteSubtask(id)
        return try self.task(task.id)
    }
}

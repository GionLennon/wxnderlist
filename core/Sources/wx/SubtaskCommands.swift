import ArgumentParser
import Foundation
import WxCore

/// `wx subtask`: subtasks under a to-do (one level deep). A subtask is named by
/// its number in the to-do (1, 2, …), its title, or its id (or an id prefix).
struct SubtaskCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "subtask", abstract: "Add, tick, edit, rename, move or remove a to-do's subtasks; nest a to-do under another (Tab) or promote a subtask back.",
        subcommands: [AddSubtask.self, CheckSubtask.self, EditSubtask.self, RenameSubtask.self, MoveSubtask.self, RemoveSubtask.self, NestTask.self, PromoteSubtask.self],
        defaultSubcommand: AddSubtask.self)

    struct AddSubtask: AsyncParsableCommand {
        static let configuration = CommandConfiguration(commandName: "add", abstract: "Add a subtask at the end.")
        @OptionGroup var common: Common
        @Argument var task: String
        @Argument var title: String
        func run() async throws {
            try await withSession(common) { s in
                try await s.sync(common)
                let added = try await s.engine.addSubtaskOnPage(to: try s.task(task).id, title: title)
                await s.syncSaved(common)
                if common.json { return printJSON(.object(try s.subtaskJSON(added))) }
                print("Added \(added.title)  \(short(added.id))")
            }
        }
    }

    struct CheckSubtask: AsyncParsableCommand {
        static let configuration = CommandConfiguration(commandName: "check", abstract: "Tick a subtask (or --undo).")
        @OptionGroup var common: Common
        @Argument var task: String
        @Argument var subtask: String
        @Flag var undo = false
        func run() async throws {
            try await withSession(common) { s in
                try await s.sync(common)
                try await s.engine.setSubtask(try s.subtask(subtask, of: task).id, completed: !undo)
                try await s.sync(common)
            }
        }
    }

    struct EditSubtask: AsyncParsableCommand {
        static let configuration = CommandConfiguration(commandName: "edit", abstract: "Change a subtask's title, tick it (--done) or untick it (--undone).")
        @OptionGroup var common: Common
        @Argument var task: String
        @Argument var subtask: String
        @Option(parsing: .unconditional, help: "A new title.") var title: String?
        @Flag(help: "Tick it.") var done = false
        @Flag(help: "Untick it.") var undone = false
        func validate() throws {
            if done && undone { throw ValidationError("--done or --undone, not both") }
            if title == nil && !done && !undone { throw ValidationError("Nothing to change: give --title, --done or --undone") }
        }
        func run() async throws {
            try await withSession(common) { s in
                try await s.sync(common)
                let id = try s.subtask(subtask, of: task).id
                if let title { try await s.engine.renameSubtask(id, title: title) }
                if done || undone { try await s.engine.setSubtask(id, completed: done) }
                try await s.sync(common)
            }
        }
    }

    struct RenameSubtask: AsyncParsableCommand {
        static let configuration = CommandConfiguration(commandName: "rename", abstract: "Rename a subtask.")
        @OptionGroup var common: Common
        @Argument var task: String
        @Argument var subtask: String
        @Argument var title: String
        func run() async throws {
            try await withSession(common) { s in
                try await s.sync(common)
                try await s.engine.renameSubtask(try s.subtask(subtask, of: task).id, title: title)
                try await s.sync(common)
            }
        }
    }

    struct MoveSubtask: AsyncParsableCommand {
        static let configuration = CommandConfiguration(commandName: "move", abstract: "Move a subtask before another, or to the top or bottom.")
        @OptionGroup var common: Common
        @Argument var task: String
        @Argument var subtask: String
        @Option(help: "The subtask to move it before.") var before: String?
        @Flag var top = false
        func run() async throws {
            try await withSession(common) { s in
                try await s.sync(common)
                let placement: SyncEngine.Placement = try before.map { .before(try s.subtask($0, of: task).id) } ?? (top ? .top : .bottom)
                try await s.engine.reorderSubtask(try s.subtask(subtask, of: task).id, placement)
                try await s.sync(common)
            }
        }
    }

    struct RemoveSubtask: AsyncParsableCommand {
        static let configuration = CommandConfiguration(commandName: "rm", abstract: "Delete a subtask.")
        @OptionGroup var common: Common
        @Argument var task: String
        @Argument var subtask: String
        func run() async throws {
            try await withSession(common) { s in
                try await s.sync(common)
                try await s.engine.deleteSubtask(try s.subtask(subtask, of: task).id)
                try await s.sync(common)
            }
        }
    }

    struct NestTask: AsyncParsableCommand {
        static let configuration = CommandConfiguration(commandName: "nest", abstract: "Make a to-do a subtask of another (Tab in the apps).")
        @OptionGroup var common: Common
        @Argument var task: String
        @Option(help: "The to-do it goes under.") var under: String
        func run() async throws {
            try await withSession(common) { s in
                try await s.sync(common)
                try await s.engine.nestTask(try s.task(task).id, under: try s.task(under).id)
                try await s.sync(common)
            }
        }
    }

    struct PromoteSubtask: AsyncParsableCommand {
        static let configuration = CommandConfiguration(commandName: "promote", abstract: "Make a subtask a to-do again, below its parent (Shift-Tab).")
        @OptionGroup var common: Common
        @Argument var task: String
        @Argument var subtask: String
        func run() async throws {
            try await withSession(common) { s in
                try await s.sync(common)
                let promoted = try await s.engine.promoteSubtask(try s.subtask(subtask, of: task).id)
                print("\(promoted.title)  \(short(promoted.id))")
                try await s.sync(common)
            }
        }
    }
}

extension Session {
    /// A subtask of a to-do by number (1-based), title, or id prefix.
    func subtask(_ ref: String, of taskRef: String) throws -> SubtaskRecord {
        let all = try store.subtasks(forTask: try task(taskRef).id)
        if let n = Int(ref), n >= 1, n <= all.count { return all[n - 1] }
        if let s = all.first(where: { $0.title.caseInsensitiveCompare(ref) == .orderedSame }) { return s }
        // The 8 characters `wx task` shows are the end of the id (matchesID: either end).
        let byID = all.filter { matchesID($0.id, ref) }
        if byID.count == 1 { return byID[0] }
        throw ValidationError("No subtask matching \"\(ref)\"")
    }
}

extension Session {
    /// A subtask as `--json` prints it: id, short_id, title, completed and its number in the to-do.
    func subtaskJSON(_ st: SubtaskRecord) throws -> [String: JSONValue] {
        let number = (try store.subtasks(forTask: st.taskID).firstIndex { $0.id == st.id }).map { $0 + 1 }
        return ["id": .string(st.id), "short_id": .string(short(st.id)), "title": .string(st.title),
                "completed": .bool(st.completed), "number": number.map { .number(Double($0)) } ?? .null]
    }
}

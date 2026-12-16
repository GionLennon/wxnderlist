import ArgumentParser
import Foundation
import WxCore

struct Search: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Search to-dos, pages, subtasks and comments on this device.")
    @OptionGroup var common: Common
    @Argument var query: [String]
    func run() async throws {
        try await withSession(common) { s in
            try await s.sync(common)
            let titles = Dictionary(uniqueKeysWithValues: try s.store.fetchAll(ListRecord.self).map { ($0.id, $0.title) })
            let hits = try s.store.search(query.joined(separator: " "))
            if hits.isEmpty { return print("Nothing found.") }
            for hit in hits {
                let t = hit.task
                let where_ = hit.kind == "task" ? "" : "  — \(hit.kind): \(hit.snippet.replacingOccurrences(of: "\n", with: " "))"
                print("\(t.completed ? "[x]" : "[ ]") \(short(t.id))  \(t.title)  (\(titles[t.listID] ?? "?"))\(where_)")
            }
        }
    }
}

struct Tag: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "To-dos with a #tag, or every tag in use when none is given; add or remove one on a to-do.",
        subcommands: [TagList.self, TagAdd.self, TagRemove.self], defaultSubcommand: TagList.self)
}

/// `wx tag add <to-do> <tag>`: the tag goes at the end of its title (tags live in the text).
struct TagAdd: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "add", abstract: "Add a #tag to a to-do (at the end of its title).")
    @OptionGroup var common: Common
    @Argument var task: String
    @Argument var tag: String
    func run() async throws {
        try await withSession(common) { s in
            try await s.sync(common)
            let t = try s.task(task)
            let title = QuickAdd.adding(tag: tag, to: t.title)
            if title != t.title { try await s.engine.updateTask(t.id) { $0.title = title } }
            try await s.sync(common)
            print("\(short(t.id))  \(title)")
        }
    }
}

/// `wx tag rm <to-do> <tag>`: the tag comes out of its title, wherever it is.
struct TagRemove: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "rm", abstract: "Remove a #tag from a to-do's title.", aliases: ["remove"])
    @OptionGroup var common: Common
    @Argument var task: String
    @Argument var tag: String
    func run() async throws {
        try await withSession(common) { s in
            try await s.sync(common)
            let t = try s.task(task)
            let title = QuickAdd.removing(tag: tag, from: t.title)
            if title != t.title { try await s.engine.updateTask(t.id) { $0.title = title } }
            try await s.sync(common)
            print("\(short(t.id))  \(title)")
        }
    }
}

struct TagList: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "list", abstract: "To-dos with a #tag, or every tag in use when none is given.")
    @OptionGroup var common: Common
    @Argument var tag: String?
    func run() async throws {
        try await withSession(common) { s in
            try await s.sync(common)
            guard let tag else {
                for t in try s.store.tags() { print("#\(t)") }
                return
            }
            let titles = Dictionary(uniqueKeysWithValues: try s.store.fetchAll(ListRecord.self).map { ($0.id, $0.title) })
            for t in try s.store.tagged(tag) {
                print("\(t.completed ? "[x]" : "[ ]") \(short(t.id))  \(t.title)  (\(titles[t.listID] ?? "?"))")
            }
        }
    }
}

import ArgumentParser
import Foundation
import WxCore

/// --before / --after / --top / --bottom, shared by the ordering commands.
struct PlacementOptions: ParsableArguments {
    @Option(help: "Put it just before this one.") var before: String?
    @Option(help: "Put it just after this one.") var after: String?
    @Flag var top = false
    @Flag var bottom = false

    func placement(resolve: (String) throws -> String) throws -> SyncEngine.Placement {
        switch (before, after, top, bottom) {
        case (let b?, nil, false, false): return .before(try resolve(b))
        case (nil, let a?, false, false): return .after(try resolve(a))
        case (nil, nil, true, false): return .top
        case (nil, nil, false, true): return .bottom
        default: throw CLIError("Give exactly one of --before, --after, --top, --bottom")
        }
    }
}

struct Reorder: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Move a to-do within its list. Changes the shared order, or your private order if you've sorted the list manually.")
    @OptionGroup var common: Common
    @Argument var task: String
    @OptionGroup var placement: PlacementOptions

    func run() async throws {
        try await withSession(common) { s in
            try await s.sync(common)
            let task = try s.task(self.task)
            let where_ = try placement.placement { try s.task($0).id }
            switch try s.store.preference(forList: task.listID)?.sort ?? "shared" {
            case "shared": try await s.engine.reorderTask(task.id, where_)
            case "manual": try await s.engine.reorderTaskPrivately(task.id, where_)
            case let other:
                throw CLIError("This list is sorted \(["alpha": "alphabetically", "recent": "newest first", "due": "by due date"][other] ?? other). Use `wx sort` to switch to shared or manual first.")
            }
            try await s.sync(common)
        }
    }
}

struct Sort: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Choose how you see a list: shared (everyone's order), alpha, recent (newest first), due (by due date, no date last) or manual (your own order). Only you see it.")
    @OptionGroup var common: Common
    @Argument var list: String
    @Argument(help: "shared, alpha, recent, due or manual") var sort: String

    func run() async throws {
        guard ListSort.values.contains(sort) else { throw CLIError("Sort must be shared, alpha, recent, due or manual") }
        try await withSession(common) { s in
            try await s.sync(common)
            try await s.engine.setSort(listID: try s.list(list).id, sort)
            try await s.sync(common)
        }
    }
}

struct Order: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Move a list or folder in your sidebar.")
    @OptionGroup var common: Common
    @Argument(help: "A list or folder.") var item: String
    @OptionGroup var placement: PlacementOptions

    func run() async throws {
        try await withSession(common) { s in
            try await s.sync(common)
            func ref(_ query: String) throws -> SyncEngine.SidebarItemRef {
                if let folder = try? s.folder(query) {
                    switch folder {
                    case .privateFolder(let f): return .privateFolder(f.id)
                    case .sharedFolder(let f): return .sharedFolder(f.id)
                    }
                }
                return .list(try s.list(query).id)
            }
            let where_ = try placement.placement { try ref($0).id }
            try await s.engine.moveInSidebar(try ref(item), where_)
            try await s.sync(common)
        }
    }
}

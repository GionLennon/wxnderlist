import ArgumentParser
import Foundation
import WxCore

/// Imports from Todoist (project CSVs), TickTick (backup CSV) or Things (URL-scheme JSON).
struct ImportCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "import", abstract: "Import from todoist (CSV per project), ticktick (backup CSV) or things (JSON).")
    @OptionGroup var common: Common
    @Argument(help: "todoist, ticktick or things.") var source: String
    @Argument(help: "The exported file(s).") var files: [String]

    func run() async throws {
        guard ["todoist", "ticktick", "things"].contains(source) else { throw CLIError("Import from todoist, ticktick or things (wunderlist: wx import-wunderlist).") }
        let contents = try files.map { path in (name: URL(fileURLWithPath: path).lastPathComponent, content: try String(contentsOfFile: path, encoding: .utf8)) }
        try await withSession(common) { s in
            let (lists, tasks) = try await s.engine.importFrom(source, files: contents)
            print("Imported \(lists) list\(lists == 1 ? "" : "s") and \(tasks) to-do\(tasks == 1 ? "" : "s").")
        }
    }
}

/// Brings in a Wunderlist backup (the JSON from Wunderlist's "Create backup").
struct ImportWunderlist: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "import-wunderlist", abstract: "Import a Wunderlist backup (JSON): lists, to-dos, notes (as their pages' writing), subtasks, reminders.")
    @OptionGroup var common: Common
    @Argument(help: "The backup file.") var file: String

    func run() async throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: file))
        try await withSession(common) { s in
            let (lists, tasks) = try await s.engine.importWunderlist(data)
            print("Imported \(lists) list\(lists == 1 ? "" : "s") and \(tasks) to-do\(tasks == 1 ? "" : "s").")
        }
    }
}

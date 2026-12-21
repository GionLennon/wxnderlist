import ArgumentParser
import Foundation
import WxCore

extension Session {
    /// Resolves every query before anything changes, so a typo changes nothing.
    func tasks(_ queries: [String]) throws -> [String] {
        guard !queries.isEmpty else { throw CLIError("Name at least one to-do") }
        return try queries.map { try task($0).id }
    }
}

struct Undo: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Bring back the last deleted to-do.")
    @OptionGroup var common: Common
    func run() async throws {
        try await withSession(common) { s in
            try await s.sync(common)
            guard let task = try await s.engine.undoDelete() else { return print("Nothing to undo.") }
            try await s.sync(common)
            print("Restored \(short(task.id))  \(task.title)")
        }
    }
}

struct Copy: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Print a list as plain text (--clipboard copies it).")
    @OptionGroup var common: Common
    @Argument var list: String
    @Flag(help: "Include completed to-dos.") var completed = false
    @Flag(help: "Copy to the clipboard instead of printing.") var clipboard = false
    func run() async throws {
        try await withSession(common) { s in
            try await s.sync(common)
            let text = try s.store.listAsText(try s.list(list).id, includeCompleted: completed)
            guard clipboard else { return print(text) }
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/pbcopy")
            let pipe = Pipe()
            process.standardInput = pipe
            try process.run()
            pipe.fileHandleForWriting.write(Data(text.utf8))
            try pipe.fileHandleForWriting.close()
            process.waitUntilExit()
            print("Copied \(text.split(separator: "\n").count - 1) to-dos.")
        }
    }
}

struct Export: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Export everything you can see as JSON (from the server).")
    @OptionGroup var common: Common
    @Option(help: "Write to this file instead of printing.") var to: String?
    func run() async throws {
        try await withSession(common) { s in
            let export = try await s.engine.export()
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(export)
            if let to {
                try data.write(to: URL(fileURLWithPath: to))
                let count = { (key: String) in export[key]?.arrayValue?.count ?? 0 }
                print("Exported \(count("lists")) lists, \(count("tasks")) to-dos, \(count("notes")) notes, \(count("comments")) comments to \(to)")
            } else {
                print(String(decoding: data, as: UTF8.self))
            }
        }
    }
}

struct AccountCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "account", abstract: "Manage your account.", subcommands: [DeleteAccount.self])

    struct DeleteAccount: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "delete",
            abstract: "Delete your account. Lists you share go to the longest-standing member; the rest are deleted.")
        @OptionGroup var common: Common
        @Option(help: "The code emailed to you (run without it first to get one).") var code: String?
        func run() async throws {
            guard let code else {
                try await withSession(common) { s in
                    let sent = try await s.engine.requestAccountDeletion()
                    print("This deletes your account for good (consider `wx export --to backup.json` first).")
                    if let code = sent.devCode, try s.store.me()?.isGuest == true {
                        return print("To delete the account, run: wx account delete --code \(code)")
                    }
                    print("We emailed a code to \(sent.email). To delete the account, run: wx account delete --code <code>")
                    if let dev = sent.devCode { print("Development server: the code is \(dev).") }
                }
                return
            }
            try await withSession(common) { s in
                try await s.engine.deleteAccount(code: code)
                print("Deleted the account for \(s.profile.email).")
            }
            // Forget this device's copy too.
            try? FileManager.default.removeItem(at: Profile.directory(common.profile))
        }
    }
}

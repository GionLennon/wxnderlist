import ArgumentParser
import Foundation
import WxCore

/// Signed-in devices: list them, sign one out.
struct DevicesCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "devices", abstract: "Your signed-in devices; sign one out with: wx devices revoke <id>.",
                                                    subcommands: [List.self, Revoke.self], defaultSubcommand: List.self)

    struct List: AsyncParsableCommand {
        static let configuration = CommandConfiguration(commandName: "list", abstract: "Show the devices you're signed in on.")
        @OptionGroup var common: Common
        func run() async throws {
            try await withSession(common) { s in
                for d in try await s.engine.devices() {
                    print("\(short(d.id))  \(d.name)  \(d.lastUsedAt.map { "last used \($0.shortTimestamp)" } ?? "signed in \(d.createdAt?.shortTimestamp ?? "")")")
                }
                print("Devices unused for 90 days are signed out automatically.")
            }
        }
    }

    struct Revoke: AsyncParsableCommand {
        static let configuration = CommandConfiguration(commandName: "revoke", abstract: "Sign a device out.")
        @OptionGroup var common: Common
        @Argument var id: String
        func run() async throws {
            try await withSession(common) { s in
                guard let d = try await s.engine.devices().first(where: { $0.id == id || $0.id.hasSuffix(id) || $0.name == id }) else {
                    throw CLIError("No device matching \(id)")
                }
                try await s.engine.revokeDevice(d.id)
                print("Signed out \(d.name).")
            }
        }
    }
}

/// The security log: sign-ins, devices, secret URLs, agents, exports.
struct SecurityCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "security", abstract: "What happened to your account: sign-ins, devices, secret URLs, agents, exports.")
    @OptionGroup var common: Common
    func run() async throws {
        try await withSession(common) { s in
            for e in try await s.engine.securityEvents() { print("\(e.createdAt.shortTimestamp)  \(e.text)") }
        }
    }
}

/// History: who changed what, and going back.
struct HistoryCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "history", abstract: "What happened to a to-do (or a list with --list): who, what, when.")
    @OptionGroup var common: Common
    @Argument(help: "A to-do (id or title).") var task: String?
    @Option(help: "A list instead.") var list: String?

    func run() async throws {
        try await withSession(common) { s in
            try await s.sync(common)
            let entries: [HistoryEntry]
            if let list { entries = try await s.engine.history(list: try s.list(list).id) }
            else if let task { entries = try await s.engine.history(task: try s.task(task).id) }
            else { throw CLIError("Give a to-do, or --list <list>.") }
            for e in entries { print("\(short(e.id))  \(e.at.shortTimestamp)  \(e.sentence)") }
            if entries.count > 1 { print("Go back: wx restore <id> (one change), or wx list restore <list> --to <id> (the whole list).") }
        }
    }
}

struct RestoreCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "restore", abstract: "Put a to-do, list title, note or comment back the way it was after a history entry.")
    @OptionGroup var common: Common
    @Argument(help: "A history entry id (from wx history).") var entry: String
    @Option(help: "The to-do or list the entry belongs to (to find it by a short id).") var task: String?

    func run() async throws {
        try await withSession(common) { s in
            try await s.sync(common)
            var pool: [HistoryEntry] = []
            if let task { pool = try await s.engine.history(task: try s.task(task).id) }
            let id = pool.first { $0.id == entry || $0.id.hasSuffix(entry) }?.id ?? entry
            try await s.engine.restore(entryID: id)
            print("Restored.")
        }
    }
}

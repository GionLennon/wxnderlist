import Foundation

/// Bringing lists in from another app, or restoring a Wxnderlist backup: the
/// same choices, words and results on the Mac, the iPhone and the web
/// (Settings ▸ Import). The server reads the files (`/import/:source`,
/// `/backup`); the apps only pick them and send them.
public struct ImportSource: Sendable, Identifiable, Equatable {
    public let id: String
    public let title: String
    /// What the file picker allows.
    public let fileExtensions: [String]
    /// Todoist exports one CSV per project: pick them all at once.
    public let multiple: Bool

    public static let all: [ImportSource] = [
        ImportSource(id: "wxnderlist", title: String(localized: "Wxnderlist backup (.wxbackup)"), fileExtensions: [Backup.fileExtension, "zip"], multiple: false),
        ImportSource(id: "todoist", title: String(localized: "Todoist (CSV, one per project)"), fileExtensions: ["csv"], multiple: true),
        ImportSource(id: "ticktick", title: String(localized: "TickTick backup (CSV)"), fileExtensions: ["csv"], multiple: false),
        ImportSource(id: "things", title: String(localized: "Things (JSON)"), fileExtensions: ["json"], multiple: false),
        ImportSource(id: "wunderlist", title: String(localized: "Wunderlist backup (JSON)"), fileExtensions: ["json"], multiple: false),
    ]

    /// What every client says about importing.
    public static let explanation = String(localized: "Notes (on the to-do's page), subtasks, dates, repeats and upcoming reminders come along where the app exports them. Importing twice makes two copies.")
}

/// What an import brought in, in the same words on every client.
public enum ImportResult: Equatable, Sendable {
    case imported(lists: Int, tasks: Int)
    case restored(Backup.Restored)

    public var summary: String {
        switch self {
        case .imported(let lists, let tasks):
            let l = lists == 1 ? String(localized: "1 list") : String(localized: "\(lists) lists")
            let t = tasks == 1 ? String(localized: "1 to-do") : String(localized: "\(tasks) to-dos")
            return String(localized: "Imported \(l) and \(t).")
        case .restored(let counts):
            return counts.summary
        }
    }
}

extension SyncEngine {
    /// Sends the picked files to the server as `source`, then syncs so what
    /// came in shows. A backup streams from disk (it can be gigabytes), so it
    /// goes over HTTP to `server` with the device's `token`; the others are
    /// read into memory and sent like any request.
    public func importFiles(_ source: ImportSource, _ files: [URL], server: URL, token: String) async throws -> ImportResult {
        guard !isOffline else { throw EngineError.offline }
        guard let first = files.first else { throw EngineError.invalid(String(localized: "Choose the exported file first.")) }
        switch source.id {
        case "wxnderlist":
            let counts = try await Backup.restore(server: server, token: token, from: first)
            try await sync()
            return .restored(counts)
        case "wunderlist":
            let result = try await importWunderlist(try Data(contentsOf: first))
            return .imported(lists: result.lists, tasks: result.tasks)
        default:
            let contents = try files.map { (name: $0.lastPathComponent, content: try String(contentsOf: $0, encoding: .utf8)) }
            let result = try await importFrom(source.id, files: contents)
            return .imported(lists: result.lists, tasks: result.tasks)
        }
    }
}

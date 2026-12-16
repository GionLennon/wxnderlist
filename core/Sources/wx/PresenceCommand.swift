import ArgumentParser
import Foundation
import WxCore

/// `wx presence`: have a list (and maybe an item) open from this device for a
/// while, showing who else is there. For trying presence, and for tests.
struct PresenceCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "presence", abstract: "Keep a list open for a while (shown to others as here), printing who else is.")
    @OptionGroup var common: Common
    @Argument var list: String
    @Option(help: "An item to have open.") var open: String?
    @Option(help: "How long to stay.") var seconds: Double = 10

    func run() async throws {
        try await withSession(common) { s in
            try await s.sync(common)
            let listID = try s.list(list).id
            let taskID = try open.map { try s.task($0).id }
            let presence = ListPresence(transport: s.transport, me: s.profile.userID) { people in
                print("here: " + (people.isEmpty ? "nobody else" : people.map { "\($0.userID.prefix(8))\($0.open.map { " (open \($0.prefix(8)))" } ?? "")" }.joined(separator: ", ")))
            }
            await presence.open(listID: listID, taskID: taskID)
            try await Task.sleep(for: .seconds(seconds))
            await presence.open(listID: nil, taskID: nil)
        }
    }
}

import ArgumentParser
import Foundation
import WxCore

/// `wx link`: a list's or shared folder's invite link (owners and admins). `wx join`: join with one.
struct InviteLinkCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "link", abstract: "Show, make, change or turn off the invite link of a list (or --folder).")
    @OptionGroup var common: Common
    @Argument(help: "A list, or a shared folder (title or id) with --folder.") var target: String
    @Flag(help: "The target is a shared folder.") var folder = false
    @Flag(help: "Make a new link (the old one stops working).") var new = false
    @Option(help: "editor, commenter or viewer (a link never makes admins).") var role: String?
    @Flag(help: "Turn the link off.") var off = false

    func run() async throws {
        try await withSession(common) { s in
            try await s.sync(common)
            let t: InviteTarget
            if folder {
                guard case .sharedFolder(let f) = try s.folder(target) else {
                    throw CLIError("\(target) is a private folder; share it first (`wx folder share`)")
                }
                t = .folder(f.id)
            } else {
                t = .list(try s.list(target).id)
            }
            var link = try await s.engine.inviteLink(t)
            if off, let l = link {
                try await s.engine.turnOffInviteLink(l.id)
                return print("Turned off.")
            }
            if new || link == nil { link = try await s.engine.makeInviteLink(t, role: role ?? link?.role ?? "editor") }
            else if let role, let l = link, l.role != role { link = try await s.engine.setInviteLinkRole(l.id, role: role) }
            if let link { print("\(link.url)  (joins as \(link.role))") }
        }
    }
}

struct JoinCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "join", abstract: "Join a list or shared folder with an invite link.")
    @OptionGroup var common: Common
    @Argument var link: String

    func run() async throws {
        try await withSession(common) { s in
            let target = try await s.engine.join(inviteLink: link)
            switch target {
            case .list(let id): print("Joined \(((try? s.store.fetch(ListRecord.self, id: id)) ?? nil)?.title ?? id)")
            case .folder(let id): print("Joined \(((try? s.store.fetch(SharedFolderRecord.self, id: id)) ?? nil)?.title ?? id)")
            }
        }
    }
}

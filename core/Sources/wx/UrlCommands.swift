import ArgumentParser
import Foundation
import WxCore

/// A to-do's links (web pages, emails): `wx url add`, `wx url ls`, `wx url rm`.
/// (`wx link` is invite links; `wx item link` links two items.)
struct UrlCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "url", abstract: "A to-do's links: web pages, emails (message://…) or any address.",
        subcommands: [AddUrl.self, ListUrls.self, RemoveUrl.self], defaultSubcommand: ListUrls.self)

    struct AddUrl: AsyncParsableCommand {
        static let configuration = CommandConfiguration(commandName: "add", abstract: "Add a link at the end (the page fills in its title and description).")
        @OptionGroup var common: Common
        @Argument var task: String
        @Argument(help: "https://…, message://…, mailto:… (a bare example.com gets https://)") var url: String
        @Option(help: "What to call it (default: the page's title).") var title: String?
        func run() async throws {
            try await withSession(common) { s in
                try await s.sync(common)
                var address = url.trimmingCharacters(in: .whitespaces)
                if !LinkRecord.isAddress(address), address.contains("."), !address.contains(" ") { address = "https://" + address }
                let link = try await s.engine.addLink(to: try s.task(task).id, url: address, title: title)
                await s.engine.describeFromPage(link.id)
                let added = (try s.store.fetch(LinkRecord.self, id: link.id)) ?? link
                print("Added \(added.label)  \(short(added.id))")
                try await s.sync(common)
            }
        }
    }

    struct ListUrls: AsyncParsableCommand {
        static let configuration = CommandConfiguration(commandName: "ls", abstract: "List a to-do's links.")
        @OptionGroup var common: Common
        @Argument var task: String
        func run() async throws {
            try await withSession(common) { s in
                try await s.sync(common)
                let links = try s.store.links(forTask: try s.task(task).id)
                if common.json { return printJSON(.array(try links.map { .object(try $0.json()) })) }
                if links.isEmpty { return print("No links.") }
                for l in links { print("\(short(l.id))  \(l.label)  \(l.url)") }
            }
        }
    }

    struct RemoveUrl: AsyncParsableCommand {
        static let configuration = CommandConfiguration(commandName: "rm", abstract: "Remove a link (by id, title or address).")
        @OptionGroup var common: Common
        @Argument var task: String
        @Argument var link: String
        func run() async throws {
            try await withSession(common) { s in
                try await s.sync(common)
                let links = try s.store.links(forTask: try s.task(task).id)
                let matches = links.filter { $0.id.hasPrefix(link) || $0.id.hasSuffix(link) || $0.label.caseInsensitiveCompare(link) == .orderedSame || $0.url == link }
                guard let found = matches.first else { throw CLIError("No link \"\(link)\" on that to-do") }
                guard matches.count == 1 else { throw CLIError("\"\(link)\" matches several links; use its id") }
                try await s.engine.deleteLink(found.id)
                print("Removed \(found.label)")
                try await s.sync(common)
            }
        }
    }
}

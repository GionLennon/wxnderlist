import ArgumentParser
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import WxCore

/// Agents as list members.
///
///   wx agent create "Helper"              makes an agent you own and saves a profile for it ("helper")
///   wx agent invite helper Groceries      adds it to a list (it joins right away)
struct AgentCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "agent", abstract: "AI members of your lists: create, invite, and the rest.",
        subcommands: [Create.self, List.self, Rename.self, NewURL.self, Pickup.self, Invite.self, Token.self, Delete.self, ClaudeAgent.self, AgentWorkQueue.self])

    struct Create: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Make an agent for Claude or ChatGPT: prints its connector URL (shown once) and saves a profile for it.")
        @OptionGroup var common: Common
        @Argument(help: "Its name (default: the assistant's). Rename it any time.") var name: String?
        @Option(name: .customLong("for"), help: "claude or chatgpt (leave out for an agent of your own).") var assistant: String?
        @Option(help: "Profile name for the agent (default: its name, lowercased).") var agentProfile: String?

        func run() async throws {
            let owner = try Profile.load(common.profile)
            let kind = try assistant.map { value in
                guard let kind = Agent.Assistant(rawValue: value.lowercased()) else { throw CLIError("--for is claude or chatgpt") }
                return kind
            }
            guard name != nil || kind != nil else { throw CLIError("Give it a name, or say --for claude or --for chatgpt") }
            try await withSession(common) { s in
                let (agent, token, url) = try await s.engine.createAgent(name: name, assistant: kind)
                let profileName = agentProfile ?? agent.name.lowercased().replacingOccurrences(of: " ", with: "-")
                var profile = Profile(server: owner.server, email: agent.user.email, token: token, userID: agent.id)
                profile.mcpURL = url
                try profile.save(profileName)
                print("Made \(agent.name) (\(short(agent.id))), saved as profile \"\(profileName)\".")
                print(url.hasSuffix("/mcp") ? "MCP URL (OAuth):" : "Legacy connector URL (keep it secret):")
                print("  \(url)")
                for (i, step) in agent.walkthrough.enumerated() { print("\(i + 1). \(step)") }
                print("Add it to a list: wx agent invite -p \(common.profile) \(profileName) <list or shared folder>")
            }
        }
    }

    struct Rename: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Rename one of your agents (everyone sharing a list sees it).")
        @OptionGroup var common: Common
        @Argument var agent: String
        @Argument var name: String
        func run() async throws {
            try await withSession(common) { s in
                let a = try await findAgent(s, agent)
                try await s.engine.renameAgent(a, to: name)
                try await s.sync(common)
                print("\(a.name) is now \(name).")
            }
        }
    }

    struct NewURL: AsyncParsableCommand {
        static let configuration = CommandConfiguration(commandName: "url", abstract: "Show the OAuth MCP URL. Older servers rotate the legacy link.")
        @OptionGroup var common: Common
        @Argument var agent: String
        func run() async throws {
            try await withSession(common) { s in
                let a = try await findAgent(s, agent)
                let url = try await s.engine.newAgentURL(a.id)
                // Its profile (if this Mac has one) keeps the URL, to show it again.
                if let name = Profile.all().first(where: { (try? Profile.load($0))?.userID == a.id }), var profile = try? Profile.load(name) {
                    profile.mcpURL = url
                    try profile.save(name)
                }
                print(url.hasSuffix("/mcp") ? "Choose OAuth. A chat signing in this way makes a new agent; to sign in as \(a.name), use wx login --agent \"\(a.name)\"." : "Legacy link replaced. Keep it secret.")
                print(url)
            }
        }
    }

    struct Pickup: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Whose work an agent picks up: me (the default) or anyone in its lists.")
        @OptionGroup var common: Common
        @Argument var agent: String
        @Argument(help: "me or anyone") var from: String
        func run() async throws {
            let choice: Agent.PickupFrom
            switch from.lowercased() {
            case "me", "owner": choice = .owner
            case "anyone": choice = .anyone
            default: throw CLIError("me or anyone")
            }
            try await withSession(common) { s in
                let a = try await findAgent(s, agent)
                try await s.engine.setAgentPickup(a.id, from: choice)
                print(choice == .owner ? "\(a.name) picks up only your work." : "\(a.name) picks up work from anyone in its lists.")
            }
        }
    }

    struct List: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Your agents.")
        @OptionGroup var common: Common
        func run() async throws {
            try await withSession(common) { s in
                for a in try await s.engine.agents() {
                    let about = [a.assistant?.name, a.pickupFrom == .anyone ? "anyone's work" : nil, a.hasConnector ? nil : "no URL"].compactMap { $0 }
                    print("\(short(a.id))  \(a.name)\(about.isEmpty ? "" : "  (\(about.joined(separator: ", ")))")")
                }
            }
        }
    }

    struct Invite: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Add one of your agents to a list or a shared folder (by profile, name or id).")
        @OptionGroup var common: Common
        @Argument var agent: String
        @Argument(help: "A list, or a shared folder (its lists come with it).") var list: String
        @Option var role = "editor"
        func run() async throws {
            try await withSession(common) { s in
                try await s.sync(common)
                let a = try await findAgent(s, agent)
                if let l = try? s.list(list), l.sharedFolderID == nil {
                    try await s.engine.inviteAgent(a.id, toList: l.id, role: role)
                    try await s.sync(common)
                    return print("\(a.name) joined \(l.title) as \(role).")
                }
                // A list in a shared folder has the folder's members, so the agent joins the folder.
                let folderID: String
                if let l = try? s.list(list), let id = l.sharedFolderID { folderID = id }
                else if case .sharedFolder(let f) = try s.folder(list) { folderID = f.id }
                else { throw CLIError("\(list) is a private folder: add it to a list in it") }
                try await s.engine.inviteAgent(a.id, toFolder: folderID, role: role)
                try await s.sync(common)
                let title = (try? s.store.fetch(SharedFolderRecord.self, id: folderID))??.title ?? "the folder"
                print("\(a.name) joined \(title) (and every list in it) as \(role).")
            }
        }
    }

    struct Token: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "A new token for one of your agents (made in an app, say), saved as a profile to run it.")
        @OptionGroup var common: Common
        @Argument var agent: String
        @Option(help: "Profile to save it as (default: the one the apps' Claude Code prompt uses, like claude-garden).") var save: String?
        func run() async throws {
            let owner = try Profile.load(common.profile)
            try await withSession(common) { s in
                let a = try await findAgent(s, agent)
                let made = try await s.engine.agentToken(a.id)
                let name = save ?? (made.profile.isEmpty ? a.name.lowercased().replacingOccurrences(of: " ", with: "-") : made.profile)
                try Profile(server: owner.server, email: a.user.email, token: made.token, userID: a.id).save(name)
                print("Saved profile \"\(name)\" for \(a.name): wx -p \(name) …")
            }
        }
    }

    struct Delete: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Delete an agent: it leaves every list.")
        @OptionGroup var common: Common
        @Argument var agent: String
        func run() async throws {
            try await withSession(common) { s in
                let a = try await findAgent(s, agent)
                try await s.engine.deleteAgent(a.id)
                print("Deleted \(a.name).")
            }
        }
    }
}

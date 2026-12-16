import ArgumentParser
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import WxCore

/// Agents as list members.
///
///   wx agent create "Helper"              makes an agent you own and saves a profile to run it ("helper")
///   wx agent invite helper Groceries      adds it to a list (it joins right away)
///   wx agent run -p helper --model gpt-oss:120b-cloud
///
/// The runner signs in as the agent, watches for to-dos assigned to it and
/// comments that mention it (@Helper), and works each one with your model
/// (Ollama by default) using the same tools as `wx mcp`. It replies in a
/// comment. The default model runs in Ollama's cloud, so it's sent what the agent reads; with a
/// local model, nothing leaves your machine.
struct AgentCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "agent", abstract: "AI members of your lists: create, invite, run.",
        subcommands: [Create.self, List.self, Rename.self, NewURL.self, Pickup.self, Invite.self, Token.self, Delete.self, Run.self, ClaudeAgent.self, AgentWorkQueue.self])

    struct Create: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Make an agent for Claude or ChatGPT: prints its connector URL (shown once) and saves a profile to run it.")
        @OptionGroup var common: Common
        @Argument(help: "Its name (default: the assistant's). Rename it any time.") var name: String?
        @Option(name: .customLong("for"), help: "claude or chatgpt (leave out for an agent you run yourself).") var assistant: String?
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
                print("Saved profile \"\(name)\" for \(a.name): wx agent run -p \(name)")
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

    struct Run: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Run an agent (use its profile): it works what's assigned to it or mentions it.")
        @OptionGroup var common: Common
        @Option(help: "The model (an Ollama model name). The default runs in Ollama's cloud; a local one keeps everything on your machine.") var model = "gpt-oss:120b-cloud"
        @Option(help: "Ollama's address.") var ollama = ProcessInfo.processInfo.environment["OLLAMA_HOST"] ?? "http://localhost:11434"
        @Flag(help: "Work what's waiting, then exit (instead of watching).") var once = false
        @Option(help: "Most model round trips per piece of work.") var maxSteps = 10

        func run() async throws {
            lineBufferStandardOutput()
            let session = try await Session.open(common)
            let runner = AgentRunner(session: session, common: common, model: model, ollama: try address(ollama.contains("://") ? ollama : "http://" + ollama), maxSteps: maxSteps)
            try await runner.loop(once: once)
        }
    }
}

/// The agent's loop: find work, think with the model, act with tools, reply.
final class AgentRunner: @unchecked Sendable {
    let session: Session
    let tools: MCPServer
    let model: String
    let ollama: URL
    let maxSteps: Int
    var store: Store { session.store }
    var me: String { session.profile.userID }

    init(session: Session, common: Common, model: String, ollama: URL, maxSteps: Int) {
        self.session = session
        self.tools = MCPServer(session: session, common: common)
        self.model = model
        self.ollama = ollama
        self.maxSteps = maxSteps
    }

    var myName: String { ((try? store.fetch(UserRecord.self, id: me)) ?? nil)?.name ?? "the agent" }

    struct Work {
        let task: TaskRecord
        let reason: String
    }

    /// To-dos assigned to me that I haven't answered since the last word from
    /// someone else, and comments that mention me that I haven't answered.
    func waiting() throws -> [Work] {
        let mention = "@" + myName.lowercased()
        var work: [Work] = []
        for task in try store.fetchAll(TaskRecord.self) where !task.completed {
            let comments = try store.comments(forTask: task.id)
            let myLast = comments.last { $0.authorID == me }?.id ?? ""
            let newer = comments.filter { $0.authorID != me && $0.id > myLast }
            if task.assigneeID == me && (myLast.isEmpty || !newer.isEmpty) {
                work.append(Work(task: task, reason: newer.isEmpty ? "This to-do was assigned to you." : "There are new comments on a to-do assigned to you."))
            } else if let ask = newer.last(where: { $0.text.lowercased().contains(mention) }) {
                work.append(Work(task: task, reason: "\(session.userName(ask.authorID)) mentioned you: “\(ask.text)”"))
            }
        }
        return work
    }

    func loop(once: Bool) async throws {
        try? await session.sync(tools.common)
        print("\(myName) is running with \(model). Assign it a to-do or mention @\(myName) in a comment.")
        var attempted: [String: Date] = [:]
        while true {
            try? await session.sync(tools.common)
            for item in try waiting() {
                // Don't retry the same thing in a tight loop if the model fails.
                if let last = attempted[item.task.id], Date().timeIntervalSince(last) < 120 { continue }
                attempted[item.task.id] = Date()
                print("→ \(item.task.title): \(item.reason)")
                do {
                    let reply = try await work(item)
                    let comment = try await session.engine.addComment(to: item.task.id, text: reply)
                    try? await session.sync(tools.common)
                    print("  replied: \(reply.prefix(160))\(reply.count > 160 ? "…" : "") (\(short(comment.id)))")
                } catch {
                    print("  failed: \(error)")
                }
            }
            if once { return }
            try await Task.sleep(for: .seconds(10))
        }
    }

    /// One piece of work: a short conversation with the model, running the tools it asks for.
    func work(_ item: Work) async throws -> String {
        let detail = try await tools.call("task", ["task": .string(item.task.id)])
        // The rest of the list, so asks like "capitalize everything here" can be done.
        let listTitle = ((try? store.fetch(ListRecord.self, id: item.task.listID)) ?? nil).map { $0.isInbox ? "Inbox" : $0.title } ?? "this list"
        let others = ((try? store.tasks(inList: item.task.listID)) ?? [])
            .filter { !$0.completed && $0.id != item.task.id }
            .map { "- \($0.title) (id \($0.id))" }
            .joined(separator: "\n")
        let today = ISO8601DateFormatter().string(from: Date()).prefix(10)
        var messages: [JSONValue] = [
            ["role": "system", "content": .string("""
                You are \(myName), an AI member of shared to-do lists in Wxnderlist. \
                People assign you to-dos or mention you in comments; do what they ask using the tools. \
                You can add to-dos, write on a to-do's page (write_page), add and check subtasks, change to-dos, and complete them. \
                Complete a to-do (update_task) only when you have actually done what it asks, for example written the plan or list on its page. \
                If you can't do it with these tools (it needs the real world, or a decision only people can make), don't complete it: \
                do the useful part you can (suggestions on its page, say) and ask what you need in your reply. \
                Finish with a short, friendly reply for the people on the list: one to three sentences, plain text, no Markdown headings. \
                Today is \(today).
                """)],
            ["role": "user", "content": .string("""
                \(item.reason)

                The to-do (with its page, subtasks and comments):
                \(String(decoding: try JSONEncoder.pretty.encode(detail), as: UTF8.self))

                It's in the list “\(listTitle)”. The list's other open to-dos:
                \(others.isEmpty ? "(none)" : others)

                If the to-do asks for something about the list ("here", "this list", "everything", "these"), \
                do it to those other to-dos with the tools (use their ids), then complete this one.
                """)],
        ]
        let toolDefs: [JSONValue] = MCPTools.offered(toAgent: tools.isAgent).filter { $0.name != "comment" }.map { t in
            ["type": "function", "function": ["name": .string(t.name), "description": .string(t.description), "parameters": t.definition["inputSchema"] ?? [:]]]
        }

        for _ in 0..<maxSteps {
            let message = try await chat(messages: messages, tools: toolDefs)
            messages.append(message)
            let calls = message["tool_calls"]?.arrayValue ?? []
            if calls.isEmpty {
                let text = (message["content"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                return text.isEmpty ? "Done." : text
            }
            for call in calls {
                let name = call["function"]?["name"]?.stringValue ?? ""
                let args = call["function"]?["arguments"]?.objectValue ?? [:]
                print("  tool \(name) \(String(decoding: (try? JSONEncoder().encode(JSONValue.object(args))) ?? Data(), as: UTF8.self).prefix(120))")
                let result: String
                do {
                    result = String(decoding: try JSONEncoder().encode(try await tools.call(name, args)), as: UTF8.self)
                } catch {
                    result = "Error: \(MCPServer.describe(error))"
                }
                messages.append(["role": "tool", "tool_name": .string(name), "content": .string(result)])
            }
        }
        return "I ran out of steps before finishing; I'll need a clearer ask."
    }

    func chat(messages: [JSONValue], tools: [JSONValue]) async throws -> JSONValue {
        var request = URLRequest(url: ollama.appendingPathComponent("api/chat"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 300
        request.httpBody = try JSONEncoder().encode(JSONValue.object(["model": .string(model), "messages": .array(messages), "tools": .array(tools), "stream": false]))
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw CLIError("The model said \((response as? HTTPURLResponse)?.statusCode ?? 0): \(String(decoding: data.prefix(300), as: UTF8.self))")
        }
        let reply = try JSONDecoder().decode(JSONValue.self, from: data)
        guard let message = reply["message"] else { throw CLIError("No message from the model") }
        return message
    }
}

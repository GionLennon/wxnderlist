import Foundation

/// Settings ▸ Agents while it's open, on the Mac and the iPhone (the web keeps
/// the same in its LiveView): which tab each agent is on, the token shown once,
/// whether Delete is asking, and what failed. No alerts: a new token stays in
/// that agent's section, with a Copy button, until Settings closes (then this
/// is thrown away: it can't be shown again); "delete it?" is a pair of buttons
/// in place; an error is words under the control that failed. The pane draws
/// from this and the agents.
public struct AgentsPaneSession: Equatable, Sendable {
    /// The controls that can fail, each with its own line for the error.
    public enum Control: String, Sendable, CaseIterable { case add, name, pickup, color, signIn, token, delete, folder, app }

    /// An inline confirmation.
    public enum Confirm: Equatable, Sendable { case delete, disconnect }

    /// What's shown for an agent because of something you did here.
    public struct Shown: Equatable, Sendable {
        public var token: String?
        /// What was copied last ("Copied the prompt.").
        public var copied: String?
    }

    /// The tab chosen for an agent; until then it's `Agent.firstTab`.
    public private(set) var tabs: [String: Agent.Tab] = [:]
    public private(set) var shown: [String: Shown] = [:]
    public private(set) var confirming: [String: Confirm] = [:]
    /// Errors by agent id ("" for adding one), then control.
    public private(set) var errors: [String: [Control: String]] = [:]

    /// What's chosen in the list down the left (nil: `AgentsDirectory.showing` picks), and on Add, the kind picked.
    public private(set) var chosen: AgentsItem?
    public private(set) var addKind: AddAgentKind?
    /// An agent's disclosures: its Setup prompt, and It can't sign in? (closed until opened).
    public enum Disclosure: String, Sendable, CaseIterable { case setup, cantSignIn }
    public private(set) var disclosed: [String: Set<Disclosure>] = [:]

    public init() {}

    public mutating func choose(_ item: AgentsItem) {
        chosen = item
        if item != .add { addKind = nil }
    }

    public mutating func pick(_ kind: AddAgentKind) { addKind = kind; errors[""]?[.add] = nil }

    public func isOpen(_ disclosure: Disclosure, _ agentID: String) -> Bool { disclosed[agentID]?.contains(disclosure) == true }

    /// Opens or closes it, whatever it was: the same however many times it's called. An agent with
    /// nothing open keeps no entry.
    public mutating func set(_ disclosure: Disclosure, _ agentID: String, open: Bool) {
        if open { disclosed[agentID, default: []].insert(disclosure); return }
        disclosed[agentID]?.remove(disclosure)
        if disclosed[agentID]?.isEmpty == true { disclosed[agentID] = nil }
    }

    public mutating func toggle(_ disclosure: Disclosure, _ agentID: String) { set(disclosure, agentID, open: !isOpen(disclosure, agentID)) }

    /// A new agent from Add: its page, with its Setup prompt open.
    public mutating func made(_ agentID: String) {
        chosen = .agent(agentID)
        addKind = nil
        errors[""]?[.add] = nil
        disclosed[agentID, default: []].insert(.setup)
    }

    public func shown(_ agentID: String) -> Shown { shown[agentID] ?? Shown() }
    public func confirming(_ agentID: String) -> Confirm? { confirming[agentID] }
    public func error(_ control: Control, _ agentID: String = "") -> String? { errors[agentID]?[control] }

    public func tab(_ agent: Agent) -> Agent.Tab { tabs[agent.id] ?? agent.firstTab }

    public mutating func choose(_ tab: Agent.Tab, _ agentID: String) {
        tabs[agentID] = tab
        shown[agentID]?.copied = nil
    }

    public mutating func ask(_ confirm: Confirm, _ agentID: String) {
        confirming[agentID] = confirm
        errors[agentID]?[.delete] = nil
    }

    public mutating func cancel(_ agentID: String) { confirming[agentID] = nil }

    public mutating func madeToken(_ token: String, _ agentID: String) {
        shown[agentID, default: Shown()].token = token
        errors[agentID]?[.token] = nil
        disclosed[agentID, default: []].insert(.cantSignIn)
    }

    /// Something that needs nothing made (a prompt, the MCP URL) was copied.
    public mutating func copied(_ what: String, _ agentID: String) {
        shown[agentID, default: Shown()].copied = what
    }

    public mutating func failed(_ control: Control, _ message: String, _ agentID: String = "") {
        if control == .delete { confirming[agentID] = nil }
        errors[agentID, default: [:]][control] = message
    }

    public mutating func succeeded(_ control: Control, _ agentID: String = "") { errors[agentID]?[control] = nil }

    /// The agent is gone: nothing of it stays.
    public mutating func removed(_ agentID: String) {
        tabs[agentID] = nil
        shown[agentID] = nil
        confirming[agentID] = nil
        errors[agentID] = nil
        disclosed[agentID] = nil
        if chosen == .agent(agentID) { chosen = nil }
    }
}

/// Settings ▸ Agents' one page, the same on web, Mac and iPhone: down the left "Acting as you"
/// (apps signed in as you) then "Agents" (yours), then Add agent; on the right the one chosen.
public enum AgentsItem: Hashable, Sendable {
    case app(String), agent(String), add
}

public struct AgentsDirectory: Sendable, Equatable {
    public static let actingAsYou = String(localized: "Acting as you")
    public static let agentsTitle = String(localized: "Agents")
    public static let noApps = String(localized: "Nothing acts as you.")
    public static let noAgents = String(localized: "No agents yet.")
    public static let add = String(localized: "Add Agent")

    /// Apps signed in as you (Claude, ChatGPT…).
    public let apps: [MCPConnections.App]
    public let agents: [Agent]
    /// What's signed in as an agent (OAuth connections and old secret links), on that agent's page.
    let asAgents: [MCPConnections.App]

    public init(agents: [Agent]?, connections: MCPConnections?) {
        self.agents = agents ?? []
        let all = connections?.apps ?? []
        apps = all.filter { $0.mode == .self }
        asAgents = all.filter { $0.mode != .self }
    }

    public func connections(signedInAs agentID: String) -> [MCPConnections.App] { asAgents.filter { $0.actorID == agentID } }

    public func agent(_ id: String) -> Agent? { agents.first { $0.id == id } }
    public func app(_ id: String) -> MCPConnections.App? { apps.first { $0.id == id } }

    /// What's shown: the one chosen while it's there; otherwise the first agent, else the first app, else Add.
    public func showing(_ chosen: AgentsItem?) -> AgentsItem {
        switch chosen {
        case .app(let id) where app(id) != nil: return .app(id)
        case .agent(let id) where agent(id) != nil: return .agent(id)
        case .add: return .add
        default:
            if let a = agents.first { return .agent(a.id) }
            if let c = apps.first { return .app(c.id) }
            return .add
        }
    }

    /// "Folder · Work", "List · Trip", "2 more you can't open".
    public static func lines(_ agent: Agent) -> [String] {
        let places = (agent.worksIn ?? []).map { ($0.kind == .folder ? String(localized: "Folder · ") : String(localized: "List · ")) + $0.title }
        return places + (agent.worksInHidden > 0 ? [String(localized: "\(agent.worksInHidden) more you can't open")] : [])
    }

    public static let nowhere = String(localized: "No lists yet. Share a list with it, or add it to a shared folder.")

    /// "used 11:54" today, "used Dec 10" before, "not used yet".
    public static func used(_ iso: String?, now: Date = Date(), calendar: Calendar = .current) -> String {
        guard let iso, let date = (try? Date(iso, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))) ?? (try? Date(iso, strategy: .iso8601)) else { return String(localized: "not used yet") }
        var style = Date.FormatStyle(timeZone: calendar.timeZone)
        style = calendar.isDate(date, inSameDayAs: now) ? style.hour().minute() : style.month(.abbreviated).day()
        return String(localized: "used ") + date.formatted(style)
    }

    /// An agent's line under its name: where it works ("In Work, Trip"), or that it's nowhere yet.
    public static func whereLine(_ agent: Agent) -> String {
        let titles = (agent.worksIn ?? []).map(\.title)
        if titles.isEmpty { return agent.worksInHidden > 0 ? String(localized: "In \(agent.worksInHidden) lists") : String(localized: "No lists yet") }
        return String(localized: "In ") + titles.joined(separator: ", ")
    }

    /// The lists it's on outside any shared folder (the folders are checkboxes).
    public static func lists(_ agent: Agent) -> [String] { (agent.worksIn ?? []).filter { $0.kind == .list }.map(\.title) }

    /// Whether it works in this shared folder.
    public static func worksIn(_ agent: Agent, folder: String) -> Bool { (agent.worksIn ?? []).contains { $0.kind == .folder && $0.id == folder } }
}

/// Add agent's two kinds, in the same words as the sign-in page.
public enum AddAgentKind: String, Sendable, CaseIterable {
    case actsAsYou, agent

    public var title: String { self == .actsAsYou ? String(localized: "Acts as you") : String(localized: "An agent") }
    public var detail: String {
        self == .actsAsYou
            ? String(localized: "It sees what you see. What it sends is from you, and says “via” its name.")
            : String(localized: "A member with its own name. People can mention it and send it work.")
    }

    /// Acts as you: copy the address into the app, and choose “As me” when it asks.
    public static let actsAsYouSteps = String(localized: "Add Wxnderlist to the app with this address, and choose “As me” when it asks.")
    public struct Vendor: Sendable, Equatable {
        public let title: String
        public let url: String
        public let hint: String
    }
    public static let vendors = [
        Vendor(title: String(localized: "Open Claude’s Connectors"), url: "https://claude.ai/plugins", hint: String(localized: "Add, then Add custom connector, and paste the address.")),
        Vendor(title: String(localized: "Open ChatGPT’s Plugins"), url: "https://chatgpt.com/plugins", hint: String(localized: "Add, then Add custom MCP server.")),
    ]
    public static let nameHint = String(localized: "People see it and mention it.")
    public static let setupPrompt = String(localized: "Setup prompt")
    public static let setupNote = String(localized: "Paste this into the agent (Claude Code, or any agent that can run commands). It sets itself up with wx, and asks you to allow it in your browser. A chat that can't run commands adds the MCP address instead.")
    public static let cantSignIn = String(localized: "It can't sign in?")
    public static let cantSignInNote = String(localized: "A token for scripts, or for an agent that can't open a browser. Anyone with it can act as the agent in its lists.")
}

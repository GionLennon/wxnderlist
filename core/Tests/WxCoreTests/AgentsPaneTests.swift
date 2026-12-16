import Foundation
import Testing
@testable import WxCore

/// Settings ▸ Agents' session: shown once, kept until Settings closes, confirmations and errors inline.
@Suite struct AgentsPaneTests {
    @Test func connectionsOfferOnlyGrantedPermissionsAndIdentifyLegacyLinks() throws {
        let result = MCPConnections(["url": "https://wx.example/mcp", "connections": [
            ["id": "id-abc123", "name": "Claude", "mode": "self",
             "scopes": ["wx:read", "wx:share", "offline_access"], "created_at": "2026-12-10T09:10:00Z"],
            ["id": "id-def456", "name": "Claude", "mode": "agent", "actor": "Bot", "scopes": ["wx:read", "wx:write"]],
            ["id": "old-legacy", "name": "Legacy link", "mode": "legacy", "actor": "Bot", "scopes": []]
        ]])
        try #require(result.apps.count == 3)
        #expect(result.apps[0].removable == [.sharing])
        #expect(result.apps[0].label == "Claude · As me · abc123")
        #expect(result.apps[0].details.contains("Connected 2026-12-10 09:10 UTC"))
        #expect(result.apps[1].removable == [.write])
        #expect(result.apps[1].label.contains("Agent · Bot"))
        #expect(result.apps[2].legacy && result.apps[2].removable.isEmpty)
    }

    func agent(_ id: String = "a1", assistant: String? = "claude", prompt: String = "") throws -> Agent {
        try Agent(["id": .string(id), "revision": 1, "name": "Claude", "email": "a@agents.invalid", "kind": "agent",
                   "assistant": assistant.map(JSONValue.string) ?? .null, "prompts": ["watch": .string(prompt)],
                   "sign_ins": [["id": "t1", "name": "wx on Ann's Mac", "last_used_at": "2026-12-13T10:00:00.000000Z"]]])
    }

    @Test func anAgentOpensOnWxAndChatGPTsOnMCPUntilYouChoose() throws {
        var s = AgentsPaneSession()
        let (claude, chatgpt, mine) = (try agent("a1"), try agent("a2", assistant: "chatgpt"), try agent("a3", assistant: nil))
        #expect(s.tab(claude) == .wx && s.tab(chatgpt) == .mcp && s.tab(mine) == .wx)
        s.choose(.mcp, "a1")
        #expect(s.tab(claude) == .mcp && s.tab(mine) == .wx)
        s.choose(.wx, "a2")
        #expect(s.tab(chatgpt) == .wx)
        s.removed("a1")
        #expect(s.tab(claude) == .wx)
    }

    @Test func theCopiedPromptSignsInWithoutATokenOrIsntOffered() throws {
        #expect(try agent(prompt: "wx login -p claude --agent a1 --server https://x").codePrompt != nil)
        // An older server's has a token's placeholder in it: no use to anyone.
        #expect(try agent(prompt: "wx login -p claude --server SERVER --token TOKEN").codePrompt == nil)
    }

    @Test func whereItsSignedIn() throws {
        let signIn = try #require(try agent().signIns.first)
        #expect(signIn.id == "t1" && signIn.line.hasPrefix("wx on Ann's Mac · last used ") && signIn.line.contains("13"))
    }

    @Test func whatsShownOnceStaysPerAgentUntilTheSessionEnds() {
        var s = AgentsPaneSession()
        s.madeToken("TOKEN1", "a1")
        s.madeToken("TOKEN2", "a2")
        s.choose(.mcp, "a1")
        #expect(s.shown("a1").token == "TOKEN1" && s.shown("a2").token == "TOKEN2")
        // Closing Settings: a new session, nothing shown.
        s = AgentsPaneSession()
        #expect(s.shown("a1") == .init() && s.shown("a2") == .init())
    }

    @Test func errorsSitUnderTheControlThatFailedAndGoWhenItWorks() {
        var s = AgentsPaneSession()
        s.failed(.add, "You have too many agents (at most 10).")
        #expect(s.error(.add) == "You have too many agents (at most 10)." && s.error(.token, "a1") == nil)
        s.failed(.token, "Couldn't make a token.", "a1")
        s.madeToken("T", "a1")
        #expect(s.error(.token, "a1") == nil)
        s.ask(.delete, "a1")
        #expect(s.confirming("a1") == .delete && s.confirming("a2") == nil)
        s.failed(.delete, "Needs a connection to the server.", "a1")
        #expect(s.confirming("a1") == nil && s.error(.delete, "a1") != nil)
        s.ask(.delete, "a1")
        #expect(s.error(.delete, "a1") == nil)
    }

    @Test func copyingSaysSoUntilYouChangeTabsAndARemovedAgentLeavesNothing() {
        var s = AgentsPaneSession()
        s.copied("Copied the prompt.", "a1")
        #expect(s.shown("a1").copied == "Copied the prompt.")
        s.choose(.mcp, "a1")
        #expect(s.shown("a1").copied == nil)
        s.ask(.delete, "a1")
        s.failed(.name, "No.", "a1")
        s.removed("a1")
        #expect(s.shown("a1") == .init() && s.confirming("a1") == nil && s.error(.name, "a1") == nil)
    }

    // Settings ▸ Agents' one page: Acting as you, then Agents, then Add; the same on every client.

    func connections() -> MCPConnections {
        MCPConnections(["url": "https://wx.example/mcp", "connections": [
            ["id": "c-me", "name": "Claude on my laptop", "mode": "self", "actor_id": "ann", "scopes": ["wx:read", "wx:write"],
             "created_at": "2026-12-10T09:10:00Z", "last_used_at": "2026-12-13T10:00:00.000000Z"],
            ["id": "c-bot", "name": "ChatGPT", "mode": "agent", "actor": "Claude", "actor_id": "a1", "scopes": ["wx:read"]],
            ["id": "c-old", "name": "Legacy link", "mode": "legacy", "actor": "Claude", "actor_id": "a1", "scopes": []],
        ]])
    }

    @Test func appsActingAsYouAreOneGroupAndWhatsSignedInAsAnAgentIsOnItsPage() throws {
        let d = AgentsDirectory(agents: [try agent("a1")], connections: connections())
        #expect(d.apps.map(\.id) == ["c-me"])
        #expect(d.apps[0].name == "Claude on my laptop" && d.apps[0].canWrite && !d.apps[0].canShare)
        // In the Mac's own region's format ("Dec 10, 2026" in the US, "10. Dez. 2026" in Germany).
        let connected = Date(timeIntervalSince1970: 1_796_893_800).formatted(.dateTime.month(.abbreviated).day().year())
        let used = Date(timeIntervalSince1970: 1_797_156_000).formatted(.dateTime.month(.abbreviated).day())
        #expect(d.apps[0].dates == "Connected \(connected) · last used \(used)")
        #expect(d.connections(signedInAs: "a1").map(\.id) == ["c-bot", "c-old"])
        #expect(d.connections(signedInAs: "nobody").isEmpty)
    }

    @Test func withNothingChosenItShowsTheFirstAgentElseTheFirstAppElseAdd() throws {
        let both = AgentsDirectory(agents: [try agent("a1"), try agent("a2")], connections: connections())
        #expect(both.showing(nil) == .agent("a1"))
        #expect(both.showing(.app("c-me")) == .app("c-me") && both.showing(.agent("a2")) == .agent("a2") && both.showing(.add) == .add)
        // Something chosen that's gone (deleted elsewhere): back to the first.
        #expect(both.showing(.agent("gone")) == .agent("a1") && both.showing(.app("c-bot")) == .agent("a1"))
        let appsOnly = AgentsDirectory(agents: [], connections: connections())
        #expect(appsOnly.showing(nil) == .app("c-me"))
        let nothing = AgentsDirectory(agents: nil, connections: nil)
        #expect(nothing.showing(nil) == .add && nothing.apps.isEmpty && nothing.agents.isEmpty)
    }

    @Test func whereAnAgentWorksAndWhichFoldersItCouldJoin() throws {
        let a = try Agent(["id": "a1", "revision": 1, "name": "Claude", "email": "a@agents.invalid", "kind": "agent",
                           "works_in": [["kind": "folder", "id": "f1", "title": "Work"], ["kind": "list", "title": "Trip"]],
                           "works_in_hidden": 2])
        #expect(AgentsDirectory.lines(a) == ["Folder · Work", "List · Trip", "2 more you can't open"])
        let d = AgentsDirectory(agents: [a], connections: nil)
        #expect(d.joinable(a, from: [(id: "f1", title: "Work"), (id: "f2", title: "Home")]).map(\.id) == ["f2"])
        #expect(AgentsDirectory.whereLine(a) == "In Work, Trip" && AgentsDirectory.lists(a) == ["Trip"])
        #expect(AgentsDirectory.worksIn(a, folder: "f1") && !AgentsDirectory.worksIn(a, folder: "f2"))
        #expect(AgentsDirectory.whereLine(try agent()) == "No lists yet")
        // From an older server: nothing said, not "nowhere".
        #expect(try agent().worksIn == nil && AgentsDirectory.lines(try agent()).isEmpty)
    }

    @Test func addAgentSaysTheSameAsTheSignInPage() {
        #expect(AddAgentKind.actsAsYou.title == "Acts as you" && AddAgentKind.agent.title == "An agent")
        #expect(AddAgentKind.actsAsYou.detail.contains("What it sends is from you"))
        #expect(AddAgentKind.agent.detail.contains("People can mention it"))
        #expect(AddAgentKind.vendors.map(\.url) == ["https://claude.ai/plugins", "https://chatgpt.com/plugins"])
    }

    @Test func choosingAddPickingAKindAndMakingOneOpensItsSetupPrompt() {
        var s = AgentsPaneSession()
        #expect(s.chosen == nil && s.addKind == nil)
        s.choose(.add)
        s.pick(.agent)
        #expect(s.addKind == .agent)
        s.failed(.add, "Give the agent a name.")
        s.made("a9")
        #expect(s.chosen == .agent("a9") && s.addKind == nil && s.error(.add) == nil)
        #expect(s.isOpen(.setup, "a9") && !s.isOpen(.cantSignIn, "a9"))
        // Leaving Add forgets the kind picked.
        s.choose(.add); s.pick(.actsAsYou); s.choose(.app("c1"))
        #expect(s.addKind == nil)
    }

    @Test func disclosuresOpenAndCloseAndANewTokenOpensItsOwn() {
        var s = AgentsPaneSession()
        s.toggle(.setup, "a1")
        #expect(s.isOpen(.setup, "a1") && !s.isOpen(.setup, "a2"))
        s.toggle(.setup, "a1")
        #expect(!s.isOpen(.setup, "a1"))
        s.madeToken("T", "a1")
        #expect(s.isOpen(.cantSignIn, "a1"))
        s.choose(.agent("a1"))
        s.removed("a1")
        #expect(!s.isOpen(.cantSignIn, "a1") && s.chosen == nil)
    }

    @Test func setOpensOrClosesWhateverItWas() {
        var s = AgentsPaneSession()
        s.set(.setup, "a1", open: true)
        s.set(.setup, "a1", open: true)
        #expect(s.isOpen(.setup, "a1") && !s.isOpen(.cantSignIn, "a1") && !s.isOpen(.setup, "a2"))
        s.set(.setup, "a1", open: false)
        s.set(.setup, "a1", open: false)
        #expect(!s.isOpen(.setup, "a1"))
        // Closing what was never opened leaves nothing behind.
        s.set(.cantSignIn, "a2", open: false)
        #expect(s == AgentsPaneSession())
        // A new agent's page starts with its Setup prompt open: a tap on the row closes it.
        s.made("a3")
        s.set(.setup, "a3", open: !s.isOpen(.setup, "a3"))
        #expect(!s.isOpen(.setup, "a3"))
    }

    @Test func sidebarLinesSayWhenUsedAndWhereItWorks() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_797_163_200) // Dec 13 2026, 12:00 UTC
        #expect(AgentsDirectory.used("2026-12-13T11:54:00Z", now: now, calendar: calendar).hasPrefix("used 11"))
        // In the region's format ("Dec 10" in the US).
        let dec10 = Date(timeIntervalSince1970: 1_796_893_200).formatted(Date.FormatStyle(timeZone: calendar.timeZone).month(.abbreviated).day())
        #expect(AgentsDirectory.used("2026-12-10T09:00:00.000Z", now: now, calendar: calendar) == "used \(dec10)")
        #expect(AgentsDirectory.used(nil, now: now, calendar: calendar) == "not used yet")
    }
}

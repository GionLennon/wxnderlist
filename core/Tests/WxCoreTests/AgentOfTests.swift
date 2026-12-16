import Testing
@testable import WxCore

@Suite struct AgentOfTests {
    func user(_ id: String, _ name: String, agentOf owner: String? = nil) -> UserRecord {
        var u = UserRecord(id: id, revision: 1, name: name, email: "\(id)@example.com")
        if let owner { u.kind = "agent"; u.ownerID = owner }
        return u
    }

    @Test func agentsSayWhoseTheyAre() {
        let claude = user("c", "Robo", agentOf: "n")
        #expect(claude.agentOf(ownerName: "Noel Hart") == "Noel's agent")
        #expect(claude.agentOf(ownerName: nil) == "an agent")
        #expect(claude.nameWithOwner(ownerName: "Noel") == "Robo (Noel's agent)")
        #expect(user("j", "Juno").agentOf(ownerName: "Noel") == nil)
        #expect(user("j", "Juno").nameWithOwner(ownerName: "Noel") == "Juno")
    }

    @Test func fromTheStore() throws {
        let store = try Store()
        try store.db.write { db in
            try user("n", "Noel Hart").insert(db)
            try user("c", "Claude", agentOf: "n").insert(db)
            try user("x", "Orphan", agentOf: "gone").insert(db)
        }
        #expect(store.agentOf("c") == "Noel's agent")
        #expect(store.agentOf("x") == "an agent")
        #expect(store.agentOf("n") == nil)
    }

    @Test func agentSettingsFromTheServer() throws {
        let json: JSONValue = [
            "type": "user", "id": "c", "revision": 3, "name": "Claude", "email": "agent-c@agents.wxnderlist.invalid", "kind": "agent", "owner_id": "n",
            "assistant": "chatgpt", "pickup_from": "anyone", "connector": ["created_at": "2026-12-06T00:00:00Z", "last_used_at": .null],
            "prompts": ["chat": "Work on it.", "schedule": "You are Claude…", "watch": "Start a Monitor…"], "walkthrough": ["one", "two"],
        ]
        let agent = try Agent(json)
        #expect(agent.assistant == .chatgpt && agent.pickupFrom == .anyone && agent.hasConnector && agent.connectorLastUsedAt == nil)
        #expect(agent.walkthrough == ["one", "two"] && agent.watchPrompt == "Start a Monitor…" && agent.user.revision == 3)
        let bare = try Agent(["type": "user", "id": "h", "revision": 1, "name": "Helper", "email": "h@x.invalid", "kind": "agent"])
        #expect(bare.assistant == nil && bare.pickupFrom == .owner && !bare.hasConnector)
    }

    /// Settings ▸ Agents' sidebar: agents by name, the chosen one selected; with none, a placeholder; + adds one per assistant.
    @Test func agentMenu() throws {
        func agent(_ id: String, _ name: String) throws -> Agent {
            try Agent(["type": "user", "id": .string(id), "revision": 1, "name": .string(name), "email": .string("\(id)@x.invalid"), "kind": "agent"])
        }
        #expect(AgentMenu.rows(nil).isEmpty && AgentMenu.placeholder(nil) == "Needs a connection to the server")
        #expect(AgentMenu.rows([]).isEmpty && AgentMenu.placeholder([]) == "None yet")
        #expect(AgentMenu.adds.map(\.1) == ["Add an Agent for Claude…", "Add an Agent for ChatGPT…"])
        #expect(AgentMenu.selectedRow([], nil) == nil)

        // Two with the same name are both there.
        let agents = [try agent("a", "Claude"), try agent("b", "Claude")]
        #expect(AgentMenu.rows(agents) == [.init(id: "a", name: "Claude"), .init(id: "b", name: "Claude")] && AgentMenu.placeholder(agents) == nil)
        #expect(AgentMenu.selectedRow(agents, "b") == 1)
        // Chosen: kept while it's there, else the first (a deleted one, or none chosen yet).
        #expect(AgentMenu.chosen(agents, "b") == "b")
        #expect(AgentMenu.chosen(agents, "gone") == "a" && AgentMenu.chosen(agents, nil) == "a")
        #expect(AgentMenu.chosen([], "a") == nil && AgentMenu.chosen(nil, "a") == nil)
    }
}

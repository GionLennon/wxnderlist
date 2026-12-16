import Foundation
import Testing
@testable import WxCore

/// fixtures/member-names.json: an agent's name with whose it is, as every client draws it (Wx.MemberName passes it too).
@Suite struct MemberNameTests {
    struct Fixture: Decodable {
        struct Case: Decodable {
            struct Input: Decodable { let name: String; let agent: Bool; let owner_name: String? }
            struct Expect: Decodable { let name: String; let owner: String?; let plain: String; let spoken: String }
            let name: String
            let input: Input
            let expect: Expect
        }
        let cases: [Case]
    }

    @Test func everyCase() throws {
        let cases = try Fixtures.load("member-names.json", as: Fixture.self).cases
        #expect(!cases.isEmpty)
        for c in cases {
            let m = MemberName(name: c.input.name, isAgent: c.input.agent, ownerName: c.input.owner_name)
            #expect(m.name == c.expect.name, "\(c.name): name")
            #expect(m.owner == c.expect.owner, "\(c.name): owner")
            #expect(m.plain == c.expect.plain, "\(c.name): plain")
            #expect(m.spoken == c.expect.spoken, "\(c.name): spoken")
        }
    }

    @Test func fromTheStore() throws {
        let store = try Store()
        try store.db.write { db in
            try UserRecord(id: "n", revision: 1, name: "Noel Hart", email: "n@example.com").insert(db)
            var c = UserRecord(id: "c", revision: 1, name: "Claude for Wx", email: "c@example.com"); c.kind = "agent"; c.ownerID = "n"
            try c.insert(db)
            var x = UserRecord(id: "x", revision: 1, name: "Orphan", email: "x@example.com"); x.kind = "agent"; x.ownerID = "gone"
            try x.insert(db)
        }
        #expect(store.memberName("c") == MemberName(name: "Claude for Wx", isAgent: true, ownerName: "Noel Hart"))
        #expect(store.memberName("c")?.owner == "Noel" && store.agentOwner("c") == "Noel")
        #expect(store.memberName("x")?.owner == nil && store.memberName("x")?.spoken == "Orphan, an agent")
        #expect(store.memberName("n")?.owner == nil && store.memberName("n")?.name == "Noel Hart")
        #expect(store.memberName("nobody") == nil && store.memberName(nil) == nil)
    }

    /// Group by person or agent: the heading is the name; whose agent it is comes from the section's member.
    @Test func groupHeadingsNameTheMember() {
        #expect(Grouping.member(ofSection: "agent:c") == "c" && Grouping.member(ofSection: "person:n") == "n")
        #expect(Grouping.member(ofSection: "agent") == nil && Grouping.member(ofSection: "list:l") == nil && Grouping.member(ofSection: "tag:x") == nil)
        let items = [Grouping.Item(id: "t", title: "Plan", assigneeID: "c", assigneeName: "Claude for Wx", assigneeIsAgent: true)]
        #expect(Grouping.agent.sections(items, today: "2026-12-14")?.map(\.title) == ["Claude for Wx"])
    }
}

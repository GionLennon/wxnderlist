import Foundation
import Testing
@testable import WxCore

/// fixtures/live_revisions.json: when a live update is applied without a walk.
@Suite struct LiveRevisionsTests {
    struct File: Decodable {
        let root: String
        let cases: [Case]
    }

    struct Case: Decodable {
        let name: String
        let held: [String: Int]
        let pending: [String]?
        let objects: [JSONValue]
        let revisions: [[JSONValue]]?
        let plan: String
        let store: [Int]?
        let set: [String: Int]?
    }

    static func key(_ s: String) -> LiveKey {
        let parts = s.split(separator: " ", maxSplits: 1).map(String.init)
        return LiveKey(parts[0], parts[1])
    }

    static let file = try! Fixtures.load("live_revisions.json", as: File.self)

    @Test(arguments: file.cases.map(\.name))
    func fixture(_ name: String) throws {
        let c = Self.file.cases.first { $0.name == name }!
        let held = Dictionary(uniqueKeysWithValues: c.held.map { (Self.key($0.key), $0.value) })
        let pending = Set((c.pending ?? []).map(Self.key))
        let revisions: JSONValue? = c.revisions.map { rows in
            .array(rows.map { .object(["type": $0[0], "id": $0[1], "revision": $0[2]]) })
        }
        let plan = LiveRevisions.plan(
            objects: c.objects, revisions: revisions, rootID: Self.file.root,
            held: { held[$0] }, pending: { pending.contains($0) })

        switch (c.plan, plan) {
        case ("walk", .walk): break
        case ("apply", .apply(let objects, let set)):
            #expect(objects == c.store, "\(name)")
            #expect(set == Dictionary(uniqueKeysWithValues: (c.set ?? [:]).map { (Self.key($0.key), $0.value) }), "\(name)")
        default:
            Issue.record("\(name): expected \(c.plan), got \(plan)")
        }
    }

    @Test func beforeTheFirstWalkItWalks() {
        let plan = LiveRevisions.plan(
            objects: [], revisions: .array([.object(["type": "root", "id": "R", "revision": 2])]), rootID: nil,
            held: { _ in 1 }, pending: { _ in false })
        #expect(plan == .walk("no root"))
    }

    @Test func aPushWithNoRowsIsAboutTheAccount() {
        #expect(LiveRevisions.isAboutTheAccount(["objects": []]))
        #expect(!LiveRevisions.isAboutTheAccount(["objects": [], "revisions": [["type": "root", "id": "r", "revision": 2]]]))
        #expect(!LiveRevisions.isAboutTheAccount(["objects": [["type": "task", "id": "t1"]]]))
        #expect(!LiveRevisions.isAboutTheAccount([:]))
    }
}

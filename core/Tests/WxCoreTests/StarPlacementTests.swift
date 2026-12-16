import Foundation
import Testing
@testable import WxCore

struct StarPlacementFixtures: Decodable {
    struct Case: Decodable {
        let name: String
        let tasks: [[StringOrBool]]
        let change: [StringOrBool]
        let order: [String]
    }
    struct New: Decodable {
        let name: String
        let tasks: [[StringOrBool]]
        let starred: Bool
        let order: [String]
    }
    let cases: [Case]
    let new_at_top: [New]
}

/// A fixture pair: ["id", true].
enum StringOrBool: Decodable {
    case string(String), bool(Bool)
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let b = try? c.decode(Bool.self) { self = .bool(b) } else { self = .string(try c.decode(String.self)) }
    }
    var string: String { if case .string(let s) = self { s } else { "" } }
    var bool: Bool { if case .bool(let b) = self { b } else { false } }
}

@Suite struct StarPlacementTests {
    @Test func sharedFixtures() throws {
        let fixtures = try Fixtures.load("star_position.json", as: StarPlacementFixtures.self)
        for c in fixtures.cases {
            // Positions in order: a0, a1, a2…
            var position: String? = nil
            var items: [StarPlacement.Item] = []
            for pair in c.tasks {
                position = try FractionalIndex.keyAfter(position)
                items.append(.init(id: pair[0].string, position: position!, starred: pair[1].bool))
            }
            let id = c.change[0].string
            let moved = try StarPlacement.position(for: id, starred: c.change[1].bool, open: items)
            let after = items.map { $0.id == id ? StarPlacement.Item(id: $0.id, position: moved ?? $0.position, starred: c.change[1].bool) : $0 }
            let order = after.sorted { ($0.position, $0.id) < ($1.position, $1.id) }.map(\.id)
            #expect(order == c.order, "\(c.name): \(order)")
        }
    }

    @Test func newAtTopFixtures() throws {
        let fixtures = try Fixtures.load("star_position.json", as: StarPlacementFixtures.self)
        for c in fixtures.new_at_top {
            var position: String? = nil
            var items: [StarPlacement.Item] = []
            for pair in c.tasks {
                position = try FractionalIndex.keyAfter(position)
                items.append(.init(id: pair[0].string, position: position!, starred: pair[1].bool))
            }
            let new = try StarPlacement.newAtTop(starred: c.starred, open: items, first: items.first?.position)
            let order = (items + [.init(id: "new", position: new, starred: c.starred)]).sorted { ($0.position, $0.id) < ($1.position, $1.id) }.map(\.id)
            #expect(order == c.order, "\(c.name): \(order)")
        }
    }

    /// Through the engine (every add field): shared order, and my own in a list I've sorted by hand.
    @Test func newToDosGoAfterTheStarredOnes() async throws {
        let store = try Store()
        try store.setMeta("user_id", "me")
        let engine = try SyncEngine(store: store, transport: NoServer(), userID: "me")
        let list = try await engine.createList(title: "Trip")
        for title in ["Bravo", "Alpha"] { _ = try await engine.createTask(listID: list.id, title: title, atTop: true) }
        func shared() throws -> [String] { try store.tasks(inList: list.id).map(\.title) }
        func mine() throws -> [String] { try store.sortedTasks(inList: list.id).map(\.title) }
        #expect(try shared() == ["Alpha", "Bravo"])
        _ = try await engine.createTask(listID: list.id, title: "Star", starred: true, atTop: true)
        _ = try await engine.createTask(listID: list.id, title: "New", atTop: true)
        #expect(try shared() == ["Star", "New", "Alpha", "Bravo"])
        // Bottom stays the bottom.
        _ = try await engine.createTask(listID: list.id, title: "Last", atTop: false)
        #expect(try shared() == ["Star", "New", "Alpha", "Bravo", "Last"])

        // Sorted by hand, with a starred one moved to the end of my order and one to the top.
        try await engine.setSort(listID: list.id, "manual")
        let star = try store.tasks(inList: list.id).first { $0.title == "Alpha" }!
        try await engine.updateTask(star.id) { $0.starred = true }
        #expect(try mine() == ["Alpha", "Star", "New", "Bravo", "Last"])
        _ = try await engine.createTask(listID: list.id, title: "Mine", atTop: true)
        #expect(try mine() == ["Alpha", "Star", "Mine", "New", "Bravo", "Last"])
        _ = try await engine.createTask(listID: list.id, title: "Starry", starred: true, atTop: true)
        #expect(try mine() == ["Starry", "Alpha", "Star", "Mine", "New", "Bravo", "Last"])
    }
}

/// Starring through the engine (every star button in the apps) moves the to-do.
@Suite struct StarringMovesTests {
    @Test func starAndUnstarThroughTheEngine() async throws {
        let store = try Store()
        try store.setMeta("user_id", "me")
        let engine = try SyncEngine(store: store, transport: NoServer(), userID: "me")
        let list = try await engine.createList(title: "Trip")
        var ids: [String: String] = [:]
        for title in ["Alpha", "Bravo", "Charlie"] { ids[title] = try await engine.createTask(listID: list.id, title: title, atTop: false).id }
        func order() throws -> [String] { try store.tasks(inList: list.id).map(\.title) }

        let first = try order()
        #expect(first == ["Alpha", "Bravo", "Charlie"], "\(first)")
        try await engine.updateTask(ids["Charlie"]!) { $0.starred = true }
        #expect(try order() == ["Charlie", "Alpha", "Bravo"])
        try await engine.updateTask(ids["Bravo"]!) { $0.starred = true }
        #expect(try order() == ["Bravo", "Charlie", "Alpha"])
        // Unstarring Bravo: just after Charlie, the starred one left at the top.
        try await engine.updateTask(ids["Bravo"]!) { $0.starred = false }
        #expect(try order() == ["Charlie", "Bravo", "Alpha"])
        // Other changes don't move it.
        try await engine.updateTask(ids["Alpha"]!) { $0.title = "Alpha!" }
        #expect(try order() == ["Charlie", "Bravo", "Alpha!"])
    }
}

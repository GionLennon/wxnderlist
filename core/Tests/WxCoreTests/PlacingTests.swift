import Testing
@testable import WxCore

/// Moving between two items that ended up with one position (two devices adding at
/// the end at once) put the moved one after both: nothing fits between equal keys.
@Suite struct PlacingTests {
    /// The order as drawn after the move: by key, then id (as the store sorts).
    func drawn(_ ordered: [(id: String, key: String)], moving id: String, _ result: (key: String, respaced: [(id: String, key: String)])) -> [String] {
        var keys = Dictionary(uniqueKeysWithValues: ordered.map { ($0.id, $0.key) })
        for r in result.respaced { keys[r.id] = r.key }
        keys[id] = result.key
        return keys.sorted { ($0.value, $0.key) < ($1.value, $1.key) }.map(\.key)
    }

    @Test func betweenTwoWithOneKeyItLandsBetweenThem() throws {
        let ordered = [(id: "a", key: "a0"), (id: "b", key: "a1"), (id: "c", key: "a1"), (id: "d", key: "a2"), (id: "x", key: "a3")]
        let after = try SyncEngine.placing(.after("b"), moving: "x", among: ordered)
        #expect(drawn(ordered, moving: "x", after) == ["a", "b", "x", "c", "d"])
        let before = try SyncEngine.placing(.before("c"), moving: "x", among: ordered)
        #expect(drawn(ordered, moving: "x", before) == ["a", "b", "x", "c", "d"])
        // Only the one that had to move did; the rest keep their keys.
        #expect(after.respaced.map(\.id) == ["c"])
    }

    @Test func aRunOfEqualKeysIsSpacedApartInOrder() throws {
        let ordered = [(id: "a", key: "a1"), (id: "b", key: "a1"), (id: "c", key: "a1"), (id: "d", key: "a1"), (id: "x", key: "a0")]
        let result = try SyncEngine.placing(.after("c"), moving: "x", among: ordered)
        #expect(drawn(ordered, moving: "x", result) == ["a", "b", "c", "x", "d"])
        // Spaced keys are all different and in order.
        let keys = drawn(ordered, moving: "x", result)
        #expect(Set(keys).count == keys.count)
    }

    @Test func distinctNeighboursMoveNothingElse() throws {
        let ordered = [(id: "a", key: "a0"), (id: "b", key: "a1"), (id: "c", key: "a2")]
        let result = try SyncEngine.placing(.after("a"), moving: "c", among: ordered)
        #expect(result.respaced.isEmpty)
        #expect(drawn(ordered, moving: "c", result) == ["a", "c", "b"])
        #expect(try SyncEngine.placing(.top, moving: "c", among: ordered).respaced.isEmpty)
        #expect(try SyncEngine.placing(.bottom, moving: "a", among: ordered).respaced.isEmpty)
    }
}

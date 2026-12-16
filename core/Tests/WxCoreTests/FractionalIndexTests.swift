import Testing
@testable import WxCore

struct FractionalIndexFixture: Decodable {
    struct Case: Decodable, CustomStringConvertible {
        let a: String?
        let b: String?
        let expected: String?
        var description: String { "between(\(a ?? "nil"), \(b ?? "nil"))" }
    }
    let cases: [Case]
}

@Test func fractionalIndexMatchesSharedFixtures() throws {
    let fixture = try Fixtures.load("fractional_index.json", as: FractionalIndexFixture.self)
    for c in fixture.cases {
        let result = try? FractionalIndex.keyBetween(c.a, c.b)
        #expect(result == c.expected, "\(c)")
    }
}

@Test func repeatedInsertsStaySorted() throws {
    var keys = [try FractionalIndex.keyBetween(nil, nil)]
    // Always insert right after the first key: the worst case for key growth.
    for _ in 0..<200 {
        let next = keys.count > 1 ? keys[1] : nil
        keys.insert(try FractionalIndex.keyBetween(keys[0], next), at: 1)
    }
    #expect(keys == keys.sorted())
    #expect(Set(keys).count == keys.count)
}

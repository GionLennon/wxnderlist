import Foundation
import Testing
@testable import WxCore

/// fixtures/empty_states.json: the words the web's Wx.EmptyState shows too.
struct EmptyStateTests {
    struct Fixture: Decodable { let texts: [String: String] }

    @Test func theSameWordsAsTheFixture() throws {
        let fixture = try Fixtures.load("empty_states.json", as: Fixture.self)
        #expect(fixture.texts["inbox"] == EmptyState.inbox)
        for kind in Store.SmartList.allCases {
            #expect(fixture.texts[kind.rawValue] == EmptyState.text(for: kind), "\(kind)")
        }
        #expect(fixture.texts.count == Store.SmartList.allCases.count + 1)
    }

    @Test func anOrdinaryListHasNone() {
        #expect(EmptyState.text(isInbox: false) == nil)
        #expect(EmptyState.text(isInbox: true) == EmptyState.inbox)
    }
}

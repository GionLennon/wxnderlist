import Foundation
import Testing
@testable import WxCore

/// fixtures/starting_place.json: the same cases the web's Wx.StartingPlace passes.
struct StartingPlaceTests {
    struct Fixture: Decodable {
        struct Item: Decodable { let id: String; let is_inbox: Bool; let open: Int }
        struct Case: Decodable { let name: String; let lists: [Item]; let expect: String? }
        let cases: [Case]
    }

    @Test func aNewAccountStartsWhereItsToDosAre() throws {
        let fixture = try Fixtures.load("starting_place.json", as: Fixture.self)
        #expect(!fixture.cases.isEmpty)
        for c in fixture.cases {
            let lists = c.lists.map { StartingPlace.List(id: $0.id, isInbox: $0.is_inbox, open: $0.open) }
            #expect(StartingPlace.forNewAccount(lists) == c.expect, "\(c.name)")
        }
    }

    /// The first sync brings a list before its to-dos: empty lists aren't the last word.
    @Test func itKeepsLookingUntilSomeListHasToDos() {
        func lists(inbox: Int, welcome: Int?) -> [StartingPlace.List] {
            [.init(id: "inbox", isInbox: true, open: inbox)] + (welcome.map { [.init(id: "welcome", isInbox: false, open: $0)] } ?? [])
        }
        #expect(!StartingPlace.isFinal([]))
        #expect(!StartingPlace.isFinal(lists(inbox: 0, welcome: nil)))
        #expect(!StartingPlace.isFinal(lists(inbox: 0, welcome: 0)))
        #expect(StartingPlace.isFinal(lists(inbox: 0, welcome: 5)))
        #expect(StartingPlace.isFinal(lists(inbox: 1, welcome: nil)))
    }
}

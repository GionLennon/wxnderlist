import Foundation
import Testing
@testable import WxCore

/// The icons and colours a list or folder can have, and searching them in English and German.
struct ListIconsTests {
    struct Fixture: Decodable {
        struct Colour: Decodable { let key: String; let hex: String }
        struct Icon: Decodable { let name: String; let path: String }
        let colors: [Colour]
        let icons: [Icon]
    }
    struct SearchCases: Decodable {
        struct Case: Decodable {
            let query: String
            let first: String?
            let contains: [String]?
            let none: Bool?
            let all: Bool?
        }
        let cases: [Case]
    }

    @Test func theDataIsTheFixtures() throws {
        let f = try Fixtures.load("list-icons.json", as: Fixture.self)
        #expect(ListIcons.all.map(\.name) == f.icons.map(\.name))
        #expect(ListIcons.all.map(\.path) == f.icons.map(\.path))
        #expect(ListIcons.colorKeys.map(\.key) == f.colors.map(\.key))
        #expect(ListIcons.colorKeys.map(\.hex) == f.colors.map(\.hex))
    }

    @Test func everyIconIsMadeOfMoveLineCurveClose() {
        for icon in ListIcons.all {
            let letters = Set(icon.path.filter(\.isLetter))
            #expect(letters.isSubset(of: ["M", "L", "C", "Z"]), "\(icon.name)")
            #expect(!icon.titleDE.isEmpty && !icon.keywordsDE.isEmpty, "\(icon.name)")
        }
    }

    @Test func searchFindsEnglishAndGermanWordsWithSlips() throws {
        for c in try Fixtures.load("list-icon-search.json", as: SearchCases.self).cases {
            let found = ListIcons.search(c.query).map(\.name)
            if let first = c.first { #expect(found.first == first, "\(c.query): \(found.prefix(3))") }
            if let contains = c.contains { for n in contains { #expect(found.contains(n), "\(c.query) → \(n)") } }
            if c.none == true { #expect(found.isEmpty, "\(c.query): \(found.prefix(3))") }
            if c.all == true { #expect(found.count == ListIcons.all.count) }
        }
    }

    @Test func validity() {
        #expect(ListIcons.isValid(icon: nil) && ListIcons.isValid(icon: "cat") && !ListIcons.isValid(icon: "nope"))
        #expect(ListIcons.isValid(color: "teal") && !ListIcons.isValid(color: "#fff"))
        #expect(ListIcons.hex(forColor: "red") == "#EF4444")
    }
}

/// Setting a list's or folder's look on the phone.
struct ListLookTests {
    @Test func iconAndColourAreSavedAndTakenAway() async throws {
        let store = try Store()
        try store.setMeta("user_id", "me")
        let engine = try SyncEngine(store: store, transport: NoServer(), userID: "me")
        let list = try await engine.createList(title: "Home")
        try await engine.setListLook(list.id, icon: "house", color: "teal")
        var saved = try store.lists().first { $0.id == list.id }
        #expect(saved?.icon == "house" && saved?.color == "teal")
        try await engine.setListLook(list.id, icon: "nope", color: "teal")  // not offered: nothing changes
        try await engine.setListLook(list.id, icon: nil, color: nil)
        saved = try store.lists().first { $0.id == list.id }
        #expect(saved?.icon == nil && saved?.color == nil)
    }
}

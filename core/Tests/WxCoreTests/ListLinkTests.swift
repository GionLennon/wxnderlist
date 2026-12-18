import Foundation
import Testing
@testable import WxCore

@Suite struct ListLinkTests {
    struct Vectors: Decodable {
        struct Build: Decodable { let id: String; let link: String; let web_path: String }
        struct Parse: Decodable { let input: String; let id: String? }
        let build: [Build]
        let parse: [Parse]
    }

    let vectors = try! Fixtures.load("list_links.json", as: Vectors.self)

    @Test func builds() {
        for c in vectors.build {
            #expect(ListLink.string(for: c.id) == c.link)
            #expect(ListLink.webPath(for: c.id) == c.web_path)
            #expect(ListLink.id(from: c.link) == c.id)
            #expect(ListLink.isListLink(ListLink.url(for: c.id)))
            #expect(!ListLink.isListLink(TaskLink.url(for: c.id)))
        }
    }

    @Test func parses() {
        for c in vectors.parse { #expect(ListLink.id(from: c.input) == c.id, "\(c.input.debugDescription)") }
    }

    /// Wherever `wx` and its MCP tools take a list, they take its link: exactly that list.
    @Test func aLinkFindsTheList() {
        let id = vectors.build[0].id
        let lists = [ListRecord(id: id, revision: 1, title: "Trip", position: "a0"), ListRecord(id: "0193a5b2-0000-7000-8000-000000000001", revision: 1, title: "Home", position: "a1")]
        func find(_ q: String) -> [String] { ListLookup.find(q, in: lists) { $0.hasPrefix($1) || $0.hasSuffix($1) }.matches.map(\.title) }
        #expect(find("wx://list/\(id)") == ["Trip"])
        #expect(find("https://wx.example.com/app/lists/\(id)") == ["Trip"])
        #expect(find("wx://list/0193a5b2-0000-7000-8000-00000000000f") == [])
    }
}

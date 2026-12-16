import Foundation
import Testing
@testable import WxCore

struct CommentTextTests {
    struct Fixture: Decodable {
        struct SpanCase: Decodable, Equatable {
            let text: String
            var bold: Bool? = nil
            var italic: Bool? = nil
            var code: Bool? = nil
            var link: String? = nil
        }
        struct Case: Decodable {
            let name: String
            let text: String
            let spans: [SpanCase]
            let plain: String
        }
        let cases: [Case]
    }

    static func shape(_ s: CommentText.Span) -> Fixture.SpanCase {
        Fixture.SpanCase(text: s.text, bold: s.bold ? true : nil, italic: s.italic ? true : nil, code: s.code ? true : nil, link: s.link)
    }

    static let fixture: Fixture = { try! Fixtures.load("comment_text.json", as: Fixture.self) }()

    @Test func spansMatchTheSharedFixture() {
        #expect(Self.fixture.cases.count > 40)
        for c in Self.fixture.cases {
            #expect(CommentText.spans(c.text).map(Self.shape) == c.spans, "\(c.name)")
            #expect(CommentText.plain(c.text) == c.plain, "\(c.name)")
            #expect(c.spans.map(\.text).joined() == c.plain, "\(c.name): the fixture's spans join to its plain text")
        }
    }

    /// Text with no marks shows exactly as typed, links or not.
    @Test func textWithoutMarksShowsAsTyped() {
        for c in Self.fixture.cases where !c.text.contains(where: { "*_`[".contains($0) }) {
            #expect(CommentText.plain(c.text) == c.text, "\(c.name)")
        }
    }

    /// No span is empty, and neighbours always differ in style (they're merged).
    @Test func spansAreMergedAndNeverEmpty() {
        for c in Self.fixture.cases {
            let spans = CommentText.spans(c.text)
            #expect(spans.allSatisfy { !$0.text.isEmpty }, "\(c.name)")
            for (a, b) in zip(spans, spans.dropFirst()) { #expect(!a.sameStyle(b), "\(c.name)") }
        }
    }

    #if canImport(Darwin)
    @Test func attributedCarriesLinksAndStyles() {
        let a = CommentText.attributed("see **this** at https://example.com and `x`")
        #expect(String(a.characters) == "see this at https://example.com and x")
        let runs = a.runs.map { (String(a[$0.range].characters), $0.link, $0.inlinePresentationIntent) }
        #expect(runs.contains { $0.0 == "this" && $0.2 == .stronglyEmphasized && $0.1 == nil })
        #expect(runs.contains { $0.0 == "https://example.com" && $0.1 == URL(string: "https://example.com") })
        #expect(runs.contains { $0.0 == "x" && $0.2 == .code })
        #expect(runs.contains { $0.0 == "see " && $0.1 == nil && $0.2 == nil })
    }
    #endif
}

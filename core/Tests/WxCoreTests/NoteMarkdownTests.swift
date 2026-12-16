import Foundation
import Testing
@testable import WxCore

struct NoteMarkdownTests {
    struct Fixture: Decodable {
        struct SpanCase: Decodable, Equatable {
            let text: String
            var bold: Bool? = nil
            var italic: Bool? = nil
            var code: Bool? = nil
            var link: String? = nil
        }
        struct BlockCase: Decodable, Equatable {
            let kind: String
            let line: Int
            let indent: Int
            var level: Int? = nil
            var checked: Bool? = nil
            var number: String? = nil
            let spans: [SpanCase]
        }
        struct Case: Decodable {
            let name: String
            let text: String
            let blocks: [BlockCase]
        }
        let cases: [Case]
    }

    /// A block as the fixture writes it (only what's on).
    static func shape(_ b: NoteMarkdown.Block) -> Fixture.BlockCase {
        Fixture.BlockCase(
            kind: b.kind.rawValue, line: b.line, indent: b.indent,
            level: b.kind == .heading ? b.level : nil,
            checked: b.kind == .check ? b.checked : nil,
            number: b.kind == .number ? b.number : nil,
            spans: b.spans.map { s in
                Fixture.SpanCase(text: s.text, bold: s.bold ? true : nil, italic: s.italic ? true : nil, code: s.code ? true : nil, link: s.link)
            })
    }

    @Test func blocksMatchTheSharedFixture() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../fixtures/note_markdown.json")
        let fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
        for c in fixture.cases {
            #expect(NoteMarkdown.blocks(c.text).map(Self.shape) == c.blocks, "\(c.name)")
        }
    }

    @Test func toggleChecksOnlyThatLine() {
        let text = "# Trip\n- [ ] socks\n  * [X] hat\nnotes"
        #expect(NoteMarkdown.toggle(text, line: 1) == "# Trip\n- [x] socks\n  * [X] hat\nnotes")
        #expect(NoteMarkdown.toggle(text, line: 2) == "# Trip\n- [ ] socks\n  * [ ] hat\nnotes")
        #expect(NoteMarkdown.toggle(text, line: 0) == text)
        #expect(NoteMarkdown.toggle(text, line: 9) == text)
    }
}

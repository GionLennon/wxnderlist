import Foundation
import Testing
@testable import WxCore

/// The page as one run of text (PageFlat): fixtures/page_selection.json, and the places in it.
@Suite struct PageFlatTests {
    struct Case: Decodable {
        let name: String
        let page: [String]
        let `do`: String
        let after: [String]?
        let deleted: [String]?
        let markdown: String?
    }

    struct File: Decodable { let cases: [Case] }

    static let cases: [Case] = (try? Fixtures.load("page_selection.json", as: File.self).cases) ?? []

    @Test func theFixturesHaveCases() { #expect(Self.cases.count >= 10) }

    @Test(arguments: cases.map(\.name)) func selection(_ name: String) throws {
        let c = try #require(Self.cases.first { $0.name == name })
        let (lines, caret, end) = PageKeysTests.parseSelection(c.page)
        let stop = try #require(end, "\(name): no ‖")
        let from = PageFlat.index(of: caret, in: lines), to = PageFlat.index(of: stop, in: lines)
        let range = NSRange(location: from, length: to - from)
        if c.do == "copy" {
            #expect(PageFlat.markdown(range, of: lines, children: PageChildren()) == c.markdown, "\(name)")
            return
        }
        let state = PageKeys.State(lines: lines, caret: caret)
        var n = 0
        let newID = { () -> String in n += 1; return "n\(n)" }
        let edit: PageFlat.Edit = switch c.do {
        case "backspace": PageFlat.backspace(range, in: state, newID: newID)
        case "return": PageFlat.replace(range, with: "\n", in: state, newID: newID)
        default:
            c.do.hasPrefix("type:") ? PageFlat.replace(range, with: String(c.do.dropFirst(5)), in: state, newID: newID)
                : PageFlat.replace(range, with: String(c.do.dropFirst(6)), in: state, newID: newID)
        }
        let (want, wantCaret) = PageKeysTests.parse(c.after ?? [])
        var wantNames: [String: String] = [:], wantRows: [String: String] = [:]
        var gotNames: [String: String] = [:], gotRows: [String: String] = [:]
        #expect(PageKeysTests.render(edit.state.lines, caret: edit.state.caret, names: &gotNames, rows: &gotRows)
                == PageKeysTests.render(want, caret: wantCaret, names: &wantNames, rows: &wantRows), "\(name)")
        let removed = PageKeys.removedRows(from: lines, to: edit.state.lines).map(\.ref)
        #expect(Set(removed) == Set((c.deleted ?? []).map { "row-" + $0 }), "\(name): rows deleted")
        #expect(!edit.plain, "\(name): a change across lines isn't the text view's own")
    }

    @Test func placesAndCaretsMapBothWays() {
        let lines: [PageKeys.Line] = [.text("Intro", block: "a"), PageKeys.Line(block: "d", kind: .divider), .subtask("Pack", ref: "r", block: "s"), .text("", block: "b")]
        #expect(PageFlat.string(lines) == "Intro\n\u{FFFC}\nPack\n")
        #expect(PageFlat.starts(lines) == [0, 6, 8, 13])
        for i in 0...13 {
            #expect(PageFlat.index(of: PageFlat.caret(at: i, in: lines), in: lines) == i)
        }
        // A newline's place is the end of the line before it; the object is before (0) or after (1).
        #expect(PageFlat.caret(at: 5, in: lines) == PageKeys.Caret(line: 0, offset: 5))
        #expect(PageFlat.caret(at: 7, in: lines) == PageKeys.Caret(line: 1, offset: 1))
        #expect(PageFlat.caret(at: 99, in: lines) == PageKeys.Caret(line: 3, offset: 0))
    }

    /// Letters typed among words are the text view's own (it types them as they are, so
    /// autocorrection and other languages' keyboards work); what the page makes is not.
    @Test func whatTheTextViewTypesItself() {
        let state = PageKeys.State(lines: [.text("Hello", block: "a"), .subtask("Pack", ref: "r", block: "s")], caret: PageKeys.Caret(line: 0, offset: 0))
        let typed = PageFlat.replace(NSRange(location: 5, length: 0), with: "!", in: state)
        #expect(typed.plain)
        #expect(typed.state.lines[0].text == "Hello!")
        let word = PageFlat.replace(NSRange(location: 6, length: 4), with: "Pick", in: state)
        #expect(word.plain)
        #expect(word.state.lines[1].text == "Pick")
        #expect(word.state.lines[1].kind == .subtask)
        #expect(!PageFlat.replace(NSRange(location: 5, length: 0), with: "\n", in: state).plain)
        #expect(PageFlat.backspace(NSRange(location: 3, length: 0), in: state).plain)
        // Backspace at a subtask's start makes it writing again: the page's.
        #expect(!PageFlat.backspace(NSRange(location: 6, length: 0), in: state).plain)
        // Typing a space after "-" makes a list item: the page's.
        let dash = PageKeys.State(lines: [.text("-", block: "a")], caret: .init(line: 0, offset: 1))
        #expect(!PageFlat.replace(NSRange(location: 1, length: 0), with: " ", in: dash).plain)
    }
}

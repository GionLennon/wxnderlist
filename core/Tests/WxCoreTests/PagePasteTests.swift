import Foundation
import Testing
@testable import WxCore

@Suite struct PagePasteTests {
    let messagesPath = "file:///var/mobile/Library/SMS/Attachments/ec/12/0E49/PNG%20image.png"

    @Test func aPictureFromMessagesIsThePictureNotItsPath() {
        #expect(PagePaste.decide(hasImage: true, urls: [URL(string: messagesPath)!], text: messagesPath) == .picture)
        #expect(PagePaste.decide(hasImage: true, urls: [], text: messagesPath) == .picture)
    }

    @Test func aFileAddressAloneIsThatFile() {
        let url = URL(string: messagesPath)!
        #expect(PagePaste.decide(hasImage: false, urls: [], text: messagesPath) == .files([url]))
        #expect(PagePaste.decide(hasImage: false, urls: [url], text: nil) == .files([url]))
    }

    @Test func aPictureFromAWebPageIsThePicture() {
        #expect(PagePaste.decide(hasImage: true, urls: [URL(string: "https://example.com/a.png")!], text: "https://example.com/a.png") == .picture)
        #expect(PagePaste.decide(hasImage: true, urls: [], text: nil) == .picture)
    }

    @Test func wordsWithAPictureAreWords() {
        // Rich text copied from a page can carry a picture of itself: the words are what's meant.
        #expect(PagePaste.decide(hasImage: true, urls: [], text: "Grout the bathroom") == .text("Grout the bathroom"))
    }

    @Test func textAndWebAddressesAreTyped() {
        #expect(PagePaste.decide(hasImage: false, urls: [], text: "hello") == .text("hello"))
        #expect(PagePaste.decide(hasImage: false, urls: [URL(string: "https://example.com")!], text: "https://example.com") == .text("https://example.com"))
        #expect(PagePaste.decide(hasImage: false, urls: [], text: nil) == .nothing)
    }
}

/// Where pasted files go on a page (PageKeys `.files`).
@Suite struct PagePasteFilesTests {
    /// "b1 one" lines; `at` is the caret. Back as "text", "bold text*" and "[ref]", with "|" on the caret's line.
    func paste(_ refs: [String], _ lines: [PageKeys.Line], line: Int, offset: Int = 0) -> [String] {
        var n = 0
        let state = PageKeys.State(lines: lines, caret: .init(line: line, offset: offset))
        guard case .changed(let change) = PageKeys.press(.files(refs), state, newID: { n += 1; return "new\(n)" }) else { return [] }
        // What's written is what's shown: through blocks and back.
        let blocks = PageKeys.blocks(change.state.lines)
        #expect(blocks.filter { $0.kind == .file }.compactMap(\.ref) == refs)
        #expect(Set(blocks.map(\.id)).count == blocks.count)
        return change.state.lines.enumerated().map { i, l in
            (i == change.state.caret.line ? "|" : "") + (l.kind == .file ? "[\(l.ref!)]" : l.text) + (l.marks.isEmpty ? "" : "*")
        }
    }

    @Test func anEmptyLineBecomesTheFile() {
        #expect(paste(["a"], [.text("one", block: "b"), .text("", block: "b"), .text("two", block: "b")], line: 1) == ["one", "[a]", "|two"])
        #expect(paste(["a"], [.text("", block: "end")], line: 0) == ["[a]", "|"])
    }

    @Test func afterALineWithWordsItGoesBelowIt() {
        #expect(paste(["a"], [.text("one", block: "b"), .text("two", marks: [PageMark(.bold, 0, 3)], block: "b")], line: 0, offset: 1) == ["one", "[a]", "|two*"])
        #expect(paste(["a"], [.text("one", block: "b")], line: 0, offset: 3) == ["one", "[a]", "|"])
        #expect(paste(["a"], [.subtask("buy", ref: "s", block: "b"), .text("two", block: "c")], line: 0) == ["buy", "[a]", "|", "two"])
    }

    @Test func severalKeepTheirOrder() {
        #expect(paste(["a", "b"], [.text("one", block: "b"), .text("two", block: "b")], line: 0) == ["one", "[a]", "[b]", "|two"])
    }

    @Test func noFilesChangeNothing() {
        #expect(PageKeys.press(.files([]), .init(lines: [.text("one", block: "b")], caret: .init(line: 0, offset: 0))) == .plain)
    }
}

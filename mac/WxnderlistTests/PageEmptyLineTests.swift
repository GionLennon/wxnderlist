import AppKit
import Testing
import WxCore
@testable import Wxnderlist

/// The page's empty last line (a line made something, with nothing typed on it yet) and the hint.
@MainActor @Suite struct PageEmptyLineTests {
    @Test func aQuoteShowsItsBarNotANumber() {
        // "> " on a new line, or Return in a quote: the line waiting for writing is a quote's.
        #expect(PageEditor.emptyLineMark(.text(.quote)) == .quoteBar)
        #expect(PageEditor.emptyLineMark(.text(.number)) == .number)
        #expect(PageEditor.emptyLineMark(.text(.bullet)) == .bullet)
        #expect(PageEditor.emptyLineMark(.subtask(ref: UUIDv7.generate())) == .box)
        #expect(PageEditor.emptyLineMark(.text()) == nil)
        #expect(PageEditor.emptyLineMark(.text(.heading)) == nil)
        #expect(PageEditor.emptyLineMark(nil) == nil)
    }

    private func hint(_ page: [PageKeys.Line] = [], leftovers: [PageBlock.Kind] = [], typing: Int = 0, lastLine: PageEditor.ParagraphInfo? = nil) -> Bool {
        PageEditor.hintShows(page: page, leftovers: leftovers, typing: typing, lastLine: lastLine)
    }

    @Test func theHintGoesOnceALineIsMadeSomething() {
        #expect(hint())
        #expect(hint(lastLine: .text()))
        // "- " on an empty page: a bullet with nothing after it yet, and no hint over it.
        #expect(!hint(lastLine: .text(.bullet)))
        #expect(!hint(lastLine: .text(.quote)))
        #expect(!hint(lastLine: .subtask(ref: UUIDv7.generate())))
        #expect(!hint(typing: 1))
    }

    /// As fixtures/pages.json's `hints`, from what the Mac's text view holds.
    @Test func theHintIsUnderAFileAddedFirst() {
        let file = PageKeys.Line(block: "f", kind: .file)
        #expect(hint(leftovers: [.file, .link]))
        #expect(hint([file]))
        #expect(hint([.text("", block: "a"), file, .text("", block: "b")], lastLine: .text()))
        #expect(!hint([.text("Tickets", block: "a"), file]))
        #expect(!hint([.text("Tickets", block: "a")], leftovers: [.file]))
        #expect(!hint(leftovers: [.file, .subtask]))
        #expect(!hint([PageKeys.Line(block: "d", kind: .divider)]))
    }

    /// Return on an empty page, then ↑: the caret on the
    /// first line, the hint on the second. The hint is only ever on the caret's line.
    @Test func theHintIsNeverOnAnotherLineThanTheCaret() {
        let blank = PageKeys.Line.text("", block: "a")
        #expect(hint([blank, .text("", block: "b")], lastLine: .text()))
        #expect(!PageEditor.hintShows(page: [blank, .text("", block: "b")], leftovers: [], typing: 0, lastLine: .text(), caretOnHintLine: false))
        #expect(!PageEditor.hintShows(page: [], leftovers: [.file], typing: 0, lastLine: nil, caretOnHintLine: false))
    }

    /// Return on an empty page: the new line stays at the save's refresh (empty lines aren't
    /// saved) while you're on the page.
    @Test func emptyLinesTypedOnAnEmptyPageAreKept() {
        #expect(PageEditor.onlyEmptyLines("\n"))
        #expect(PageEditor.onlyEmptyLines("\n\n"))
        #expect(!PageEditor.onlyEmptyLines(""))
        #expect(!PageEditor.onlyEmptyLines("\nh"))
        #expect(!PageEditor.onlyEmptyLines("\u{FFFC}\n"))
    }

    /// Everything deleted (⌘A, Delete): an empty page is one line, with no line below it for the hint.
    @Test func anEmptyPageIsOneWritingPlace() {
        func places(empty: Bool = true, block: Bool = false, leftovers: Bool = false, focused: Bool) -> [Bool] {
            let p = PageEditor.writingPlaces(pageEmpty: empty, endsWithBlock: block, leftovers: leftovers, pageFocused: focused)
            return [p.page, p.end]
        }
        #expect(places(focused: false) == [false, true])
        #expect(places(focused: true) == [true, false])
        // Children drawn after it: the end is after them.
        #expect(places(leftovers: true, focused: true) == [true, true])
        #expect(places(leftovers: true, focused: false) == [false, true])
        // Writing on the page: the page alone; a page ending with a file: the end after it.
        #expect(places(empty: false, focused: false) == [true, false])
        #expect(places(empty: false, block: true, focused: true) == [true, true])
    }

    /// The hint sits where typed writing goes: the line's height and the spacing above lines after
    /// the first count, not only the inset.
    @Test func theHintIsOnTheBaselineOfWhatsTypedThere() throws {
        func attrs() -> [NSAttributedString.Key: Any] {
            let font = NSFont.systemFont(ofSize: 14)
            return [.font: font, .paragraphStyle: PageEditor.paragraphStyle(.text()), .pageKind: "text", .pageBlock: "a",
                    .baselineOffset: DetailLayout.baselineOffset(font, line: PageEditor.lineHeight(.text()))]
        }
        for before in ["", "hello\n", "one\ntwo\n\n"] {
            let storage = NSTextStorage(attributedString: NSAttributedString(string: before, attributes: attrs()))
            let view = PageEditor.makeTextView(storage)
            view.frame.size.width = 400
            let hint = PageEditor.emptyLineBaseline(view, attributes: attrs())
            // Type there, in the real view: its baseline is the hint's.
            storage.append(NSAttributedString(string: "W", attributes: attrs()))
            let layout = try #require(view.layoutManager)
            layout.ensureLayout(for: try #require(view.textContainer))
            let glyph = layout.glyphIndexForCharacter(at: storage.length - 1)
            let typed = view.textContainerOrigin.y + layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY + layout.location(forGlyphAt: glyph).y
            #expect(abs(hint - typed) < 0.01, "after \(before.debugDescription): hint \(hint), typed \(typed)")
            #expect(hint > PageTextView.inset.height + 10, "a baseline, not a top: \(hint)")
        }
    }
}

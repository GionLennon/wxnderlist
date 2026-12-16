import AppKit
import Testing
import WxCore
@testable import Wxnderlist

/// The page's subtask rows, measured as TextKit lays them out (no window needed):
/// every row one height with its text in the middle, typed in or not, last or not,
/// and the empty line you're about to type a subtask in the same as a typed one.
@MainActor @Suite struct PageRowTests {
    typealias Info = PageEditor.ParagraphInfo

    /// The page's text as the editor builds it: a paragraph per line, each with
    /// its block's paragraph style. `typing`: the empty last line's look.
    struct Page {
        let storage = NSTextStorage()
        let layout = PageLayoutManager()
        let container = NSTextContainer(size: NSSize(width: 400, height: CGFloat.greatestFiniteMagnitude))
        let view: NSTextView

        init(_ lines: [(String, Info)], endsWithNewline: Bool = false, typing: Info? = nil) {
            layout.addTextContainer(container)
            storage.addLayoutManager(layout)
            view = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 600), textContainer: container)
            for (i, (text, info)) in lines.enumerated() {
                let last = i == lines.count - 1
                storage.append(NSAttributedString(string: text + (last && !endsWithNewline ? "" : "\n"), attributes: Self.attributes(info)))
            }
            if let typing { view.typingAttributes = Self.attributes(typing) }
            view.setSelectedRange(NSRange(location: storage.length, length: 0))
            layout.ensureLayout(for: container)
        }

        static func attributes(_ info: Info) -> [NSAttributedString.Key: Any] {
            let font = NSFont.systemFont(ofSize: 14)
            return [.font: font, .paragraphStyle: PageEditor.paragraphStyle(info), .pageKind: info.kind.rawValue, .pageBlock: info.block,
                    .baselineOffset: DetailLayout.baselineOffset(font, line: PageEditor.lineHeight(info))]
        }

        /// The ranges of line `i` (without and with its newline).
        func line(_ i: Int) -> (range: NSRange, enclosing: NSRange) {
            let text = storage.string as NSString
            var out: [(NSRange, NSRange)] = []
            text.enumerateSubstrings(in: NSRange(location: 0, length: text.length), options: [.byParagraphs, .substringNotRequired]) { _, r, e, _ in out.append((r, e)) }
            return out[i]
        }

        func box(_ i: Int) -> NSRect? {
            let (range, enclosing) = line(i)
            return layout.subtaskRowBox(range: range, enclosing: enclosing)
        }

        /// The empty last line's box (where the next subtask is typed).
        var endBox: NSRect? {
            let end = NSRange(location: storage.length, length: 0)
            return layout.subtaskRowBox(range: end, enclosing: end)
        }

        /// Where line `i`'s text sits (its glyphs' line height, ascender to descender).
        func text(_ i: Int) -> NSRect {
            let glyphs = layout.glyphRange(forCharacterRange: line(i).range, actualCharacterRange: nil)
            return layout.boundingRect(forGlyphRange: glyphs, in: container)
        }
    }

    static let subtask = { Info.subtask(ref: UUIDv7.generate()) }
    static let text = { Info.text() }

    @Test func everyRowIsOneHeightWithItsTextInTheMiddle() throws {
        let page = Page([("OK, I am trying the new detail page here.", Self.text()), ("Adding a subtask", Self.subtask()),
                         ("Second subtask", Self.subtask()), ("", Self.text()), ("Bullets", Info.text(.bullet))])
        let a = try #require(page.box(1)), b = try #require(page.box(2))
        #expect(a.height == b.height)
        for i in [1, 2] {
            let box = try #require(page.box(i)), text = page.text(i)
            #expect(abs(box.midY - text.midY) <= 0.5, "line \(i): text at \(text), box \(box)")
        }
    }

    @Test func theLastRowIsTheSameAsOneInTheMiddle() throws {
        // The last row has no paragraph spacing after it: its room has to be added, or its text sits low.
        let page = Page([("Intro", Self.text()), ("Adding a subtask", Self.subtask()), ("Second subtask", Self.subtask())])
        let middle = try #require(page.box(1)), last = try #require(page.box(2))
        #expect(middle.height == last.height, "middle \(middle), last \(last), texts \(page.text(1)) \(page.text(2))")
        #expect(abs(last.midY - page.text(2).midY) <= 0.5)
    }

    @Test func theEmptyLineForTheNextSubtaskIsTheSameAsATypedOne() throws {
        // An empty row is as tall as it is once typed in.
        let next = Self.subtask()
        let page = Page([("Intro", Self.text()), ("Adding a subtask", Self.subtask())], endsWithNewline: true, typing: next)
        let typed = try #require(page.box(1)), empty = try #require(page.endBox)
        #expect(typed.height == empty.height, "typed \(typed), empty \(empty)")
        let after = Page([("Intro", Self.text()), ("Adding a subtask", Self.subtask()), ("S", next)])
        #expect(try #require(after.box(2)) == empty, "typing the first letter moves the row")
    }

    @Test func theEmptyLineStaysPutWhenTheCaretMovesAway() throws {
        // TextKit sizes an empty last line from where the caret is; the row mustn't follow it.
        let page = Page([("Intro", Self.text()), ("Adding a subtask", Self.subtask())], endsWithNewline: true, typing: Self.subtask())
        let before = try #require(page.endBox)
        page.view.setSelectedRange(NSRange(location: 1, length: 0))
        page.view.typingAttributes = Page.attributes(Info.text(.heading))
        page.layout.ensureLayout(for: page.container)
        #expect(try #require(page.endBox) == before)
    }

    @Test func anEmptySubtaskInTheMiddleIsTheSameHeight() throws {
        let page = Page([("Adding a subtask", Self.subtask()), ("", Self.subtask()), ("Third", Self.subtask())])
        let typed = try #require(page.box(0)), empty = try #require(page.box(1))
        #expect(typed.height == empty.height)
    }

    @Test func rowsTouchAndClearTheWritingAround() throws {
        let page = Page([("Intro", Self.text()), ("One", Self.subtask()), ("Two", Self.subtask()), ("After", Self.text())])
        let one = try #require(page.box(1)), two = try #require(page.box(2))
        // Set like list items: rows touch (no background, so nothing shows between them).
        #expect(two.minY == one.maxY)
        #expect(one.minY >= page.text(0).maxY, "the row covers the writing above")
        #expect(two.maxY <= page.text(3).minY, "the row covers the writing below")
    }

    @Test func aLongSubtasksBoxIsOnItsFirstLine() throws {
        // A title on three lines: its box is level with the first line; a one-line row's is in its middle.
        let long = "On mobile we need the selection to have our custom buttons in the iOS menu along with cut, copy, paste and the rest of them"
        let page = Page([("Short one", Self.subtask()), (long, Self.subtask())])
        let one = try #require(page.box(0)), three = try #require(page.box(1))
        #expect(PageLayoutManager.subtaskMarkY(one) == one.midY)
        let glyphs = page.layout.glyphRange(forCharacterRange: page.line(1).range, actualCharacterRange: nil)
        let first = page.layout.lineFragmentUsedRect(forGlyphAt: glyphs.location, effectiveRange: nil)
        #expect(three.height > one.height + 30, "the long title wraps: \(three)")
        #expect(abs(PageLayoutManager.subtaskMarkY(three) - first.midY) <= 0.5, "box at \(PageLayoutManager.subtaskMarkY(three)), first line \(first)")
    }

    @Test func aSubtaskOnTheFirstLineIsntCutOffAtTheTop() throws {
        // TextKit puts no paragraph spacing before the first line: a page that opens with a subtask
        // must not draw its row above the text view's top, under the header.
        let storage = NSTextStorage()
        let view = PageEditor.makeTextView(storage)
        storage.append(NSAttributedString(string: "Rename old app name\nMake new bundle ID", attributes: Page.attributes(Self.subtask())))
        let layout = try #require(view.layoutManager as? PageLayoutManager)
        layout.ensureLayout(for: try #require(view.textContainer))
        let first = try #require(layout.subtaskRowBox(range: NSRange(location: 0, length: 19), enclosing: NSRange(location: 0, length: 20)))
        #expect(view.topExtra == PageLayoutManager.rowPad)
        // In the view: the row starts where the inset ends, as a first line of writing does.
        #expect(first.minY + view.textContainerOrigin.y == PageTextView.inset.height, "row \(first), origin \(view.textContainerOrigin)")
        // Writing first: nothing moves.
        let writing = NSTextStorage(attributedString: NSAttributedString(string: "Intro", attributes: Page.attributes(Self.text())))
        #expect(PageEditor.makeTextView(writing).topExtra == 0)
    }

    @Test func aSubtasksBoxIsInTheMiddleOfItsLineOnTheMarksColumn() throws {
        let page = Page([("Intro", Self.text()), ("One", Self.subtask())])
        let box = try #require(page.box(1))
        let mark = NSRect(x: PageEmbedDrawing.markCentre - 9, y: PageLayoutManager.subtaskMarkY(box) - 9, width: 18, height: 18)
        #expect(abs(mark.midY - page.text(1).midY) <= 0.5, "text \(page.text(1)), mark \(mark)")
        #expect(Double(PageEmbedDrawing.markCentre) == DetailDesign.markCentre)
    }
}

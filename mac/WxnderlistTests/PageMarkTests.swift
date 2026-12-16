import AppKit
import Testing
import WxCore
@testable import Wxnderlist

/// Bold, italic and underline from the format bar and ⌘B/⌘I/⌘U: on the selected writing only,
/// on unless all of it has the mark already.
@MainActor @Suite struct PageMarkTests {
    /// Lines as the page holds them: each with its block's kind ("text", "subtask", "file"…).
    func page(_ lines: [(String, PageBlock.Kind)]) -> NSMutableAttributedString {
        let out = NSMutableAttributedString()
        for (i, (text, kind)) in lines.enumerated() {
            out.append(NSAttributedString(string: text + (i < lines.count - 1 ? "\n" : ""), attributes: [.pageKind: kind.rawValue]))
        }
        return out
    }

    func marked(_ name: PageMark.Name, _ text: NSAttributedString) -> [String] {
        var out: [String] = []
        text.enumerateAttribute(.pageMark(name), in: NSRange(location: 0, length: text.length)) { value, range, _ in
            if value as? Bool == true { out.append((text.string as NSString).substring(with: range)) }
        }
        return out
    }

    @Test func marksWritingNotSubtasksOrFilesOrLineBreaks() throws {
        let text = page([("Grout by Friday", .text), ("Buy grout", .subtask), ("\u{FFFC}", .file), ("Not Monday", .text)])
        let out = try #require(PageEditor.toggled(.bold, text))
        #expect(marked(.bold, out) == ["Grout by Friday", "Not Monday"])
    }

    @Test func onUnlessAllHaveItThenOff() throws {
        let text = page([("Grout by Friday", .text)])
        text.addAttribute(.pageMark(.underline), value: true, range: NSRange(location: 0, length: 5))  // "Grout"
        #expect(!PageEditor.allMarked(.underline, text))
        let on = try #require(PageEditor.toggled(.underline, text))
        #expect(marked(.underline, on) == ["Grout by Friday"])
        #expect(PageEditor.allMarked(.underline, on))
        let off = try #require(PageEditor.toggled(.underline, on))
        #expect(marked(.underline, off).isEmpty)
    }

    @Test func otherMarksStay() throws {
        let text = page([("Grout by Friday", .text)])
        text.addAttribute(.pageMark(.italic), value: true, range: NSRange(location: 9, length: 6))  // "Friday"
        let out = try #require(PageEditor.toggled(.bold, text))
        #expect(marked(.italic, out) == ["Friday"])
        #expect(marked(.bold, out) == ["Grout by Friday"])
    }

    @Test func nothingToMarkWithoutWriting() {
        // Only subtasks and files selected: no change (the bar doesn't show for these).
        #expect(PageEditor.toggled(.bold, page([("Buy grout", .subtask), ("\u{FFFC}", .file)])) == nil)
        #expect(PageEditor.writing(in: page([("Buy grout", .subtask)])).isEmpty)
        #expect(!PageEditor.allMarked(.bold, page([("Buy grout", .subtask)])))
    }
}

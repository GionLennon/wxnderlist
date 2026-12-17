import AppKit
import WxCore
import Testing
@testable import Wxnderlist

/// A page item's mark in a list row (Figma "Text / Notes"): four lines where a to-do's
/// checkbox would be, 2 high, 5 apart, the last 13 long, inside the checkbox's 18 box.
@MainActor @Suite struct PageLinesTests {
    @Test func theLinesFillTheCheckboxBox() {
        // The row's tile is 22, centred on the checkbox: the lines sit in its 18 box (2 in).
        let rects = PageLines.rects(in: NSRect(x: 0, y: 0, width: 22, height: 22), flipped: true)
        #expect(rects == [
            NSRect(x: 2, y: 2, width: 18, height: 2),
            NSRect(x: 2, y: 7, width: 18, height: 2),
            NSRect(x: 2, y: 12, width: 18, height: 2),
            NSRect(x: 2, y: 17, width: 13, height: 2),
        ])
    }

    @Test func unflippedTheFirstLineIsStillAtTheTop() {
        let rects = PageLines.rects(in: NSRect(x: 0, y: 0, width: 22, height: 22), flipped: false)
        #expect(rects.map(\.minY) == [18, 13, 8, 3])
        #expect(rects.last?.width == 13)
    }

    @Test func thePagesBarsSitOnTheirLines() {
        // The title's line whole; "Call the framer about the big print" (35 of 50) fills 12 of the second.
        let preview = PagePreview.lines("Call the framer about the big print", title: "Framer")
        let bars = PageLines.rects(preview, in: NSRect(x: 0, y: 0, width: 22, height: 22), flipped: true)
        #expect(bars == [NSRect(x: 2, y: 2, width: 18, height: 2), NSRect(x: 2, y: 7, width: 12, height: 2)])
    }
}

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
        // The title's bar on the first line, "Call the framer" on the second, "[x] Book" on the third, dim.
        let preview = PagePreview.lines("Call the framer\n[x] Book", title: "Studio")
        let bars = PageLines.rects(preview, in: NSRect(x: 0, y: 0, width: 22, height: 22), flipped: true)
        #expect(bars.map(\.rect) == [
            NSRect(x: 2, y: 2, width: 4, height: 2),
            NSRect(x: 2, y: 7, width: 4, height: 2), NSRect(x: 8, y: 7, width: 3, height: 2), NSRect(x: 13, y: 7, width: 6, height: 2),
            NSRect(x: 2, y: 12, width: 2, height: 2), NSRect(x: 6, y: 12, width: 4, height: 2),
        ])
        #expect(bars.map(\.dim) == [false, false, false, false, true, true])
    }
}

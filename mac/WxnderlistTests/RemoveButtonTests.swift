import AppKit
import Testing
@testable import Wxnderlist

/// An attached thing's × (a link, a file) on the page: in the top-right corner of a big preview,
/// not halfway down its right edge; in the middle of a one-line row (too short for a corner).
@MainActor @Suite struct RemoveButtonTests {
    @Test func aBigPreviewsXIsInTheTopRightCorner() {
        // The page is flipped: minY is the top.
        let row = NSRect(x: 0, y: 100, width: 600, height: 330)
        let x = PageEditor.removeRect(in: row)
        #expect(x.size == NSSize(width: 24, height: 24))
        #expect(x.minY == row.minY + 8)
        #expect(x.maxX == row.maxX - 8)
    }

    @Test func aOneLineRowsXIsInTheMiddle() {
        let row = NSRect(x: 0, y: 100, width: 600, height: 34)
        let x = PageEditor.removeRect(in: row)
        #expect(x.midY == row.midY)
        #expect(x.maxX == row.maxX - 8)
    }
}

import AppKit
import Testing
import WxCore
@testable import Wxnderlist

/// How a row sits after a drag in the list.
@MainActor @Suite struct DragDropLayoutTests {
    let palette = Palette(WxCore.Appearance(theme: Theme.named("Classic"), mode: .dark, fontChoice: "", soundOn: false), systemDark: true)

    /// After a drop the table grows the dropped row from nothing out of the closing gap, and the list
    /// can put a new cell in it on the way. The cell ends as tall as its row, not a row taller.
    @Test func aCellPutInAGrowingRowFitsIt() {
        let row = TaskRowView(completed: false, palette: palette)
        row.frame = NSRect(x: 0, y: 0, width: 560, height: 0)
        let cell = NSTableCellView(frame: NSRect(x: 0, y: 0, width: 560, height: 46))
        cell.autoresizingMask = [.width, .height]
        row.addSubview(cell)
        for height in [21.5, 34.5, 46] as [CGFloat] {
            row.setFrameSize(NSSize(width: 560, height: height))
            #expect(cell.frame == NSRect(x: 0, y: 0, width: 560, height: height))
        }
    }
}

import AppKit
import Testing
import WxCore
@testable import Wxnderlist

/// The open to-do's title as its pane is resized: it wraps, and takes the height for it, in one layout.
@MainActor @Suite(.serialized) struct DetailTitleResizeTests {
    /// The title, checkbox and header stay at the card's top at every width, wider or narrower, and the
    /// header is as tall as the title's lines need. Checked after one layout, before the main queue runs
    /// again: that is what the next frame draws.
    @Test func titleStaysInPlaceAsThePaneIsResized() async throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("title-resize-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        // The app's folder, only while the model opens its store.
        let was = ProcessInfo.processInfo.environment["WX_APP_HOME"]
        setenv("WX_APP_HOME", home.path, 1)
        defer { if let was { setenv("WX_APP_HOME", was, 1) } else { unsetenv("WX_APP_HOME") } }
        try #require(Account.directory.path == home.path)
        let model = try AppModel(account: Account(server: "http://127.0.0.1:9", email: "ann@example.com", token: "none", userID: "me"))

        let detail = TaskDetailViewController(model: model)
        let pane = detail.view
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 600), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        // In a plain view, as the split view holds it: the pane's size is set, not worked out.
        let holder = NSView(frame: NSRect(x: 0, y: 0, width: 460, height: 600))
        window.contentView = holder
        pane.translatesAutoresizingMaskIntoConstraints = true
        pane.frame = holder.bounds
        holder.addSubview(pane)
        let title = "Call the plumber about the kitchen sink and the tap in the garden"
        detail.drawTitle(title)
        window.layoutIfNeeded()

        /// How far below the card's top a view starts.
        func top(_ view: NSView) -> CGFloat {
            let r = detail.card.convert(view.bounds, from: view)
            return detail.card.isFlipped ? r.minY : detail.card.bounds.height - r.maxY
        }
        let titleTop = top(detail.titleField), checkTop = top(detail.check)
        var heights: Set<CGFloat> = []
        let widths = Array(stride(from: 460.0, through: 300, by: -4))
        for width in widths + widths.reversed() {
            pane.setFrameSize(NSSize(width: width, height: 600))
            window.layoutIfNeeded()
            let field = detail.titleField.bounds
            let wanted = TaskDetailViewController.titleHeight(title, width: field.width, attributes: detail.titleCell.lineAttributes)
            heights.insert(wanted)
            #expect(detail.titleWidth == field.width, "the width measured at, \(width) wide")
            #expect(field.height == wanted, "the title's height, \(width) wide")
            #expect(top(detail.titleField) == titleTop, "the title's top, \(width) wide")
            #expect(top(detail.check) == checkTop, "the checkbox's top, \(width) wide")
            #expect(detail.header.frame.height == detail.headerRoom.frame.height, "the page's room for the header, \(width) wide")
        }
        // The widths went past at least one wrap.
        #expect(heights.count > 1)
        window.close()
        await model.stop()
    }
}

import AppKit
import Testing
@testable import Wxnderlist

/// The ruled lines under a list's rows (its empty state): 1.5 thick with round ends.
@MainActor @Suite struct RuledLinesTests {
    @Test func aRuleIsOneAndAHalfThickWithRoundEnds() {
        let rule = TaskTableView.rule(at: 100, width: 400)
        let box = rule.bounds
        #expect(box.height == 1.5)
        #expect(box.midY == 100)
        #expect(box.minX == 8)
        #expect(box.maxX == 392)
        // Round ends: the corners are cut away, a point just inside the box's corner isn't in the line.
        #expect(!rule.contains(NSPoint(x: box.minX + 0.05, y: box.minY + 0.05)))
        #expect(!rule.contains(NSPoint(x: box.maxX - 0.05, y: box.maxY - 0.05)))
        #expect(rule.contains(NSPoint(x: box.midX, y: box.midY)))
    }

    /// The lines after the list is resized are the lines a new list that wide draws: they end where
    /// the rows do, and nothing from another width is left in them or in the margin beside them.
    @Test func resizedLinesAreTheLinesDrawnFresh() throws {
        let resized = try Lines(width: 900)
        for width in [500.0, 760, 420, 640, 900, 560] {
            resized.resize(to: width)
            let fresh = try Lines(width: width)
            #expect(try resized.pixels() == fresh.pixels(), "\(width) wide")
            fresh.window.close()
        }
        resized.window.close()
    }

    /// An empty list in a window, with the margins the app gives it.
    private struct Lines {
        let window: NSWindow
        let scroll = NSScrollView()
        let table = TaskTableView()

        init(width: CGFloat) throws {
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            let holder = NSView(frame: NSRect(x: 0, y: 0, width: 900, height: 400))
            holder.wantsLayer = true
            window.contentView = holder
            table.addTableColumn(NSTableColumn(identifier: .init("task")))
            table.headerView = nil
            table.style = .plain
            table.backgroundColor = .clear
            table.ruleColor = .black
            scroll.documentView = table
            scroll.drawsBackground = false
            scroll.automaticallyAdjustsContentInsets = false
            scroll.contentInsets = NSEdgeInsets(top: 0, left: 20, bottom: 0, right: 24)
            holder.addSubview(scroll)
            resize(to: width)
        }

        func resize(to width: CGFloat) {
            scroll.frame = NSRect(x: 0, y: 0, width: width, height: 400)
            window.layoutIfNeeded()
            window.displayIfNeeded()
        }

        /// What the layers hold now: nothing is drawn again for it, unlike cacheDisplay.
        func pixels() throws -> Data {
            let context = try #require(CGContext(data: nil, width: 900, height: 400, bitsPerComponent: 8, bytesPerRow: 3600,
                                                 space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            try #require(window.contentView?.layer).render(in: context)
            let data = Data(bytes: try #require(context.data), count: 3600 * 400)
            // Something was drawn: two empty pictures would be equal too.
            try #require(data.contains { $0 != 0 })
            return data
        }
    }
}

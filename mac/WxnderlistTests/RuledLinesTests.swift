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

    /// The lines after the list was scrolled and resized are the lines a new list that wide draws:
    /// they end where the rows do, and nothing from another width shows in the margin beside them.
    /// The scroll matters: from then on AppKit keeps strips of the table's own drawing beside what
    /// shows (overdraw), drawn for the width it had then.
    @Test func resizedLinesAreTheLinesDrawnFresh() async throws {
        let resized = try Lines(width: 500)
        defer { resized.window.close() }
        try await resized.scroll()
        for width in stride(from: 510.0, through: 900, by: 30) { try await resized.resize(to: width) }
        for width in [500.0, 530, 560, 620, 540, 700] {
            try await resized.resize(to: width)
            let fresh = try Lines(width: width)
            try await fresh.resize(to: width)
            let (a, b) = (try resized.pixels(), try fresh.pixels())
            fresh.window.close()
            let wrong = zip(a, b).reduce(0) { $0 + ($1.0 == $1.1 ? 0 : 1) }
            #expect(wrong == 0, "\(width) wide: \(wrong) bytes differ")
        }
    }

    /// An empty list in a window, with the margins the app gives it.
    private struct Lines {
        let window: NSWindow
        let scroll = NSScrollView()
        let table = TaskTableView()

        init(width: CGFloat) throws {
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 400), styleMask: [.borderless], backing: .buffered, defer: false)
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
            scroll.contentInsets = NSEdgeInsets(top: 0, left: 20, bottom: 40, right: 24)
            holder.addSubview(scroll)
            scroll.frame = NSRect(x: 0, y: 0, width: width, height: 400)
            window.orderFrontRegardless()
        }

        func resize(to width: CGFloat) async throws {
            scroll.frame = NSRect(x: 0, y: 0, width: width, height: 400)
            window.layoutIfNeeded()
            window.displayIfNeeded()
            try await Task.sleep(for: .milliseconds(30))
        }

        /// A small trackpad scroll, down and back, and a moment for AppKit to draw ahead.
        func scroll() async throws {
            for (i, phase) in ([1] + Array(repeating: 2, count: 12) + [4]).enumerated() {
                let by: Int32 = phase == 4 ? 0 : i > 6 ? 4 : -4
                let event = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: by, wheel2: 0, wheel3: 0))
                event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
                event.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase))
                scroll.scrollWheel(with: try #require(NSEvent(cgEvent: event)))
                try await Task.sleep(for: .milliseconds(16))
            }
            try await Task.sleep(for: .milliseconds(800))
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

import AppKit
import Testing
@testable import Wxnderlist

/// The detail pane follows the selection with its real animation (the app checks run without it).
@MainActor @Suite(.serialized) struct DetailPaneTests {
    final class Fixture {
        var open: Bool
        let window: NSWindow
        let item: NSSplitViewItem
        private(set) lazy var pane = DetailPane(item: item) { [unowned self] in open }

        init(open: Bool) {
            self.open = open
            func side() -> NSViewController {
                let side = NSViewController()
                side.view = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
                return side
            }
            let split = NSSplitViewController()
            split.addSplitViewItem(NSSplitViewItem(viewController: side()))
            item = NSSplitViewItem(viewController: side())
            item.canCollapse = true
            item.minimumThickness = 320
            item.maximumThickness = 460
            item.isCollapsed = !open
            split.addSplitViewItem(item)
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentViewController = split
            window.setContentSize(NSSize(width: 1000, height: 400))
            window.orderFrontRegardless()
        }

        func select(_ open: Bool) {
            self.open = open
            pane.follow(animated: true)
        }
        var shown: Bool { !item.isCollapsed && !item.viewController.view.isHiddenOrHasHiddenAncestor && item.viewController.view.frame.width >= 320 }
    }

    /// A to-do open, then a link to one in another list: nothing selected, then that one.
    @Test func staysOpenGoingToAToDoInAnotherList() async throws {
        let fixture = Fixture(open: true)
        defer { fixture.window.close() }
        fixture.select(false)
        fixture.select(true)
        try await Task.sleep(for: .milliseconds(600))
        #expect(fixture.shown)
    }

    @Test func opensAndCloses() async throws {
        let fixture = Fixture(open: false)
        defer { fixture.window.close() }
        fixture.select(true)
        try await Task.sleep(for: .milliseconds(600))
        #expect(fixture.shown)
        fixture.select(false)
        try await Task.sleep(for: .milliseconds(600))
        #expect(!fixture.shown)
    }

    /// Changed again while it slides: it ends where it was last asked to be.
    @Test(arguments: [1, 20, 100]) func reopensWhileClosing(after milliseconds: Int) async throws {
        let fixture = Fixture(open: true)
        defer { fixture.window.close() }
        fixture.select(false)
        try await Task.sleep(for: .milliseconds(milliseconds))
        fixture.select(true)
        try await Task.sleep(for: .milliseconds(600))
        #expect(fixture.shown)
    }
}

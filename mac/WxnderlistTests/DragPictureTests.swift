import AppKit
import Testing
@testable import Wxnderlist

/// A dragged to-do keeps its picture while it's over the list. The table draws the dragged items
/// again there (its gap feedback), from the rows' cell views, which the drag has hidden, so by
/// default only the gap would show. The list puts back the picture taken as the drag began.
@MainActor @Suite struct DragPictureTests {
    func picture(_ size: NSSize) -> NSImage {
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor.red.setFill()
        NSRect(origin: .zero, size: size).fill()
        image.unlockFocus()
        return image
    }

    func item(_ id: String?, at frame: NSRect) -> NSDraggingItem {
        let board = NSPasteboardItem()
        if let id { board.setString(id, forType: .wxTasks) }
        board.setString("Eggs", forType: .string)
        let item = NSDraggingItem(pasteboardWriter: board)
        // What the table leaves there: an empty picture (the hidden row's cell view).
        item.setDraggingFrame(frame, contents: NSImage(size: frame.size))
        return item
    }

    @Test func aDraggedToDoGetsItsRowsPictureBack() {
        let row = picture(NSSize(width: 560, height: 44))
        let dragged = item("a", at: NSRect(x: 30, y: 200, width: 300, height: 20))
        TaskListViewController.restorePicture(of: dragged, from: ["a": (NSRect(x: 0, y: 0, width: 560, height: 44), row)])
        #expect(dragged.imageComponents?.first?.contents as? NSImage === row)
        // The whole row, where the item is now (the pointer keeps its place on it).
        #expect(dragged.draggingFrame == NSRect(x: 30, y: 200, width: 560, height: 44))
    }

    /// A row that draws itself (a card filling it).
    final class Card: NSView {
        override func draw(_ dirtyRect: NSRect) {
            NSColor.red.setFill()
            bounds.fill()
        }
    }

    /// On macOS 27.2 the table hides a dragged row before it asks for its pasteboard item, where the
    /// picture is taken. A hidden view caches as nothing, so the picture
    /// would be blank: it's the row as it shows, and the row stays hidden.
    @Test func aHiddenRowsPictureIsDrawn() throws {
        // In a window, as a table's row is (out of one, a hidden view still caches as drawn).
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        let row = Card(frame: NSRect(x: 0, y: 40, width: 560, height: 44))
        window.contentView?.addSubview(row)
        row.isHidden = true
        let image = try #require(TaskListViewController.dragImage(of: row))
        #expect(TaskListViewController.drawnShare(image) > 0.9)
        #expect(row.isHidden)
        let shown = Card(frame: NSRect(x: 0, y: 0, width: 560, height: 44))
        #expect(TaskListViewController.drawnShare(try #require(TaskListViewController.dragImage(of: shown))) > 0.9)
        #expect(!shown.isHidden)
    }

    /// Back over the list from the sidebar (where it was a compact card), a to-do is its row's
    /// picture again, held where the pointer took it: moved as far as the pointer has, not
    /// hung from the compact card's corner.
    @Test func backFromTheSidebarTheRowIsHeldWhereItWasTaken() {
        let row = picture(NSSize(width: 560, height: 44))
        let dragged = item("a", at: NSRect(x: 290, y: 480, width: 200, height: 54))
        TaskListViewController.restorePicture(of: dragged, from: ["a": (NSRect(x: 0, y: 200, width: 560, height: 44), row)], moved: CGVector(dx: 260, dy: 290))
        #expect(dragged.imageComponents?.first?.contents as? NSImage === row)
        #expect(dragged.draggingFrame == NSRect(x: 260, y: 490, width: 560, height: 44))
    }

    @Test func otherItemsAreLeftAlone() {
        let row = picture(NSSize(width: 560, height: 44))
        for dragged in [item("b", at: NSRect(x: 0, y: 0, width: 100, height: 20)), item(nil, at: NSRect(x: 0, y: 0, width: 100, height: 20))] {
            let before = dragged.imageComponents?.first?.contents as? NSImage
            TaskListViewController.restorePicture(of: dragged, from: ["a": (NSRect(x: 0, y: 0, width: 560, height: 44), row)])
            #expect(dragged.imageComponents?.first?.contents as? NSImage === before)
            #expect(dragged.draggingFrame == NSRect(x: 0, y: 0, width: 100, height: 20))
        }
    }
}

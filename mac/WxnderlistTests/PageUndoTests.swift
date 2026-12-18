import AppKit
import Testing
@testable import Wxnderlist

/// Edit ▸ Undo and Redo (⌘Z, ⇧⌘Z) with the cursor on a to-do's page. The page keeps an undo
/// history of its own (PageEditor.undoManager(for:)); the window's `undo:` only knows the window's.
@MainActor @Suite(.serialized) struct PageUndoTests {
    final class Page: NSObject, NSTextViewDelegate {
        let undo = UndoManager()
        func undoManager(for view: NSTextView) -> UndoManager? { undo }
    }

    /// A page in a window, with "Buy green eggs" on it and "green " deleted.
    func deleted() -> (NSWindow, NSTextStorage, PageTextView, Page) {
        let storage = NSTextStorage(string: "Buy green eggs"), page = Page()
        let view = PageEditor.makeTextView(storage)
        view.delegate = page
        view.allowsUndo = true
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.makeFirstResponder(view)
        page.undo.groupsByEvent = false
        page.undo.beginUndoGrouping()
        view.setSelectedRange(NSRange(location: 4, length: 6))
        view.deleteBackward(nil)
        page.undo.endUndoGrouping()
        return (window, storage, view, page)
    }

    /// As the menu sends it: to the first responder, then up.
    func send(_ action: String, in window: NSWindow) -> Bool { window.firstResponder?.tryToPerform(Selector((action + ":")), with: nil) ?? false }

    func enabled(_ action: String, _ view: PageTextView) -> Bool {
        view.validateUserInterfaceItem(NSMenuItem(title: action, action: Selector((action + ":")), keyEquivalent: ""))
    }

    @Test func undoBringsBackWhatWasDeleted() {
        let (window, storage, view, _) = deleted()
        defer { window.close() }
        // Something in the window's own history too (a to-do added before).
        window.undoManager?.registerUndo(withTarget: window) { _ in Issue.record("undid the window's step, not the page's") }
        #expect(storage.string == "Buy eggs")
        #expect(enabled("undo", view) && !enabled("redo", view))
        #expect(send("undo", in: window))
        #expect(storage.string == "Buy green eggs")
        #expect(enabled("redo", view))
        #expect(send("redo", in: window))
        #expect(storage.string == "Buy eggs")
    }

    /// Nothing left to undo on the page: the window's history is next (a to-do just completed, say).
    @Test func thenTheWindowsHistory() {
        final class Star: NSObject { var on = true }
        let (window, _, view, page) = deleted(), star = Star()
        defer { window.close() }
        page.undo.removeAllActions()
        #expect(!enabled("undo", view))
        window.undoManager?.registerUndo(withTarget: star) { $0.on = false }
        #expect(enabled("undo", view))
        #expect(send("undo", in: window))
        #expect(!star.on)
    }
}

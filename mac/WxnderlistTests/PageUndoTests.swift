import AppKit
import Testing
@testable import Wxnderlist

/// Edit ▸ Undo and Redo (⌘Z, ⇧⌘Z) with the cursor on a to-do's page. The page keeps an undo
/// history of its own (PageEditor.undoManager(for:)), and AppKit's `undo:` uses it.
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

    @Test func undoBringsBackWhatWasDeleted() {
        let (window, storage, _, _) = deleted()
        defer { window.close() }
        // Something in the window's own history too (a to-do added before).
        window.undoManager?.registerUndo(withTarget: window) { _ in Issue.record("undid the window's step, not the page's") }
        #expect(storage.string == "Buy eggs")
        #expect(send("undo", in: window))
        #expect(storage.string == "Buy green eggs")
        #expect(send("redo", in: window))
        #expect(storage.string == "Buy eggs")
    }
}

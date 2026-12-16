import AppKit
import Testing
@testable import Wxnderlist

/// Typing a dead key (⌥U for ¨, then the vowel for ü): the ¨ is marked text
/// until the vowel comes. The page waits while it is (PageEditor.textDidChange,
/// refresh): moving the ¨ from the end of the page into the writing, or putting
/// in a drawing from the store, would take it away.
@MainActor @Suite(.serialized) struct PageComposingTests {
    /// A page's text view in a window (so it has an input context), with "Gr" typed and ⌥U's ¨ waiting.
    func composing() -> (NSWindow, NSTextStorage, PageTextView) {
        let storage = NSTextStorage()
        let view = PageEditor.makeTextView(storage)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.makeFirstResponder(view)
        view.insertText("Gr", replacementRange: NSRange(location: NSNotFound, length: 0))
        view.setMarkedText("¨", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        return (window, storage, view)
    }

    @Test func theAccentIsComposingUntilItsVowel() {
        let (window, storage, view) = composing()
        defer { window.close() }
        #expect(PageEditor.composing(view))
        view.insertText("ü", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(!PageEditor.composing(view))
        #expect(storage.string == "Grü")
    }

    /// Why the page waits: putting new text in (a drawing from the store, or emptying
    /// the end of the page into the writing) ends the composing, even the same text.
    @Test func replacingTheTextEndsComposing() {
        let (window, storage, view) = composing()
        defer { window.close() }
        storage.setAttributedString(NSAttributedString(string: storage.string))
        #expect(!PageEditor.composing(view))
    }

    /// Restyling (fonts and marks on the text as it is) doesn't, so it needn't wait.
    @Test func restylingKeepsComposing() {
        let (window, storage, view) = composing()
        defer { window.close() }
        storage.beginEditing()
        storage.addAttribute(.font, value: NSFont.systemFont(ofSize: 14), range: NSRange(location: 0, length: storage.length))
        storage.endEditing()
        view.typingAttributes = [.font: NSFont.systemFont(ofSize: 15)]
        #expect(PageEditor.composing(view))
        #expect(storage.string == "Gr¨")
    }
}

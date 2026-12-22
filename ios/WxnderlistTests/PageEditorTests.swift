import UIKit
import XCTest
import WxCore
@testable import Wxnderlist

/// The page editor driven as the keyboard drives it (insertText, deleteBackward, the keyboard's
/// bar, taps that move the caret), inside the app, in milliseconds. Each case ends with "^"
/// typed, which shows where the caret was left.
@MainActor final class PageEditorTests: XCTestCase {
    /// (name, what's typed: "⌫" a Backspace, "@start:<words>"/"@end:<words>" the caret put at
    /// a line's start or end, "bar:<item>" the keyboard's bar; the lines; the block selected)
    static let rules: [(String, [String], [String], String)] = [
        ("backspace-under-subtask", ["[ ] ", "Buy milk", "\n", "\n", "⌫", "^"], ["subtask:[ ] Buy milk^"], ""),
        ("backspace-joins-subtask", ["[ ] ", "Buy milk", "\n", "\n", "Oat", "@start:Oat", "⌫", "^"], ["subtask:[ ] Buy milk^Oat"], ""),
        ("backspace-empty-bullet", ["- ", "One", "\n", "⌫", "^"], ["bullet:One", "text:^"], ""),
        ("backspace-bullet-start", ["- ", "One\nTwo", "@start:Two", "⌫", "^"], ["bullet:One", "text:^Two"], ""),
        ("return-empty-middle-item", ["- ", "One\nTwo", "@end:One", "\n", "\n", "^"], ["bullet:One", "text:^", "bullet:Two"], ""),
        ("return-empty-middle-quote", ["> ", "One\nTwo", "@end:One", "\n", "\n", "^"], ["quote:One", "text:^", "quote:Two"], ""),
        ("dashes-make-a-divider", ["Intro\n--", "-", "^"], ["text:Intro", "divider", "text:^"], ""),
        ("backspace-undoes-divider", ["Intro\n--", "-", "⌫", "^"], ["text:Intro", "text:---^"], ""),
        ("backspace-undoes-bullet", ["Intro\n- ", "⌫", "^"], ["text:Intro", "text:- ^"], ""),
        ("backspace-undoes-subtask", ["Intro\n[ ] ", "⌫", "^"], ["text:Intro", "text:[ ] ^"], ""),
        ("backspace-undoes-bold", ["Say **so*", "*", "⌫", "^"], ["text:Say **so**^"], ""),
        ("another-key-keeps-bullet", ["- ", "x", "⌫", "⌫", "^"], ["text:^"], ""),
        ("backspace-joins-heading", ["# ", "Title\nBody", "@start:Body", "⌫", "^"], ["heading:Title^Body"], ""),
        ("backspace-after-divider-selects", ["Intro\n--", "-", "After", "@start:After", "⌫"], ["text:Intro", "divider", "text:After"], "divider"),
        ("backspace-after-divider-deletes", ["Intro\n--", "-", "After", "@start:After", "⌫", "⌫", "^"], ["text:Intro", "text:^After"], ""),
        ("return-after-subtask-title", ["[ ] ", "Pack", "\n", "^"], ["subtask:[ ] Pack", "subtask:[ ] ^"], ""),
        ("return-on-empty-subtask", ["[ ] ", "Pack", "\n", "\n", "^"], ["subtask:[ ] Pack", "text:^"], ""),
        ("return-in-a-heading", ["# ", "Title", "\n", "^"], ["heading:Title", "text:^"], ""),
        ("bar-heading", ["Plans", "bar:heading", "^"], ["heading:Plans^"], ""),
        ("bar-bullet-then-return", ["One", "bar:bullet", "\n", "Two", "^"], ["bullet:One", "bullet:Two^"], ""),
        ("bar-quote", ["Said", "bar:quote", "^"], ["quote:Said^"], ""),
        ("bar-number", ["First", "bar:number", "\n", "^"], ["number:First", "number:^"], ""),
        ("bar-subtask", ["Milk", "bar:subtask", "^"], ["subtask:[ ] Milk^"], ""),
        ("slash-divider", ["Intro", "\n", "/div", "\n", "^"], ["text:Intro", "divider", "text:^"], ""),
        ("slash-heading", ["Plans", "\n", "/head", "\n", "Soon", "^"], ["text:Plans", "heading:Soon^"], ""),
    ]

    func testTheRules() async throws {
        let (session, list) = try await Self.offline()
        var failures: [String] = []
        for (name, typed, lines, selected) in Self.rules {
            let task = try await session.engine.createTask(listID: list, title: name)
            let page = Page(session: session, taskID: task.id)
            await page.type(typed)
            let (got, sel) = page.described()
            if got != lines || sel != selected { failures.append("\(name): \(got) selected=\(sel), wanted \(lines) selected=\(selected)") }
        }
        XCTAssert(failures.isEmpty, "\n" + failures.joined(separator: "\n"))
    }

    /// Selecting, copying, cutting, pasting, and moving and deleting blocks, from a page
    /// typed as a person would.
    func testSelectionsAndBlocks() async throws {
        let (session, list) = try await Self.offline()
        let pasteboard = UIPasteboard(name: .init("wx-unit-tests"), create: true)!
        Session.testPasteboard = pasteboard
        defer { Session.testPasteboard = nil; UIPasteboard.remove(withName: pasteboard.name) }
        func page(_ name: String) async throws -> Page {
            let task = try await session.engine.createTask(listID: list, title: name)
            let page = Page(session: session, taskID: task.id)
            await page.type(["Intro", "\n", "[ ] ", "Pack", "\n", "\n", "Outro"])
            XCTAssertEqual(page.described().0, ["text:Intro", "subtask:[ ] Pack", "text:Outro"], name)
            return page
        }
        func from(_ page: Page, _ a: (String, Int), to b: (String, Int)) -> NSRange {
            let starts = PageFlat.starts(page.editor.lines)
            func at(_ p: (String, Int)) -> Int { starts[page.editor.lines.firstIndex { $0.text == p.0 }!] + p.1 }
            return NSRange(location: at(a), length: at(b) - at(a))
        }

        // Backspace on a selection from inside one line of writing to inside another: the
        // subtask between goes, row and all, and the two ends join.
        var p = try await page("backspace-across")
        p.select(from(p, ("Intro", 2), to: ("Outro", 2)))
        await p.type(["⌫", "^"])
        XCTAssertEqual(p.described().0, ["text:In^tro"])
        XCTAssertEqual(p.editor.editing.children.subtasks.count, 0, "the subtask's row stays")

        // Copy across lines: Markdown (blocks apart by a blank line), the subtask as "[ ] ".
        p = try await page("copy-across")
        p.select(from(p, ("Intro", 0), to: ("Outro", 5)))
        XCTAssertTrue(p.editor.copySelection())
        XCTAssertEqual(pasteboard.string?.components(separatedBy: "\n"), ["Intro", "", "[ ] Pack", "", "Outro"])
        // Within one line's words the text view copies (the page leaves it).
        p.select(from(p, ("Intro", 0), to: ("Intro", 3)))
        XCTAssertFalse(p.editor.copySelection())

        // Cut across lines: copied, and gone.
        p = try await page("cut-across")
        p.select(from(p, ("Pack", 0), to: ("Outro", 5)))
        XCTAssertTrue(p.editor.cutSelection())
        await p.type(["^"])
        XCTAssertEqual(p.described().0, ["text:Intro", "text:^"])
        XCTAssertTrue(pasteboard.string?.contains("[ ] Pack") == true)

        // Paste lines of Markdown: each makes its block.
        p = try await page("paste-markdown")
        p.select(from(p, ("Outro", 5), to: ("Outro", 5)))
        pasteboard.string = "\n# Plans\n- One\n[ ] Two"
        XCTAssertTrue(p.editor.paste(pasteboard))
        await p.type(["^"])
        XCTAssertEqual(p.described().0, ["text:Intro", "subtask:[ ] Pack", "text:Outro", "heading:Plans", "bullet:One", "subtask:[ ] Two^"])

        // Move Up, Move Down and Delete (the long-press menu).
        p = try await page("move-and-delete")
        let sub = p.editor.lines.first { $0.kind == .subtask }!.block
        p.editor.editing.stepBlock(sub, up: true)
        await p.settle()
        XCTAssertEqual(p.described().0, ["subtask:[ ] Pack", "text:Intro", "text:Outro"])
        p.editor.editing.stepBlock(sub, up: false)
        await p.settle()
        XCTAssertEqual(p.described().0, ["text:Intro", "subtask:[ ] Pack", "text:Outro"])
        p.editor.editing.deleteBlock(sub)
        await p.settle()
        XCTAssertEqual(p.described().0, ["text:Intro", "text:Outro"])
        XCTAssertEqual(p.editor.editing.children.subtasks.count, 0, "the subtask's row stays")
    }

    /// A session for a made-up person, with its store in a new folder and a list to put to-dos
    /// in. Its server is nowhere: what the page writes stays in the store, as when offline.
    static func offline() async throws -> (Session, String) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("page-tests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let account = Account(server: "http://127.0.0.1:9", email: "ann@example.com", token: "test", userID: UUIDv7.generate())
        let session = try Session(account: account, storePath: folder.appendingPathComponent("store.sqlite").path)
        let list = try await session.engine.createList(title: "Errands")
        return (session, list.id)
    }

    /// A to-do's page editor in a window, as the detail view has it, starting empty.
    @MainActor final class Page {
        let editor: PageOneEditor
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 1000))
        init(session: Session, taskID: String) {
            let editing = PageEditing()
            editing.attach(taskID: taskID, session: session)
            editor = PageOneEditor(editing: editing, layout: PageOneLayout(), swatch: Swatch(appearance: .default, systemDark: false))
            editor.textView.frame = window.bounds
            window.addSubview(editor.textView)
            window.makeKeyAndVisible()
            editor.show([], force: true)
            editor.textView.becomeFirstResponder()
        }
        var view: PageOneTextView { editor.textView }

        /// What SwiftUI does after a change (PageOneView.updateUIView): the page drawn from the
        /// editing's lines and rows, the caret put where the editing asked. Then the main queue's work.
        func settle() async {
            try? await Task.sleep(for: .milliseconds(5))
            let deadline = Date().addingTimeInterval(2)
            while editor.editing.unfinishedSaves > 0, Date() < deadline { try? await Task.sleep(for: .milliseconds(10)) }
            editor.children = editor.editing.children
            editor.show(editor.editing.lines)
            editor.takeFocus()
            try? await Task.sleep(for: .milliseconds(5))
        }

        func type(_ pieces: [String]) async {
            for piece in pieces {
                if piece == "⌫" {
                    view.deleteBackward()
                } else if piece.hasPrefix("@start:") || piece.hasPrefix("@end:") {
                    let words = String(piece.split(separator: ":", maxSplits: 1)[1]), start = piece.hasPrefix("@start:")
                    guard let i = editor.lines.firstIndex(where: { $0.text == words }) else { XCTFail("no line \(words)"); continue }
                    let at = PageFlat.starts(editor.lines)[i] + (start ? 0 : (words as NSString).length)
                    view.selectedRange = NSRange(location: at, length: 0)
                    editor.textViewDidChangeSelection(view)
                } else if piece.hasPrefix("bar:") {
                    let name = String(piece.dropFirst(4))
                    guard let item = PageSlash.Item.allCases.first(where: { "\($0)" == name }) else { XCTFail("no item \(name)"); continue }
                    editor.chooseBlock(item)
                } else {
                    // A key at a time, as the keyboard sends them: UIKit asks the delegate first (code
                    // calling insertText skips that), and types the key only if it may.
                    for key in piece.map(String.init) {
                        if editor.textView(view, shouldChangeTextIn: view.selectedRange, replacementText: key) { view.insertText(key) }
                        await settle()
                    }
                }
                await settle()
            }
        }

        /// A selection, made as a drag of the handles makes it.
        func select(_ range: NSRange) {
            view.selectedRange = range
            editor.textViewDidChangeSelection(view)
        }

        /// The lines as the touch tests read them, and the selected block.
        func described() -> ([String], String) {
            let children = PageChildren()
            let lines = editor.lines.compactMap { PageView.described($0, children) }
            let selected = editor.editing.selected.flatMap { id in editor.lines.first { $0.block == id } }.map { PageView.selectedName($0, children) } ?? ""
            return (lines, selected)
        }
    }
}

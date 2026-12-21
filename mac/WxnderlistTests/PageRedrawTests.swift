import AppKit
import Testing
import WxCore
@testable import Wxnderlist

/// What typing on a to-do's page and saving it draw again: the lines typed in, and nothing outside the page.
@MainActor @Suite(.serialized) struct PageRedrawTests {
    /// A to-do's page open in a window, over a store of its own (no server: nothing answers).
    @MainActor final class Open {
        let home: URL
        let model: AppModel
        let editor: PageEditor
        let window: NSWindow
        let taskID: String
        var view: PageTextView { editor.textView }

        /// The tests' folders, deleted when the app quits: a view can still read its store after its test,
        /// and a store that's gone opens an error dialog that keeps the run from ending.
        nonisolated(unsafe) private static var homes: [URL] = []
        private static let deletesHomesAtExit: Void = { atexit { Open.homes.forEach { try? FileManager.default.removeItem(at: $0) } } }()

        /// `write` puts things on the to-do's page before it opens.
        init(_ write: (SyncEngine, String) async throws -> Void) async throws {
            home = FileManager.default.temporaryDirectory.appendingPathComponent("page-redraw-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
            _ = Self.deletesHomesAtExit
            Self.homes.append(home)
            // The app's folder, only while the model opens its store.
            let was = ProcessInfo.processInfo.environment["WX_APP_HOME"]
            setenv("WX_APP_HOME", home.path, 1)
            defer { if let was { setenv("WX_APP_HOME", was, 1) } else { unsetenv("WX_APP_HOME") } }
            try #require(Account.directory.path == home.path)
            model = try AppModel(account: Account(server: "http://127.0.0.1:9", email: "ann@example.com", token: "none", userID: "me"))
            let list = try await model.engine.createList(title: "Trip")
            taskID = try await model.engine.createTask(listID: list.id, title: "Pack").id
            try await write(model.engine, taskID)
            editor = PageEditor(model: model, taskID: taskID)
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = editor
            window.makeFirstResponder(editor.textView)
            await settle()
        }

        /// The main queue's work so far, and what it queues (styling after an edit, a change's post).
        func settle() async {
            for _ in 0..<4 { await withCheckedContinuation { c in DispatchQueue.main.async { c.resume() } } }
        }

        func type(_ text: String, at location: Int) {
            view.setSelectedRange(NSRange(location: location, length: 0))
            view.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        }

        func saved() async throws {
            for _ in 0..<500 where editor.busy { try await Task.sleep(for: .milliseconds(10)) }
            #expect(!editor.busy)
            await settle()
        }

        func close() async {
            window.close()
            await model.stop()
        }
    }

    // MARK: ⌘Z

    /// Types on a page, lets it save, and takes it back with ⌘Z.
    func undoAcrossASave(_ write: (SyncEngine, String) async throws -> Void) async throws {
        let page = try await Open(write)
        let before = page.view.string
        // Drawn as stored: styling it (a strike, a link, an emoji's font) made nothing differ.
        let stored = page.editor.render((try page.model.store.page(forTask: page.taskID))?.blocks ?? []).0
        #expect(PageEditor.key(stored) == PageEditor.key(page.editor.storage))
        page.type("!", at: (before as NSString).range(of: "Socks").upperBound)
        #expect(page.view.string == before.replacingOccurrences(of: "Socks", with: "Socks!"))
        try await page.saved()
        #expect(try page.model.store.page(forTask: page.taskID)?.plainText.contains("Socks!") == true)
        let undo = try #require(page.editor.undoManager(for: page.view))
        #expect(undo.canUndo)
        undo.undo()
        #expect(page.view.string == before)
        await page.close()
    }

    @Test func undoAcrossASaveWithATickedSubtask() async throws {
        try await undoAcrossASave { engine, task in
            try await engine.editPage(taskID: task, [.append([.text("Socks")])])
            try await engine.addSubtaskOnPage(to: task, title: "Charger", completed: true)
            try await engine.editPage(taskID: task, [.append([.text("Then the train")])])
        }
    }

    @Test func undoAcrossASaveWithAnEmoji() async throws {
        try await undoAcrossASave { engine, task in try await engine.editPage(taskID: task, [.append([.text("Socks 🧦 and more\nBoots 🥾")])]) }
    }

    @Test func undoAcrossASaveWithAnAddress() async throws {
        try await undoAcrossASave { engine, task in
            try await engine.editPage(taskID: task, [.append([.text("Socks from https://example.com/socks this week")])])
        }
    }

    /// Two drawings that do differ still do.
    @Test func theComparisonSeesBlocksStylesAndMarks() {
        func line(_ text: String, _ attributes: [NSAttributedString.Key: Any]) -> NSAttributedString { NSAttributedString(string: text, attributes: attributes) }
        func key(_ parts: NSAttributedString...) -> String {
            let all = NSMutableAttributedString()
            parts.forEach(all.append)
            return PageEditor.key(all)
        }
        let a: [NSAttributedString.Key: Any] = [.pageBlock: "a", .pageKind: "text"]
        let b: [NSAttributedString.Key: Any] = [.pageBlock: "b", .pageKind: "text"]
        #expect(key(line("one\n", a), line("two", a)) != key(line("one\n", a), line("two", b)))
        #expect(key(line("one", a)) != key(line("one", a.merging([.pageStyle: "heading"]) { $1 })))
        #expect(key(line("one ", a), line("two", a.merging([.pageMark(.bold): true]) { $1 })) != key(line("one two", a)))
        #expect(key(line("one ", a), line("two", a.merging([.link: "https://example.com"]) { $1 })) == key(line("one two", a)))
    }

    // MARK: Styling

    static func writing(_ engine: SyncEngine, _ task: String) async throws {
        try await engine.editPage(taskID: task, [.append([
            .text("Packing", style: .heading), .text("Socks and shoes, see https://example.com/list for more", marks: [PageMark(.bold, 0, 5)]),
            .text("Hat 🎩", style: .bullet), .text("Scarf", style: .bullet), .text("Take less", style: .quote), .divider(),
        ])])
        try await engine.addSubtaskOnPage(to: task, title: "Charger", completed: true)
        try await engine.addSubtaskOnPage(to: task, title: "Adapter")
        try await engine.editPage(taskID: task, [.append([.text("Last line")])])
    }

    /// Styling only the lines an edit touched leaves the page as styling all of it does.
    @Test func stylingTheEditedLinesLooksLikeStylingThemAll() async throws {
        let page = try await Open(Self.writing)
        func at(_ word: String) -> Int { (page.view.string as NSString).range(of: word).location }
        let edits: [(String, () -> Void)] = [
            ("a letter", { page.type("x", at: at("shoes")) }),
            ("a new line", { page.type("\n", at: at("and xshoes")) }),
            ("an address", { page.type(" https://example.org/a", at: NSMaxRange((page.view.string as NSString).range(of: "Last line"))) }),
            ("two edits in one go", { page.type("One ", at: at("Scarf")); page.type("Two ", at: at("Packing")) }),
            ("lines joined", {
                page.view.setSelectedRange(NSRange(location: at("One Scarf") - 1, length: 1))
                page.view.deleteBackward(nil)
            }),
            ("many lines gone", {
                page.view.setSelectedRange(NSRange(location: at("and xshoes"), length: at("Take less") + 5 - at("and xshoes")))
                page.view.deleteBackward(nil)
            }),
            ("lines pasted", { page.type("one\ntwo https://example.com\nthree", at: at("Last line")) }),
            ("in a ticked subtask", { page.type("big ", at: at("Charger")) }),
            ("taken back", { page.editor.undoManager(for: page.view)?.undo() }),
        ]
        for (name, edit) in edits {
            edit()
            await page.settle()
            let now = NSAttributedString(attributedString: page.editor.storage)
            page.editor.restyle()
            #expect(now.isEqual(to: page.editor.storage), "\(name)")
        }
        try await page.saved()
        await page.close()
    }

    @Test func anEditStylesOnlyItsLines() {
        // Lines 0-6, 6-12, 12-18: an edit in the middle of one, at its start (it borders the line before), and past the end.
        let lines = [NSRange(location: 0, length: 6), NSRange(location: 6, length: 6), NSRange(location: 12, length: 6)]
        func touched(_ location: Int, _ length: Int) -> [Int] {
            lines.indices.filter { PageEditor.borders(lines[$0], on: NSRange(location: location, length: length)) }
        }
        #expect(touched(8, 1) == [1])
        #expect(touched(6, 1) == [0, 1])
        #expect(touched(18, 0) == [2])
        #expect(touched(3, 10) == [0, 1, 2])
    }

    @Test func editsBeforeStylingAddUp() {
        func edits(_ list: (at: Int, old: Int, new: Int)...) -> NSRange? {
            list.reduce(nil as NSRange?) { PageEditor.touched($0, edited: NSRange(location: $1.at, length: $1.new), delta: $1.new - $1.old) }
        }
        #expect(edits((10, 0, 1)) == NSRange(location: 10, length: 1))
        #expect(edits((10, 0, 1), (11, 0, 1)) == NSRange(location: 10, length: 2))
        // One before pushes the first along; one after reaches on; deleting around it covers it.
        #expect(edits((10, 0, 2), (3, 0, 4)) == NSRange(location: 3, length: 13))
        #expect(edits((3, 0, 4), (20, 5, 1)) == NSRange(location: 3, length: 18))
        #expect(edits((10, 0, 2), (8, 6, 0)) == NSRange(location: 8, length: 0))
    }

    // MARK: Saving

    /// Saving the page draws nothing outside it: the lists hear only of other changes.
    @Test func savingThePageLeavesTheListsAlone() async throws {
        let page = try await Open(Self.writing)
        var lists = 0, pages = 0
        let center = NotificationCenter.default
        let observers = [
            center.addObserver(forName: .storeDidChange, object: page.model, queue: nil) { _ in MainActor.assumeIsolated { lists += 1 } },
            center.addObserver(forName: .pagesDidChange, object: page.model, queue: nil) { _ in MainActor.assumeIsolated { pages += 1 } },
        ]
        defer { observers.forEach(center.removeObserver) }
        page.type("Warm ", at: 0)
        try await page.saved()
        #expect(pages > 0)
        // (A minute can turn meanwhile: that's one, and it isn't the save's.)
        #expect(lists <= 1)
        let id = page.taskID
        lists = 0
        try await page.model.engine.updateTask(id) { $0.title = "Pack the bag" }
        await page.settle()
        #expect(lists >= 1)
        await page.close()
    }

    /// Someone else's writing, merged into the store, shows here (and only if it's new here).
    @Test func someoneElsesWritingIsDrawn() async throws {
        let page = try await Open(Self.writing)
        page.model.selection = nil
        let stored = try #require(try page.model.store.page(forTask: page.taskID))
        try await page.model.engine.editPage(taskID: page.taskID, [.append([.text("From Ben")])])
        #expect(!page.view.string.contains("From Ben"))
        page.editor.pagesChanged()
        #expect(page.view.string.contains("From Ben"))
        #expect(stored.body != (try page.model.store.page(forTask: page.taskID))?.body)
        await page.close()
    }

    /// The hint's place is found when it shows, not on every key: it's on the caret's line then too.
    @Test func theHintIsOnItsLineWhenItComesBack() async throws {
        let page = try await Open { _, _ in }
        page.window.makeFirstResponder(page.view)
        let empty = page.editor.hintTop
        page.type("Socks\nShoes", at: 0)
        await page.settle()
        #expect(!page.editor.hintShows)
        page.view.selectAll(nil)
        page.view.deleteBackward(nil)
        await page.settle()
        #expect(page.editor.hintShows)
        #expect(page.editor.hintTop == page.editor.hintBaseline)
        #expect(page.editor.hintTop == empty)
        try await page.saved()
        await page.close()
    }
}

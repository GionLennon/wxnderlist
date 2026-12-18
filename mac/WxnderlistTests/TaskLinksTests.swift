import AppKit
import Testing
import WxCore
@testable import Wxnderlist

/// Copy Link's pasteboard (written to a pasteboard of the test's own, never the person's).
@MainActor @Suite struct TaskLinksTests {
    let a = TaskRecord(id: "0193a5b2-7c1d-7e2f-8a3b-4c5d6e7f8091", revision: 1, listID: "l", title: "Buy milk", position: "a0")
    let b = TaskRecord(id: "0193a5b2-7c1d-7e2f-8a3b-4c5d6e7f8092", revision: 1, listID: "l", title: "Call Ann", position: "a1")

    @Test func oneToDoIsALinkTitledByIt() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        TaskLinks.write([a], to: board)
        #expect(board.string(forType: .string) == "wx://task/\(a.id)")
        #expect(board.string(forType: .URL) == "wx://task/\(a.id)")
        #expect(board.string(forType: TaskLinks.urlName) == "Buy milk")
        // Apps that read URLs (Notes, Mail) get it as one.
        #expect((board.readObjects(forClasses: [NSURL.self]) as? [URL])?.first?.absoluteString == "wx://task/\(a.id)")
    }

    @Test func aListsLinkIsTitledByIt() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        TaskLinks.write(ListLink.string(for: a.id), title: "Groceries", to: board)
        #expect(board.string(forType: .string) == "wx://list/\(a.id)")
        #expect(board.string(forType: .URL) == "wx://list/\(a.id)")
        #expect(board.string(forType: TaskLinks.urlName) == "Groceries")
    }

    @Test func severalAreALineEach() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        TaskLinks.write([a, b], to: board)
        #expect(board.string(forType: .string) == "Buy milk — wx://task/\(a.id)\nCall Ann — wx://task/\(b.id)")
        #expect(board.string(forType: .URL) == nil)
    }

    @Test func bothSchemesAreToDoLinks() {
        #expect(TaskLinks.isTaskLink(URL(string: "wx://task/\(a.id)")!))
        #expect(TaskLinks.isTaskLink(URL(string: "WXNDERLIST://Task/\(a.id)")!))
        #expect(!TaskLinks.isTaskLink(URL(string: "wxnderlist://join/abc")!))
        #expect(!TaskLinks.isTaskLink(URL(string: "https://example.com/task/\(a.id)")!))
    }
}

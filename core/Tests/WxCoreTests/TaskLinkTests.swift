import Foundation
import Testing
@testable import WxCore

@Suite struct TaskLinkTests {
    struct Vectors: Decodable {
        struct Build: Decodable { let id: String; let link: String; let web_path: String }
        struct Parse: Decodable { let input: String; let id: String? }
        let build: [Build]
        let parse: [Parse]
    }

    let vectors = try! Fixtures.load("task_links.json", as: Vectors.self)

    @Test func builds() {
        for c in vectors.build {
            #expect(TaskLink.string(for: c.id) == c.link)
            #expect(TaskLink.url(for: c.id).absoluteString == c.link)
            #expect(TaskLink.webPath(for: c.id) == c.web_path)
            // What's copied reads back.
            #expect(TaskLink.id(from: c.link) == c.id)
        }
    }

    @Test func parses() {
        for c in vectors.parse {
            #expect(TaskLink.id(from: c.input) == c.id, "\(c.input.debugDescription)")
        }
    }

    @Test func copiedText() {
        let a = "0193a5b2-7c1d-7e2f-8a3b-4c5d6e7f8091", b = "0193a5b2-7c1d-7e2f-8a3b-4c5d6e7f8092"
        #expect(TaskLink.text(for: [(a, "Buy milk")]) == "wx://task/\(a)")
        #expect(TaskLink.text(for: [(a, "Buy milk"), (b, "Call Ann")]) == "Buy milk — wx://task/\(a)\nCall Ann — wx://task/\(b)")
    }

    /// wx task (and every wx command and wx mcp tool that takes a to-do) reads references this way.
    @Test func resolver() {
        let a = "0193a5b2-7c1d-7e2f-8a3b-4c5d6e7f8091", b = "0193a5b2-7c1d-7e2f-8a3b-4c5d6e7f8092"
        let tasks = [
            TaskRecord(id: a, revision: 1, listID: "l", title: "Buy milk", position: "a0"),
            TaskRecord(id: b, revision: 1, listID: "l", title: "Call Ann", position: "a1"),
        ]
        func ids(_ q: String) -> [String] { TaskLink.matching(q, in: tasks).map(\.id) }
        #expect(ids("wx://task/\(a)") == [a])
        #expect(ids("wxnderlist://task/\(b)") == [b])
        #expect(ids("WX://TASK/\(a.uppercased())/") == [a])
        #expect(ids("https://app.wxnderlist.app/app/tasks/\(b)") == [b])
        #expect(ids(a) == [a])
        #expect(ids(a.uppercased()) == [a])
        // An id's start matches both (they share it); its end tells them apart.
        #expect(ids("0193a5b2") == [a, b])
        #expect(ids("8092") == [b])
        #expect(ids("buy MILK") == [a])
        // A link to a to-do that isn't here names nothing (not a title).
        #expect(ids("wx://task/0193a5b2-7c1d-7e2f-8a3b-4c5d6e7f8099") == [])
        #expect(ids("abc") == [])
    }
}

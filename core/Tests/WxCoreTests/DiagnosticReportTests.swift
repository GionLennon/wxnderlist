import Foundation
import Testing
@testable import WxCore

/// The diagnostic report (fixtures/diagnostic_report.json, docs/diagnostics.md): its exact text
/// for fixed facts, and never a word anyone wrote, gathered from a store full of them.
@Suite(.serialized)
struct DiagnosticReportTests {
    struct Seeded: Decodable {
        let list, privateFolder, sharedFolder, task, completedTask, subtask, comment, note, file: String
        let personName, personEmail, myName, myEmail, token, serverMessage: String
        var all: [String] { [list, privateFolder, sharedFolder, task, completedTask, subtask, comment, note, file, personName, personEmail, myName, myEmail, token, serverMessage] }
    }

    struct Case: Decodable {
        let facts: DiagnosticReport.Facts
        let text: String
    }

    struct Fixture: Decodable {
        let facts: DiagnosticReport.Facts
        let text: String
        let signedOut: Case
        enum CodingKeys: String, CodingKey { case facts, text, signedOut = "signed_out" }
    }

    struct Words: Decodable { let seeded: Seeded }

    static var data: Data { get throws { try Data(contentsOf: Fixtures.directory.appendingPathComponent("diagnostic_report.json")) } }

    static func fixture() throws -> Fixture {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Fixture.self, from: data)
    }

    static func seeded() throws -> Seeded {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Words.self, from: data).seeded
    }

    @Test func theTextForFixedFacts() throws {
        let f = try Self.fixture()
        #expect(DiagnosticReport.text(from: f.facts) == f.text)
        #expect(DiagnosticReport.text(from: f.signedOut.facts) == f.signedOut.text)
        // Well under the server's limit (fixtures/limits.json), even with a full log.
        var full = f.facts
        full.problems = (0..<80).map { _ in .init(at: f.facts.generatedAt, kind: "sync", message: "the server answered 503 (server_unavailable)") }
        let text = DiagnosticReport.text(from: full)
        #expect(text.split(separator: "\n").filter { $0.hasSuffix("(server_unavailable)") }.count == DiagnosticLog.capacity)
        #expect(text.utf8.count < Limits().diagnosticReportBytes / 4)
    }

    @Test func aStoreFullOfWordsGivesNoneOfThem() async throws {
        let seeded = try Self.seeded()
        let store = try Store(path: nil)
        try store.setMeta("user_id", "me")
        try store.write { db in
            try UserRecord(id: "me", revision: 1, rootID: nil, name: seeded.myName, email: seeded.myEmail, avatarKey: nil, kind: "person", ownerID: nil).insert(db)
            try UserRecord(id: "friend", revision: 1, rootID: nil, name: seeded.personName, email: seeded.personEmail, avatarKey: nil, kind: "person", ownerID: nil).insert(db)
            try ListRecord(id: "l1", revision: 1, title: seeded.list, position: "a0").insert(db)
            try PrivateFolderRecord(id: "pf", revision: 1, userID: "me", title: seeded.privateFolder, sidebarPosition: "a0").insert(db)
            try SharedFolderRecord(id: "sf", revision: 1, title: seeded.sharedFolder, createdByID: "friend").insert(db)
            try TaskRecord(id: "t1", revision: 1, listID: "l1", title: seeded.task, position: "a0").insert(db)
            var done = TaskRecord(id: "t2", revision: 1, listID: "l1", title: seeded.completedTask, position: "a1")
            done.completed = true
            try done.insert(db)
            try SubtaskRecord(id: "s1", revision: 1, taskID: "t1", listID: "l1", title: seeded.subtask, completed: false, position: "a0", createdByID: nil).insert(db)
            try CommentRecord(id: "c1", revision: 1, taskID: "t1", listID: "l1", authorID: "friend", text: seeded.comment, editedAt: nil).insert(db)
            try NoteRecord(id: "n1", revision: 1, taskID: "t1", listID: "l1", body: Data(seeded.note.utf8), plainText: seeded.note, checklist: [], checklistTotal: 0, checklistDone: 0, createdByID: nil).insert(db)
            try FileRecord(id: "f1", revision: 1, taskID: "t1", listID: "l1", uploaderID: "friend", name: seeded.file, contentType: "application/pdf", byteSize: 1, state: "ready").insert(db)
            try SettingRecord(id: "s-theme", revision: 1, userID: "me", key: "theme", value: "Mint").insert(db)
        }
        let transport = SocketTransport(baseURL: URL(string: "https://wx.example.org")!, token: seeded.token, userID: "me")
        let engine = try SyncEngine(store: store, transport: transport, userID: "me")
        let coordinator = SyncCoordinator(engine: engine, transport: transport, watchNetwork: false)
        // Problems whose errors carry words: a server's message, a refusal's reason.
        let log = DiagnosticLog()
        log.record("edit", error: ApiError(status: 422, body: ["error": "invalid", "message": .string(seeded.serverMessage)]))
        log.record("edit", error: SyncEngine.EngineError.invalid(seeded.serverMessage))
        log.record("edit", error: SyncEngine.EngineError.notFound(seeded.task))
        log.record("edit", error: ApiError(status: 409, body: ["error": .string(seeded.list)]))

        let facts = await DiagnosticReport.gather(platform: "macOS", server: "https://wx.example.org/some/path?token=\(seeded.token)", store: store,
                                                  coordinator: coordinator, status: .failed(seeded.serverMessage), window: .init(width: 900, height: 700),
                                                  screen: nil, log: log)
        let text = DiagnosticReport.text(from: facts)
        for words in seeded.all {
            #expect(!text.contains(words), "the report says \(words)")
        }
        #expect(!text.contains("Margaret") && !text.contains("theodora"))
        // What it does say: the counts, the account and the server's host, the problems' kinds.
        #expect(facts.counts == .init(lists: 1, folders: 2, openTodos: 1, completedTodos: 1, subtasks: 1, comments: 1, files: 1))
        #expect(text.contains("Lists: 1\nFolders: 2\nTo-dos: 1 open, 1 completed\nSubtasks: 1\nComments: 1\nFiles: 1\n"))
        #expect(text.contains("Server: wx.example.org\n"))
        #expect(text.contains("Account: person, id me\n"))
        #expect(text.contains("Sync: failed\nConnected: no\n"))
        #expect(text.contains("Theme: Mint\n") && text.contains("Window: 900x700\nScreen: unknown\n"))
        #expect(log.entries.map(\.message) == ["the server answered 422 (invalid)", "refused before sending", "not found", "the server answered 409"])
    }

    struct Dialog: Decodable {
        let intro, code, supportEmail, sent, sentWithoutAddress, copyInstead, copyInsteadWithoutAddress: String
    }
    struct DialogWords: Decodable { let dialog: Dialog }

    /// What the dialog says is true (the email carries the sender's name and email) and names the
    /// server's own support address, from its answer, never a built-in one.
    @Test func theDialogSaysWhatGoesWithItAndWhereToWrite() throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let d = try decoder.decode(DialogWords.self, from: Self.data).dialog
        #expect(DiagnosticReport.intro == d.intro)
        #expect(DiagnosticReport.sent(code: d.code, support: d.supportEmail) == d.sent)
        #expect(DiagnosticReport.sent(code: d.code, support: nil) == d.sentWithoutAddress)
        #expect(DiagnosticReport.copyInstead(support: d.supportEmail) == d.copyInstead)
        #expect(DiagnosticReport.copyInstead(support: nil) == d.copyInsteadWithoutAddress)

        // The server's answer: a sent one, a failed one (502 says where to send it by hand), one
        // from a server with no support address (503), and one from a server that doesn't say.
        #expect(DiagnosticReport.Receipt(reply: ["code": .string(d.code), "support_email": .string(d.supportEmail)]) == .init(code: d.code, support: d.supportEmail))
        #expect(DiagnosticReport.Receipt(reply: ["code": .string(d.code)]) == .init(code: d.code, support: nil))
        #expect(DiagnosticReport.Receipt(reply: ["support_email": .string(d.supportEmail)]) == nil)
        let failed = ApiError(status: 502, body: ["error": "not_sent", "message": "Couldn't send it just now. Try again later.", "support_email": .string(d.supportEmail)])
        #expect(DiagnosticReport.support(in: failed) == d.supportEmail)
        #expect(DiagnosticReport.support(in: ApiError(status: 503, body: ["error": "no_support_address"])) == nil)
        #expect(DiagnosticReport.support(in: ApiError(status: 502, body: ["support_email": " "])) == nil)
        #expect(DiagnosticReport.support(in: URLError(.notConnectedToInternet)) == nil)
        // No address is built in.
        for words in [d.sentWithoutAddress, d.copyInsteadWithoutAddress, DiagnosticReport.intro] { #expect(!words.contains("@")) }
    }

    @Test func theLogKeepsTheLastFifty() {
        let log = DiagnosticLog()
        for n in 0..<70 { log.record("sync", "problem \(n)", at: Date(timeIntervalSince1970: Double(n))) }
        #expect(log.entries.count == 50)
        #expect(log.entries.first?.message == "problem 20" && log.entries.last?.message == "problem 69")
    }

    @Test func accountKinds() throws {
        let store = try Store(path: nil)
        #expect(DiagnosticReport.accountKind(store) == nil)
        try store.setMeta("user_id", "me")
        try store.write { db in
            try UserRecord(id: "me", revision: 1, rootID: nil, name: "", email: "x@guests.wxnderlist.invalid", avatarKey: nil, kind: "person", ownerID: nil).insert(db)
        }
        #expect(DiagnosticReport.accountKind(store) == "guest")
        try store.write { db in
            try UserRecord(id: "me", revision: 2, rootID: nil, name: "", email: "a@agents.example", avatarKey: nil, kind: "agent", ownerID: "o").update(db)
        }
        #expect(DiagnosticReport.accountKind(store) == "agent")
        #expect(DiagnosticReport.host("http://localhost:4123/x") == "localhost")
        #expect(DiagnosticReport.host(nil) == nil)
    }
}

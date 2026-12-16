import Foundation
import Testing
@testable import WxCore

/// What's captured in one account never ends up in another, and an import that's cut short
/// finishes. (`ExtensionFiles` holds one session for the process, so these run one by one.)
@Suite(.serialized) struct ExtensionFilesTests {
    private func folder() throws -> URL {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("extension-files-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }
    private func engine(_ userID: String) throws -> SyncEngine { try SyncEngine(store: Store(), transport: NoServer(), userID: userID) }
    private let auth = WidgetActions.Auth(server: "https://example.com", token: "t")

    @Test func aCaptureWaitsForItsOwnAccount() async throws {
        let base = try folder()
        defer { try? FileManager.default.removeItem(at: base) }
        let ann = try engine("ann"), bob = try engine("bob")
        let private_ = try await ann.createList(title: "Private")
        let anns = try await ann.createList(title: "Inbox"), bobs = try await bob.createList(title: "Inbox")

        ExtensionFiles.begin(userID: "ann", base: base)
        try SharedInbox.add(.init(title: "For Ann's list", listID: private_.id), base: base)
        try SharedInbox.add(.init(title: "For Ann"), base: base)
        ExtensionFiles.clear(base: base)
        try SharedInbox.add(.init(title: "Nobody signed in"), base: base)

        ExtensionFiles.begin(userID: "bob", base: base)
        #expect(try await bob.importShared(into: bobs.id, base: base).map(\.title) == ["Nobody signed in"])
        #expect(SharedInbox.pending(for: "bob", base: base).isEmpty)
        #expect(SharedInbox.pending(base: base).count == 2)

        let back = try await ann.importShared(into: anns.id, base: base)
        #expect(Set(back.map(\.title)) == ["For Ann's list", "For Ann"])
        #expect(back.first { $0.title == "For Ann's list" }?.listID == private_.id)
        #expect(SharedInbox.pending(base: base).isEmpty)
    }

    /// From before captures said whose they are: one for a list that isn't here stays put.
    @Test func anOldCaptureForAListThatIsntHereIsntTaken() async throws {
        let base = try folder()
        defer { try? FileManager.default.removeItem(at: base) }
        let bob = try engine("bob")
        let inbox = try await bob.createList(title: "Inbox")
        try SharedInbox.add(.init(title: "Someone's", listID: "elsewhere"), base: base)
        #expect(try await bob.importShared(into: inbox.id, base: base).isEmpty)
        #expect(SharedInbox.pending(base: base).count == 1)
    }

    @Test func signingOutLeavesNothingAndAPublishOnItsWayCantPutItBack() async throws {
        let base = try folder()
        defer { try? FileManager.default.removeItem(at: base) }
        let ann = try engine("ann")
        let inbox = try await ann.createList(title: "Secret list")
        _ = try await ann.createTask(listID: inbox.id, title: "Secret to-do", dueDate: Store.localDate())
        ExtensionFiles.begin(userID: "ann", base: base)
        #expect(ExtensionFiles.publish(ann.store, userID: "ann", auth: auth, base: base))
        #expect(SharedInbox.lists(base: base).map(\.title) == ["Secret list"])
        #expect(WidgetSnapshot.load(base: base)?.items.map(\.title) == ["Secret to-do"])
        WidgetActions.setQueue(["x"], base: base)

        ExtensionFiles.clear(base: base)
        ExtensionFiles.publish(ann.store, userID: "ann", auth: auth, base: base)
        ExtensionFiles.begin(userID: "bob", base: base)
        ExtensionFiles.publish(ann.store, userID: "ann", auth: auth, base: base)
        #expect(SharedInbox.lists(base: base).isEmpty)
        #expect(WidgetSnapshot.load(base: base) == .empty)
        #expect(WidgetActions.loadAuth(base: base) == nil)
        #expect(WidgetActions.queued(base: base).isEmpty)
        let left = try FileManager.default.subpathsOfDirectory(atPath: base.path).map { (try? String(contentsOf: base.appendingPathComponent($0), encoding: .utf8)) ?? "" }
        #expect(!left.contains { $0.contains("Secret") })
    }

    /// Cut short after each of its steps, then run again: one whole capture, with everything once.
    @Test(arguments: 0...3) func anImportCutShortFinishes(_ done: Int) async throws {
        let base = try folder()
        defer { try? FileManager.default.removeItem(at: base) }
        let e = try engine("me")
        let list = try await e.createList(title: "Inbox")
        let item = SharedInbox.Item(title: "Reading", url: "https://example.org", text: "selection", snapshotPath: "\(UUID().uuidString)-snapshot.png")
        try SharedInbox.add(item, base: base)
        let snapshot = try #require(SharedInbox.directory(base: base)).appendingPathComponent(item.snapshotPath!)
        try Data("png".utf8).write(to: snapshot)

        _ = try await e.createTask(listID: list.id, title: item.title, id: item.id, atTop: true)
        if done >= 1 { try await e.updateTask(item.id) { $0.kind = .link; $0.url = item.url } }
        if done >= 2 { _ = try await e.writeAtEndOfPage(taskID: item.id, text: "selection") }
        if done >= 3 {
            let kept = FileManager.default.temporaryDirectory.appendingPathComponent("wx-snapshot-\(item.id)-\(snapshot.lastPathComponent)")
            try Data("png".utf8).write(to: kept)
            _ = try await e.attachFile(to: item.id, path: kept.path, contentType: "image/png")
        }

        let added = try #require(try await e.importShared(into: list.id, base: base).first)
        #expect(added.kind == .link && added.url == "https://example.org")
        #expect(try e.store.page(forTask: item.id)?.plainText.components(separatedBy: "selection").count == 2)
        #expect(try e.store.files(forTask: item.id).count == 1)
        #expect(try e.store.tasks(inList: list.id).count == 1)
        #expect(SharedInbox.pending(base: base).isEmpty)
        #expect(!FileManager.default.fileExists(atPath: snapshot.path))
    }

    /// An email's link is a link on the to-do: once too.
    @Test func anEmailCutShortGetsItsLinkOnce() async throws {
        let base = try folder()
        defer { try? FileManager.default.removeItem(at: base) }
        let e = try engine("me")
        let list = try await e.createList(title: "Inbox")
        let item = SharedInbox.Item.email(subject: "Hi", sender: "Jo", messageID: "1@example.com")
        for _ in 0..<2 {
            try SharedInbox.add(item, base: base)
            _ = try await e.importShared(into: list.id, base: base)
        }
        #expect(try e.store.links(forTask: item.id).count == 1)
    }

    /// Safari's button: the page it read, with its picture, goes to the account signed in when it was clicked.
    @Test func safarisCaptureIsMarkedAndAddedWhole() async throws {
        let base = try folder()
        defer { try? FileManager.default.removeItem(at: base) }
        let me = try engine("me"), other = try engine("other")
        let inbox = try await me.createList(title: "Inbox"), theirs = try await other.createList(title: "Inbox")
        ExtensionFiles.begin(userID: "me", base: base)
        let png = "data:image/png;base64," + Data("png".utf8).base64EncodedString()
        try SharedInbox.addCapture(page: ["url": "https://example.org/a", "title": "An article", "description": "About things",
                                          "selection": "a quote", "snapshot": png], base: base, throwing: ())
        #expect(SharedInbox.pending(base: base).first?.userID == "me")
        #expect(try await other.importShared(into: theirs.id, base: base).isEmpty)
        let added = try #require(try await me.importShared(into: inbox.id, base: base).first)
        #expect(added.title == "An article" && added.kind == .link && added.url == "https://example.org/a")
        #expect(try me.store.files(forTask: added.id).count == 1)
        #expect(try me.store.page(forTask: added.id)?.plainText.contains("a quote") == true)
    }
}


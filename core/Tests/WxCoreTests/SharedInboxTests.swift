import Foundation
import Testing
@testable import WxCore

struct SharedInboxTests {
    func tempDir() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("shared-inbox-\(UUID().uuidString)")
    }

    @Test func titlesComeFromThePageTheFirstLineOrTheLink() {
        let page = SharedInbox.Item.from(text: nil, url: "https://example.com/recipes/soup", pageTitle: "Tomato soup")
        #expect(page?.title == "Tomato soup")
        #expect(page?.note == nil && page?.link == "https://example.com/recipes/soup")

        let text = SharedInbox.Item.from(text: "Call the plumber\nabout the kitchen sink", url: nil)
        #expect(text?.title == "Call the plumber")
        #expect(text?.note == "Call the plumber\nabout the kitchen sink")

        let oneLine = SharedInbox.Item.from(text: "Buy stamps", url: nil)
        #expect(oneLine?.title == "Buy stamps")
        #expect(oneLine?.note == nil)

        let link = SharedInbox.Item.from(text: nil, url: "https://example.com/a/b/")
        #expect(link?.title == "example.com/a/b")

        let both = SharedInbox.Item.from(text: "Read later https://example.com/x", url: "https://example.com/x")
        #expect(both?.title == "Read later")
        #expect(both?.note == nil && both?.link == "https://example.com/x")

        #expect(SharedInbox.Item.from(text: "  ", url: nil) == nil)
    }

    @Test func anEmailIsAToDoWithItsMessageLinkAPageIsALinkItem() async throws {
        let base = tempDir()
        defer { try? FileManager.default.removeItem(at: base) }
        let engine = try SyncEngine(store: try Store(), transport: NoServer(), userID: "me")
        let inbox = try await engine.createList(title: "Inbox")
        let reading = try await engine.createList(title: "Reading")

        let email = SharedInbox.Item(title: "Icons", url: "message://%3Cicons@example.com%3E", createdAt: Date(timeIntervalSince1970: 1),
                                     linkTitle: "Juno: Icons", siteName: "Mail")
        let page = SharedInbox.Item(title: "Grout colours", url: "https://example.com/grout", text: "warm greys are in", listID: reading.id,
                                    createdAt: Date(timeIntervalSince1970: 2), linkTitle: "Grout colours")
        let elsewhere = SharedInbox.Item(title: "Read later", url: "https://example.com/later", createdAt: Date(timeIntervalSince1970: 3))
        for item in [email, page, elsewhere] { try SharedInbox.add(item, base: base) }
        _ = try await engine.importShared(into: inbox.id, base: base)

        // The email: a to-do in the Inbox with the message link (named by its subject).
        let mail = try await engine.task(email.id)
        #expect(mail.kind == .todo && mail.listID == inbox.id)
        #expect(try engine.store.links(forTask: email.id).map(\.label) == ["Juno: Icons"])
        // The page: a link item in the list it names; the selection is on its page (never a note row).
        let item = try await engine.task(page.id)
        #expect(item.kind == .link && item.url == "https://example.com/grout" && item.listID == reading.id)
        #expect(try engine.store.page(forTask: page.id)?.plainText == "warm greys are in")
        #expect(try engine.store.notes(forTask: page.id).isEmpty)
        // A page with no list named: a link item in the Inbox.
        let later = try await engine.task(elsewhere.id)
        #expect(later.kind == .link && later.url == "https://example.com/later" && later.listID == inbox.id)
    }

    @Test func aSharedPageCarriesWhatItSaysAboutItself() {
        let item = SharedInbox.Item.from(page: ["url": "https://www.example.com/grout", "title": "Grout colours", "description": "Warm greys",
                                                "image": "https://example.com/g.jpg", "site": "", "selection": "  warm greys are in  "])
        #expect(item?.title == "Grout colours" && item?.link == "https://www.example.com/grout")
        #expect(item?.linkDescription == "Warm greys" && item?.imageURL == "https://example.com/g.jpg" && item?.siteName == "example.com")
        #expect(item?.note == "warm greys are in")
        // No title: the address.
        #expect(SharedInbox.Item.from(page: ["url": "https://example.com/a", "title": "", "selection": ""])?.title == "example.com/a")
        #expect(SharedInbox.Item.from(page: ["title": "No address"]) == nil)
        // An image that isn't an address is dropped.
        #expect(SharedInbox.Item.from(page: ["url": "https://example.com", "image": "javascript:x"])?.imageURL == nil)
    }

    @Test func safarisButtonCapturesThePageWithASnapshot() async throws {
        let base = tempDir()
        defer { try? FileManager.default.removeItem(at: base) }
        let engine = try SyncEngine(store: try Store(), transport: NoServer(), userID: "me")
        let inbox = try await engine.createList(title: "Inbox")
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]).base64EncodedString()
        #expect(SharedInbox.addCapture(page: ["url": "https://example.com/grout", "title": "Grout colours", "selection": "warm greys",
                                              "snapshot": "data:image/jpeg;base64,\(jpeg)"], base: base))
        #expect(!SharedInbox.addCapture(page: ["title": "no address"], base: base))
        // A snapshot that isn't an image is ignored (the page is still captured).
        #expect(SharedInbox.addCapture(page: ["url": "https://example.com/b", "snapshot": "data:text/html;base64,PGI+"], base: base))

        let added = try await engine.importShared(into: inbox.id, base: base)
        // The page is a link item, with the snapshot as its file.
        let grout = try #require(added.first { $0.title == "Grout colours" })
        #expect(grout.kind == .link && grout.url == "https://example.com/grout")
        #expect(try engine.store.files(forTask: grout.id).count == 1)
        #expect(try engine.store.page(forTask: grout.id)?.plainText == "warm greys")
        let other = try #require(added.first { $0.title == "example.com/b" })
        #expect(try engine.store.files(forTask: other.id).isEmpty)
        // The snapshot file was taken in and removed from the shared folder.
        #expect(try FileManager.default.contentsOfDirectory(atPath: SharedInbox.directory(base: base)!.path).isEmpty)
    }

    @Test func importingAddsToDosWithNotesOnceEvenIfRunTwice() async throws {
        let base = tempDir()
        defer { try? FileManager.default.removeItem(at: base) }
        let engine = try SyncEngine(store: try Store(), transport: NoServer(), userID: "me")
        let list = try await engine.createList(title: "Inbox")

        let first = SharedInbox.Item(title: "Tomato soup", url: "https://example.com/soup", createdAt: Date(timeIntervalSince1970: 1))
        let second = SharedInbox.Item(title: "Buy stamps", createdAt: Date(timeIntervalSince1970: 2))
        try SharedInbox.add(second, base: base)
        try SharedInbox.add(first, base: base)
        #expect(SharedInbox.pending(base: base).map(\.title) == ["Tomato soup", "Buy stamps"])

        let added = try await engine.importShared(into: list.id, base: base)
        #expect(added.map(\.title) == ["Tomato soup", "Buy stamps"])
        // Captures go to the top, the newest first (whatever "New to-dos go" says).
        #expect(try engine.store.sortedTasks(inList: list.id).map(\.title) == ["Buy stamps", "Tomato soup"])
        let soup = try await engine.task(first.id)
        #expect(soup.kind == .link && soup.url == "https://example.com/soup")
        #expect(try engine.store.notes(forTask: first.id).isEmpty)
        #expect(SharedInbox.pending(base: base).isEmpty)

        // An item for a chosen list goes there; one of mine for a list that's gone goes to the Inbox.
        let trip = try await engine.createList(title: "Trip")
        var forTrip = SharedInbox.Item(title: "Pack sunscreen")
        forTrip.listID = trip.id
        var forGone = SharedInbox.Item(title: "Orphan")
        forGone.listID = "01900000-0000-7000-8000-000000000000"
        forGone.userID = "me"
        try SharedInbox.add(forTrip, base: base)
        try SharedInbox.add(forGone, base: base)
        _ = try await engine.importShared(into: list.id, base: base)
        #expect(try engine.store.tasks(inList: trip.id).map(\.title) == ["Pack sunscreen"])
        #expect(try engine.store.tasks(inList: list.id).map(\.title).contains("Orphan"))

        // The lists the share sheet offers round-trip through the app group.
        #expect(SharedInbox.saveLists([.init(id: list.id, title: "Inbox"), .init(id: trip.id, title: "Trip")], base: base))
        #expect(!SharedInbox.saveLists([.init(id: list.id, title: "Inbox"), .init(id: trip.id, title: "Trip")], base: base))
        #expect(SharedInbox.lists(base: base).map(\.title) == ["Inbox", "Trip"])

        // A leftover file (say the app crashed before removing it) doesn't duplicate.
        try SharedInbox.add(first, base: base)
        _ = try await engine.importShared(into: list.id, base: base)
        #expect(try engine.store.tasks(inList: list.id).count == 3)
    }
}

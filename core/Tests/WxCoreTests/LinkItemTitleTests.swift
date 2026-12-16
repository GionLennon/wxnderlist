import Foundation
import Testing
@testable import WxCore

/// A link item added as a bare address ("github.com") takes the page's own title once it's read;
/// one someone named keeps its name. Pages come from a preview cache on disk: no network.
struct LinkItemTitleTests {
    func previews(_ pages: [String: String?]) async throws -> LinkPreviews {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("wx-link-titles-\(UUID().uuidString)")
        let previews = LinkPreviews(directory: dir)
        for (url, title) in pages {
            let data = try JSONEncoder().encode(LinkPreview(title: title))
            try data.write(to: dir.appendingPathComponent(await previews.key(url) + ".json"))
        }
        return previews
    }

    @Test func bareAddressesTakeThePageTitle() async throws {
        let store = try Store()
        try store.setMeta("user_id", "me")
        let engine = try SyncEngine(store: store, transport: NoServer(), userID: "me")
        let list = try await engine.createList(title: "Random")
        let bare = try await engine.addItem("https://www.github.com/noel-example", toList: list.id)
        let named = try await engine.addItem("My code https://github.com/other", toList: list.id)
        let unread = try await engine.addItem("https://shop.example/x", toList: list.id)
        let same = try await engine.addItem("https://example.com", toList: list.id)
        let todo = try await engine.createTask(listID: list.id, title: "github.com")
        #expect(bare.title == "github.com")
        let pages = try await previews([
            "https://www.github.com/noel-example": "  noel-example (Noel) · GitHub \n",
            "https://github.com/other": "Other · GitHub",
            "https://shop.example/x": nil,
            "https://example.com": "Example.com",
        ])
        await engine.titleLinkItemsFromPages(inList: list.id, previews: pages)
        let title = { (id: String) in try #require(try store.fetch(TaskRecord.self, id: id)).title }
        #expect(try title(bare.id) == "noel-example (Noel) · GitHub")
        #expect(try title(named.id) == "My code")
        #expect(try title(unread.id) == "shop.example")
        #expect(try title(same.id) == "example.com")
        #expect(try title(todo.id) == "github.com")
        // Read again: nothing left to name, nothing changes.
        await engine.titleLinkItemsFromPages(inList: list.id, previews: pages)
        #expect(try title(bare.id) == "noel-example (Noel) · GitHub")
    }

    /// Refresh Link Details reads the page again (not the kept copy) and takes its title, even over a
    /// name given; a page that can't be read changes nothing.
    @Test func refreshReadsThePageAgain() async throws {
        let store = try Store()
        try store.setMeta("user_id", "me")
        let engine = try SyncEngine(store: store, transport: NoServer(), userID: "me")
        let list = try await engine.createList(title: "Random")
        let item = try await engine.addItem("https://shop.example/camera", toList: list.id)
        let named = try await engine.addItem("My name for it https://shop.example/lens", toList: list.id)
        let gone = try await engine.addItem("Kept https://shop.example/gone", toList: list.id)
        let todo = try await engine.createTask(listID: list.id, title: "Call")
        // The shop's pages: their titles change between reads; "gone" can't be read.
        let reads = Counter()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("wx-link-refresh-\(UUID().uuidString)")
        let pages = LinkPreviews(directory: dir) { url in
            guard !url.path.hasSuffix("gone") else { return nil }
            let n = await reads.next()
            return ("<html><head><title>\(url.lastPathComponent) v\(n)</title></head></html>", url)
        }
        let title = { (id: String) in try #require(try store.fetch(TaskRecord.self, id: id)).title }
        await engine.titleLinkItemsFromPages(inList: list.id, previews: pages)
        #expect(try title(item.id) == "camera v1")
        // Kept: another look reads nothing new.
        await engine.titleLinkItemsFromPages(inList: list.id, previews: pages)
        #expect(await reads.count == 1)
        // Refreshed: read again, the new title taken, a given name too.
        #expect(await engine.refreshLinkItem(item.id, previews: pages))
        #expect(try title(item.id) == "camera v2")
        #expect(await engine.refreshLinkItem(named.id, previews: pages))
        #expect(try title(named.id) == "lens v3")
        // Can't be read: nothing changes. A to-do isn't a link.
        #expect(await engine.refreshLinkItem(gone.id, previews: pages) == false)
        #expect(try title(gone.id) == "Kept")
        #expect(await engine.refreshLinkItem(todo.id, previews: pages) == false)
        // The menu offers it for web link items only (an email's message:// has no page).
        #expect(try store.fetch(TaskRecord.self, id: item.id)?.isWebLink == true)
        #expect(todo.isWebLink == false)
        var mail = TaskRecord(id: "m", revision: 1, listID: list.id, title: "Receipt", position: "a0")
        mail.kind = .link
        mail.url = "message://%3Cabc@example.com%3E"
        #expect(mail.isWebLink == false)
    }
}

actor Counter {
    var count = 0
    func next() -> Int { count += 1; return count }
}

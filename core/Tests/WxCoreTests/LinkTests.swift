import Foundation
import Testing
@testable import WxCore

/// Links on a to-do: what counts as an address, what a link is called.
struct LinkTests {
    @Test func addressesNeedASchemeAndArentScripts() {
        #expect(LinkRecord.isAddress("https://example.com/grout"))
        #expect(LinkRecord.isAddress("message://%3Cabc@example.com%3E"))
        #expect(LinkRecord.isAddress("mailto:juno@example.com"))
        #expect(!LinkRecord.isAddress("example.com"))
        #expect(!LinkRecord.isAddress("javascript:alert(1)"))
        #expect(!LinkRecord.isAddress("data:text/html,hi"))
        #expect(!LinkRecord.isAddress("File:///Applications/Calculator.app"))
        #expect(!LinkRecord.isAddress("https://example.com/a b"))
    }

    @Test func aLinkIsCalledByItsTitleThenWhatItIs() {
        let page = LinkRecord(id: "l", revision: 1, taskID: "t", listID: "x", url: "https://www.example.com/grout/", position: "a0", createdByID: nil)
        #expect(page.label == "example.com/grout")
        var mail = page
        mail.url = "message://%3Cabc@example.com%3E"
        #expect(mail.label == "Email" && mail.isEmail)
        mail.title = "Juno: Icons"
        #expect(mail.label == "Juno: Icons")
        let write = LinkRecord(id: "w", revision: 1, taskID: "t", listID: "x", url: "mailto:juno@example.com", position: "a0", createdByID: nil)
        #expect(write.label == "juno@example.com" && write.symbol == "at" && mail.symbol == "envelope" && page.symbol == "globe")
    }

    @Test func anEmailToAnswer() {
        #expect(LinkRecord.mailURL(messageID: "<icons-1@example.com>") == "message://%3Cicons-1@example.com%3E")
        #expect(LinkRecord.mailURL(messageID: "a/b%c@x") == "message://%3Ca%2Fb%25c@x%3E")
        let item = SharedInbox.Item.email(subject: "Icons", sender: "Juno Doe <juno@example.com>", messageID: "<icons-1@example.com>")
        #expect(item.title == "Icons")
        #expect(item.url == "message://%3Cicons-1@example.com%3E" && item.linkTitle == "Icons" && item.siteName == "Juno Doe")
        #expect(SharedInbox.Item.email(subject: "", sender: "juno@example.com", messageID: "x@y").title == "Email from juno@example.com")
        #expect(SharedInbox.Item.email(subject: "", sender: "", messageID: "x@y").title == "Email")
    }

    @Test func clearedFieldsGoAsNull() throws {
        let link = LinkRecord(id: "l", revision: 1, taskID: "t", listID: "x", url: "https://example.com", position: "a0", createdByID: nil)
        let json = try link.json()
        #expect(json["title"] == .null && json["image_url"] == .null && json["snapshot_file_id"] == .null)
    }
}

/// Links against a running dev server (WX_SERVER_URL), like the subtask tests.
@Suite(.enabled(if: serverURL != nil), .serialized)
struct LinkIntegrationTests {
    @Test func linksSyncStayInOrderAndGoAway() async throws {
        let phone = try await Device.signIn("ann")
        let list = try await phone.engine.createList(title: "Inbox-ish")
        let task = try await phone.engine.createTask(listID: list.id, title: "Reply to Juno")
        let mail = try await phone.engine.addLink(to: task.id, url: "message://%3Cicons@example.com%3E", title: "Juno: Icons")
        let page = try await phone.engine.addLink(to: task.id, url: "https://example.com/grout")
        try await phone.engine.reorderLink(page.id, .before(mail.id))
        try await phone.engine.sync()
        #expect(try phone.store.allPending().isEmpty)

        let laptop = try await phone.anotherDevice(email: try phone.email())
        try await laptop.engine.sync()
        #expect(try laptop.store.links(forTask: task.id).map(\.label) == ["example.com/grout", "Juno: Icons"])

        // The page's description arrives later (fetched on a device), and syncs.
        try await laptop.engine.describeLink(page.id, title: "Grout colours", description: "Warm greys", imageURL: nil, siteName: "Example")
        try await laptop.engine.sync()
        try await phone.engine.sync()
        #expect(try phone.store.links(forTask: task.id).first?.title == "Grout colours")
        #expect(try phone.store.linkCounts(inList: list.id)[task.id] == 2)

        try await phone.engine.deleteLink(mail.id)
        try await phone.engine.sync()
        try await laptop.engine.sync()
        #expect(try laptop.store.links(forTask: task.id).map(\.id) == [page.id])
    }
}

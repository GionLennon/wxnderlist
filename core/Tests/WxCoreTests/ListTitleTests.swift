import Testing
@testable import WxCore

/// A list titled with an emoji first shows it as its icon in the sidebar: the
/// same cases as the server (fixtures/list_titles.json).
struct ListTitleTests {
    struct Cases: Decodable {
        struct Case: Decodable {
            let title: String
            let emoji: String?
            let name: String
        }
        let cases: [Case]
    }

    @Test func emojiFirstIsTheIcon() throws {
        for c in try Fixtures.load("list_titles.json", as: Cases.self).cases {
            let split = ListTitle.split(c.title)
            #expect(split.emoji == c.emoji, "\(c.title)")
            #expect(split.name == c.name, "\(c.title)")
        }
    }

    @Test func theInboxKeepsItsIconAndName() {
        let inbox = ListRecord(id: "i", title: "🏡 Home", isInbox: true)
        #expect(inbox.emoji == nil && inbox.sidebarName == "Inbox")
        let list = ListRecord(id: "l", title: "🏡 Home")
        #expect(list.emoji == "🏡" && list.sidebarName == "Home" && list.displayName == "🏡 Home")
    }
}

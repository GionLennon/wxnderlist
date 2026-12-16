import Testing
@testable import WxCore

struct ListLookupTests {
    func list(_ id: String, _ title: String, inbox: Bool = false) -> ListRecord {
        var l = ListRecord(id: id, revision: 1, title: title, position: "a0")
        l.isInbox = inbox
        return l
    }
    var lists: [ListRecord] {
        [list("01aaa-1111", "🔊 Garden"), list("01bbb-2222", "Backend"), list("01ccc-3333", "☢️ Backend"),
         list("01ddd-4444", "Inbox (Ann)", inbox: true), list("01eee-5555", "Groceries")]
    }
    func find(_ q: String) -> ListLookup.Result { ListLookup.find(q, in: lists) { id, q in id.hasPrefix(q) || id.hasSuffix(q) } }

    @Test func aRenamedListWithAnEmojiIsStillFoundByItsName() {
        #expect(find("Garden").matches.map(\.title) == ["🔊 Garden"])
        #expect(find("garden").matches.map(\.title) == ["🔊 Garden"])
        #expect(find("🔊 Garden").matches.map(\.title) == ["🔊 Garden"])
    }

    @Test func theWholeTitleWinsOverTheNameAlone() {
        #expect(find("Backend").matches.map(\.id) == ["01bbb-2222"])
        #expect(find("☢️ Backend").matches.map(\.id) == ["01ccc-3333"])
    }

    @Test func idsAndTheInbox() {
        #expect(find("01eee").matches.map(\.title) == ["Groceries"])
        #expect(find("5555").matches.map(\.title) == ["Groceries"])
        #expect(find("inbox").matches.map(\.id) == ["01ddd-4444"])
    }

    @Test func nothingMatchesButSomethingIsClose() {
        let r = find("Grocer")
        #expect(r.matches.isEmpty && r.suggestions.map(\.title) == ["Groceries"])
        #expect(find("Garden stuff").suggestions.map(\.title) == ["🔊 Garden"])
        #expect(find("Zebra").suggestions.isEmpty)
    }
}

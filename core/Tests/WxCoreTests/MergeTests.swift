import Testing
@testable import WxCore

struct MergeTests {
    let fields = ["title", "starred", "due_date"]
    let base: [String: JSONValue] = ["title": "Milk", "starred": false, "due_date": nil, "revision": 7]

    @Test func differentFieldsBothSurvive() {
        let mine = base.merging(["title": "Oat milk"]) { $1 }
        let theirs = base.merging(["starred": true, "revision": 8]) { $1 }
        let merged = Merge.threeWay(base: base, mine: mine, theirs: theirs, editable: fields)
        #expect(merged["title"] == "Oat milk")
        #expect(merged["starred"] == true)
        #expect(merged["revision"] == 8)
    }

    @Test func sameFieldMineWins() {
        let mine = base.merging(["title": "Oat milk"]) { $1 }
        let theirs = base.merging(["title": "Almond milk", "revision": 8]) { $1 }
        let merged = Merge.threeWay(base: base, mine: mine, theirs: theirs, editable: fields)
        #expect(merged["title"] == "Oat milk")
    }

    @Test func untouchedFieldsTakeTheirs() {
        let theirs = base.merging(["title": "Almond milk", "due_date": "2026-12-01"]) { $1 }
        let merged = Merge.threeWay(base: base, mine: base, theirs: theirs, editable: fields)
        #expect(merged["title"] == "Almond milk")
        #expect(merged["due_date"] == "2026-12-01")
    }

    @Test func clearingAFieldCountsAsAChange() {
        let start = base.merging(["due_date": "2026-12-01"]) { $1 }
        let mine = start.merging(["due_date": nil]) { $1 }
        let theirs = start.merging(["title": "Bread"]) { $1 }
        let merged = Merge.threeWay(base: start, mine: mine, theirs: theirs, editable: fields)
        #expect(merged["due_date"] == .null)
        #expect(merged["title"] == "Bread")
    }

    @Test func nonEditableFieldsAlwaysComeFromTheServer() {
        let mine = base.merging(["completed_by_id": "me"]) { $1 }
        let theirs = base.merging(["completed_by_id": "them"]) { $1 }
        let merged = Merge.threeWay(base: base, mine: mine, theirs: theirs, editable: fields)
        #expect(merged["completed_by_id"] == "them")
    }
}

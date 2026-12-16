import Testing
@testable import WxCore

/// The filter pills above a list: tags when its items have them, the kinds otherwise, and
/// a menu on All to switch when there are both. The same cases as the web
/// (fixtures/item_filters.json).
struct ItemFilterBarTests {
    struct Cases: Decodable {
        struct Item: Decodable {
            let kind: String
            let title: String
            let file: String?
            let completed: Bool?
        }
        struct Case: Decodable {
            let name: String
            let items: [Item]
            let chosen: String
            let pills: [[Pill]]
            let selected: String
            let switchable: Bool
            let tags: Bool
        }
        enum Pill: Decodable, Equatable {
            case text(String), number(Int)
            init(from decoder: Decoder) throws {
                let c = try decoder.singleValueContainer()
                if let n = try? c.decode(Int.self) { self = .number(n) } else { self = .text(try c.decode(String.self)) }
            }
        }
        let cases: [Case]
    }

    @Test func pillsForTagsAndKinds() throws {
        for c in try Fixtures.load("item_filters.json", as: Cases.self).cases {
            let items = c.items.map {
                ItemFilter.Item(kind: TaskRecord.Kind(rawValue: $0.kind) ?? .todo, title: $0.title, fileType: $0.file, completed: $0.completed ?? false)
            }
            let bar = ItemFilter.bar(for: items, chosen: ItemFilter(id: c.chosen))
            let pills = bar.pills.map { [Cases.Pill.text($0.filter.id), .text($0.label), .number($0.count)] }
            #expect(pills == c.pills, "\(c.name)")
            #expect(bar.selected.id == c.selected, "\(c.name)")
            #expect(bar.switchable == c.switchable, "\(c.name)")
            #expect(bar.tags == c.tags, "\(c.name)")
        }
    }

    @Test func aTagPickedShowsOnlyItsItems() {
        let items = [ItemFilter.Item(kind: .todo, title: "Milk #shop"), ItemFilter.Item(kind: .todo, title: "Call Sam"),
                     ItemFilter.Item(kind: .page, title: "List #Shop")]
        #expect(items.filter(ItemFilter.tag("shop").matches).map(\.title) == ["Milk #shop", "List #Shop"])
        #expect(items.filter(ItemFilter.allTypes.matches).count == 3)
    }

    @Test func idsRoundTrip() {
        for f in [ItemFilter.all, .allTypes, .todos, .pages, .links, .files("PDF"), .tag("home")] {
            #expect(ItemFilter(id: f.id) == f)
        }
        #expect(ItemFilter(id: "notes") == .pages)
    }

    @Test func listsAndSmartListsHavePillsButAgentsAndCompleted() {
        #expect(ItemFilter.filters(smart: nil))
        for kind in Store.SmartList.allCases {
            // Agents' row is its switcher; Completed has no open items to count.
            #expect(ItemFilter.filters(smart: kind) == ![.agents, .completed].contains(kind), "\(kind)")
        }
    }

    @Test func smartListsToDosShowTheirTagsAndNothingWithoutTags() {
        // Smart lists hold only to-dos: one kind, so their row is their tags, or no row at all.
        let tagged = [ItemFilter.Item(kind: .todo, title: "Milk #shop"), .init(kind: .todo, title: "Fence #home"), .init(kind: .todo, title: "Call Sam")]
        #expect(ItemFilter.bar(for: tagged, chosen: .all).pills.map(\.label) == ["All", "#home", "#shop"])
        let plain = [ItemFilter.Item(kind: .todo, title: "Pay rent"), .init(kind: .todo, title: "Call mom")]
        #expect(ItemFilter.bar(for: plain, chosen: .all).pills.isEmpty)
    }
}

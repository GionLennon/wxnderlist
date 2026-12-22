import Testing
@testable import WxCore

/// The same cases as the server (fixtures/list_sort.json).
@Suite struct ListSortTests {
    struct Item: Decodable { let id: String; let title: String; let due_date: String? }
    struct Case: Decodable { let sort: String?; let manual_order: [String]; let titles: [String] }
    struct Numbers: Decodable { let tasks: [Item]; let titles: [String] }
    struct Cases: Decodable { let tasks: [Item]; let cases: [Case]; let numbers: Numbers }

    @Test func everyCase() throws {
        let fixture = try Fixtures.load("list_sort.json", as: Cases.self)
        for c in fixture.cases {
            let sorted = ListSort.sorted(fixture.tasks, sort: c.sort, manualOrder: c.manual_order, id: \.id, title: \.title, due: \.due_date)
            #expect(sorted.map(\.title) == c.titles, "\(c.sort ?? "none")")
        }
    }

    @Test func numbersInTitlesSortByTheirValue() throws {
        let numbers = try Fixtures.load("list_sort.json", as: Cases.self).numbers
        let sorted = ListSort.sorted(numbers.tasks, sort: "alpha", manualOrder: [], id: \.id, title: \.title, due: \.due_date)
        #expect(sorted.map(\.title) == numbers.titles)
    }
}

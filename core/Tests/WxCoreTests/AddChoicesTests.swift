import Foundation
import Testing
@testable import WxCore

/// The add field's bar: chips to tap for a date, a star and who it's for.
struct AddChoicesTests {
    let now = ISO8601DateFormatter().date(from: "2026-11-26T12:00:00Z")!
    let utc = TimeZone(identifier: "UTC")!

    func labels(_ chips: [AddChoices.Chip]) -> [String] {
        chips.map { chip in
            switch chip {
            case .date(let s, let set): (set ? "✓" : "") + s.label
            case .star(let on): on ? "★" : "☆"
            case .assign(let who): "@" + (who ?? "")
            }
        }
    }

    @Test func nothingTypedNoChipsOrMenu() {
        #expect(AddChoices().chips(for: "  ", smartDates: true, canAssign: true, now: now, timeZone: utc).isEmpty)
        #expect(AddChoices().menu(for: "  ", smartDates: true, canAssign: true, now: now, timeZone: utc).isEmpty)
    }

    /// Only what applies is a chip (a date in the words); everything is in the … menu.
    @Test func chipsOnlyWhenTheyApplyTheMenuHasEverything() {
        let choices = AddChoices()
        #expect(labels(choices.chips(for: "buy milk", smartDates: true, canAssign: true, now: now, timeZone: utc)) == [])
        #expect(labels(choices.menu(for: "buy milk", smartDates: true, canAssign: true, now: now, timeZone: utc)) == ["Today", "Tomorrow", "☆", "@"])
        // "monday" is a date: a chip, and first in the menu.
        #expect(labels(choices.chips(for: "buy milk monday", smartDates: true, canAssign: false, now: now, timeZone: utc)) == ["Monday"])
        #expect(labels(choices.menu(for: "buy milk monday", smartDates: true, canAssign: false, now: now, timeZone: utc)) == ["Monday", "Today", "Tomorrow", "☆"])
        // "tomorrow" typed: no second Tomorrow in the menu.
        #expect(labels(choices.menu(for: "buy milk tomorrow", smartDates: true, canAssign: false, now: now, timeZone: utc)) == ["Tomorrow", "Today", "☆"])
        // Smart dates off: the words aren't read, so no chip; Today and Tomorrow in the menu.
        #expect(labels(choices.chips(for: "buy milk friday", smartDates: false, canAssign: false, now: now, timeZone: utc)) == [])
        #expect(labels(choices.menu(for: "buy milk friday", smartDates: false, canAssign: false, now: now, timeZone: utc)) == ["Today", "Tomorrow", "☆"])
    }

    @Test func tappingSetsEachAndAddingUsesThem() {
        var choices = AddChoices()
        var text = "call mom monday"
        let typed = choices.menu(for: text, smartDates: true, canAssign: true, now: now, timeZone: utc)
        text = choices.tap(typed[0], text: text)
        #expect(text == "call mom")
        text = choices.tap(.star(on: false), text: text)
        choices.assigneeID = "sam"
        #expect(labels(choices.chips(for: text, smartDates: true, canAssign: true, now: now, timeZone: utc)) == ["✓Monday", "★", "@sam"])
        let added = choices.adding(text, now: now, timeZone: utc)
        #expect(added.title == "call mom" && added.dueDate == "2026-11-30" && added.starred)

        // Today keeps the words; tapped again (set), it's removed.
        var other = AddChoices()
        let today = other.menu(for: "buy milk", smartDates: true, canAssign: false, now: now, timeZone: utc)[0]
        #expect(other.tap(today, text: "buy milk") == "buy milk")
        #expect(other.adding("buy milk", now: now, timeZone: utc).dueDate == "2026-11-26")
        #expect(labels(other.chips(for: "buy milk", smartDates: true, canAssign: false, now: now, timeZone: utc)) == ["✓Today"])
        let set = other.chips(for: "buy milk", smartDates: true, canAssign: false, now: now, timeZone: utc)[0]
        _ = other.tap(set, text: "buy milk")
        #expect(other.date == nil)
    }
}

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
        // "monday" is a date: taken (a set chip), and the menu offers to take it off.
        #expect(labels(choices.chips(for: "buy milk monday", smartDates: true, canAssign: false, now: now, timeZone: utc)) == ["✓Monday"])
        #expect(labels(choices.menu(for: "buy milk monday", smartDates: true, canAssign: false, now: now, timeZone: utc)) == ["✓Monday", "☆"])
        #expect(labels(choices.menu(for: "buy milk tomorrow", smartDates: true, canAssign: false, now: now, timeZone: utc)) == ["✓Tomorrow", "☆"])
        // Smart dates off: the words aren't read, so no chip; Today and Tomorrow in the menu.
        #expect(labels(choices.chips(for: "buy milk friday", smartDates: false, canAssign: false, now: now, timeZone: utc)) == [])
        #expect(labels(choices.menu(for: "buy milk friday", smartDates: false, canAssign: false, now: now, timeZone: utc)) == ["Today", "Tomorrow", "☆"])
    }

    /// Return takes the date offered for the words (as the web does), its words leave the title;
    /// a date tapped wins; smart dates off and pages read none. German words read like English.
    @Test func returnTakesTheOfferedDate() {
        let none = AddChoices()
        let a = none.reading("Testtask heu 18:30", smartDates: true, now: now, timeZone: utc)
        #expect(a.text == "Testtask")
        #expect(a.dates == .tapped(QuickAdd.suggestion(for: "Testtask heu 18:30", now: now, timeZone: utc)?.quick))
        let milk = none.reading("buy milk", smartDates: true, now: now, timeZone: utc)
        #expect(milk.text == "buy milk" && milk.dates == .tapped(nil))
        let off = none.reading("buy milk friday", smartDates: false, now: now, timeZone: utc)
        #expect(off.text == "buy milk friday" && off.dates == .tapped(nil))
        // Tapped: that date, the field's words as they are.
        var tapped = AddChoices()
        let tomorrow = AddChoices.quickDates(for: "buy milk", now: now, timeZone: utc)[1]
        _ = tapped.tap(.date(tomorrow, set: false), text: "buy milk")
        let t = tapped.reading("buy milk", smartDates: true, now: now, timeZone: utc)
        #expect(t.text == "buy milk" && t.dates == .tapped(tomorrow.quick))
    }

    @Test func tappingSetsEachAndAddingUsesThem() {
        var choices = AddChoices()
        let text = "call mom monday"
        _ = choices.tap(.star(on: false), text: text)
        choices.assigneeID = "sam"
        #expect(labels(choices.chips(for: text, smartDates: true, canAssign: true, now: now, timeZone: utc)) == ["✓Monday", "★", "@sam"])
        // Return takes the date in the words, as Reminders does: its words leave the title.
        let added = choices.adding(text, now: now, timeZone: utc)
        #expect(added.title == "call mom" && added.dueDate == "2026-11-30" && added.starred)
        #expect(choices.submit(text, smartDates: true, now: now, timeZone: utc).text == "call mom")
        // Smart dates off: nothing is taken from the words.
        #expect(choices.adding(text, smartDates: false, now: now, timeZone: utc).dueDate == nil)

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

    /// The date in the words, tapped, is turned off: its words stay in the title and nothing is
    /// due. The menu takes it back (its words leave then). Another date typed is taken again.
    @Test func tappingTheDateInTheWordsTurnsItOff() {
        var choices = AddChoices()
        let text = "pay rent friday"
        let chip = choices.chips(for: text, smartDates: true, canAssign: false, now: now, timeZone: utc)[0]
        #expect(choices.tap(chip, text: text) == text)
        #expect(labels(choices.chips(for: text, smartDates: true, canAssign: false, now: now, timeZone: utc)) == [])
        #expect(labels(choices.menu(for: text, smartDates: true, canAssign: false, now: now, timeZone: utc)) == ["Tomorrow", "Today", "☆"])  // friday is tomorrow here
        let off = choices.adding(text, now: now, timeZone: utc)
        #expect(off.title == "pay rent friday" && off.dueDate == nil)
        // Typing on to another date: that one is taken.
        #expect(labels(choices.chips(for: "pay rent friday at 5pm", smartDates: true, canAssign: false, now: now, timeZone: utc)) == ["✓Tomorrow at 5 PM"])
        // Taken back from the menu.
        let back = choices.menu(for: text, smartDates: true, canAssign: false, now: now, timeZone: utc)[0]
        #expect(choices.tap(back, text: text) == "pay rent")
        #expect(choices.adding("pay rent", now: now, timeZone: utc).dueDate == "2026-11-27")
    }
}

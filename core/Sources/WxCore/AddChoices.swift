import Foundation

/// What's been tapped in an add field (Mac, iPhone, web), as Reminders' quick bar: a date
/// (a typed one's words leave the field), a star, who it's for. Each stays as a pill until
/// the to-do is added; nothing typed is taken on its own except a star mark and tags.
public struct AddChoices: Equatable, Sendable {
    public var date: QuickAdd.Suggestion?
    public var starred = false
    public var assigneeID: String?
    /// Where it reminds me (the iPhone's Place chip; its own chip, not one of `Chip`).
    public var place: PlaceChoice?

    public init(date: QuickAdd.Suggestion? = nil, starred: Bool = false, assigneeID: String? = nil, place: PlaceChoice? = nil) {
        self.date = date
        self.starred = starred
        self.assigneeID = assigneeID
        self.place = place
    }

    /// One chip of the add field's bar.
    public enum Chip: Equatable, Sendable {
        /// A date: the one tapped (`set`), the one in the words, or Today and Tomorrow.
        case date(QuickAdd.Suggestion, set: Bool)
        case star(on: Bool)
        /// Who it's for (nil: no one chosen yet).
        case assign(String?)

        public var id: String {
            switch self {
            case .date(let s, _): "date:" + s.label
            case .star: "star"
            case .assign: "assign"
            }
        }
    }

    /// The chips beside what's typed: only those that apply (the field was too cramped with
    /// all of them): the date tapped, or else the date in the words (smart dates on); the star
    /// and who it's for once chosen. Everything else is in the … menu (`menu`). None until
    /// something is typed.
    public func chips(for text: String, smartDates: Bool, canAssign: Bool, now: Date = Date(), timeZone: TimeZone = .current) -> [Chip] {
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return [] }
        var out: [Chip] = []
        if let date {
            out.append(.date(date, set: true))
        } else if smartDates, let found = QuickAdd.suggestion(for: typed, now: now, timeZone: timeZone) {
            out.append(.date(found, set: false))
        }
        if starred { out.append(.star(on: true)) }
        if canAssign, let assigneeID { out.append(.assign(assigneeID)) }
        return out
    }

    /// The … menu: every choice. Dates (the one set, to take off; or the one in the words, then
    /// Today and Tomorrow), the star, and who it's for (where there's someone to assign to).
    /// Nothing until something is typed.
    public func menu(for text: String, smartDates: Bool, canAssign: Bool, now: Date = Date(), timeZone: TimeZone = .current) -> [Chip] {
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return [] }
        var out: [Chip] = []
        if let date {
            out.append(.date(date, set: true))
        } else {
            let found = smartDates ? QuickAdd.suggestion(for: typed, now: now, timeZone: timeZone) : nil
            if let found { out.append(.date(found, set: false)) }
            out += Self.quickDates(for: text, now: now, timeZone: timeZone).filter { $0.label != found?.label }.map { .date($0, set: false) }
        }
        out.append(.star(on: starred))
        if canAssign { out.append(.assign(assigneeID)) }
        return out
    }

    /// Today and Tomorrow, for what's typed (tapped, the field keeps its words).
    public static func quickDates(for text: String, now: Date = Date(), timeZone: TimeZone = .current) -> [QuickAdd.Suggestion] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let today = calendar.startOfDay(for: now)
        return [0, 1].map { days in
            let day = calendar.date(byAdding: .day, value: days, to: today)!
            let c = calendar.dateComponents([.year, .month, .day], from: day)
            let quick = QuickAdd(title: text, dueDate: String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!))
            return QuickAdd.Suggestion(label: QuickAdd.label(quick, now: now, timeZone: timeZone), quick: quick)
        }
    }

    /// A chip tapped: a date is set (or, set, removed), the star toggles. Returns the field's
    /// text after (a typed date's words leave it). Assign is chosen from a menu: `assign(_:)`.
    public mutating func tap(_ chip: Chip, text: String) -> String {
        switch chip {
        case .date(let s, let set):
            if set { date = nil; return text }
            date = s
            return s.quick.title
        case .star:
            starred.toggle()
            return text
        case .assign:
            return text
        }
    }

    /// What Return adds, as the web's add field does: the date tapped, or else the one offered for
    /// the words (its words leave the title). Smart dates off, or a page or link: none is read.
    /// Returns the text to add and how its dates are read.
    public func reading(_ text: String, smartDates: Bool, now: Date = Date(), timeZone: TimeZone = .current) -> (text: String, dates: QuickAdd.Dates) {
        if let date { return (text, .tapped(date.quick)) }
        if smartDates, MixedAdd.parse(text, now: now, timeZone: timeZone, dates: .tapped(nil)).kind == .todo,
           let found = QuickAdd.suggestion(for: text, now: now, timeZone: timeZone) {
            return (found.quick.title, .tapped(found.quick))
        }
        return (text, .tapped(nil))
    }

    /// What's added: the words as typed (a star mark and tags read) with what was tapped.
    public func adding(_ text: String, now: Date = Date(), timeZone: TimeZone = .current) -> QuickAdd {
        var quick = QuickAdd.adding(text, accepted: date?.quick, now: now, timeZone: timeZone)
        quick.starred = quick.starred || starred
        return quick
    }
}

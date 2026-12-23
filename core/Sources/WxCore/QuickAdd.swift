import Foundation

/// Reads a typed to-do: "call mom tomorrow at 5pm #family"
/// becomes the title "call mom #family", due tomorrow, with a reminder at 5pm.
///
/// Understood (case-insensitive, anywhere in the text):
///   - dates: today, tonight, tomorrow, next week, (next) monday…sunday,
///     in N days/weeks/months, dec 5 / 5 dec / december 5th, 2026-12-05
///   - times: at 5pm, at 5:30pm, at 17:00, noon (a time sets a reminder)
///   - repeats: daily / weekly / monthly / yearly, every day / week / month / year,
///     every N days…, every monday, every month on the 1st
///   - a standalone `*` or `!` stars the to-do
///   - German (as on the server): heute/heu, morgen/mor, übermorgen, Montag…Sonntag (Mo, Di … only
///     before a time), nächsten Freitag, 5.12., 31. März, in 3 Tagen, um 17:30, 17 Uhr, jeden Montag,
///     alle 2 Wochen … Cases live in fixtures/quick_add_de.json.
/// Hashtags stay in the title (they're how people search) and are returned in `tags`.
/// Matched words are removed from the title. Cases live in fixtures/quick_add.json.
public struct QuickAdd: Equatable, Sendable {
    public var title: String
    public var dueDate: String?
    public var remindAt: String?
    public var recurrenceType: String?
    public var recurrenceInterval: Int?
    /// A weekly repeat's weekdays (ISO, Monday 1), from "every mon and thu".
    public var recurrenceDays: [Int]?
    public var starred = false
    public var tags: [String] = []

    public init(title: String, dueDate: String? = nil, remindAt: String? = nil, recurrenceType: String? = nil,
                recurrenceInterval: Int? = nil, recurrenceDays: [Int]? = nil, starred: Bool = false, tags: [String] = []) {
        self.title = title
        self.dueDate = dueDate
        self.remindAt = remindAt
        self.recurrenceType = recurrenceType
        self.recurrenceInterval = recurrenceInterval
        self.recurrenceDays = recurrenceDays
        self.starred = starred
        self.tags = tags
    }

    /// What was understood, for "Added … (due …)" messages.
    public var summary: String {
        var parts: [String] = []
        if let dueDate { parts.append("due \(dueDate)") }
        if let remindAt { parts.append("reminder \(remindAt)") }
        if let recurrenceType {
            let n = recurrenceInterval ?? 1
            parts.append((n == 1 ? "every \(recurrenceType)" : "every \(n) \(recurrenceType)s") + When.onDays(recurrenceDays))
        }
        if starred { parts.append("starred") }
        if !tags.isEmpty { parts.append(tags.map { "#\($0)" }.joined(separator: " ")) }
        return parts.joined(separator: ", ")
    }

    /// The title with `#tag` at its end; unchanged when it already has it (any case).
    /// The tag may be given with or without its #.
    public static func adding(tag: String, to title: String) -> String {
        let tag = bare(tag)
        guard !tag.isEmpty, !hashtags(in: title).contains(tag.lowercased()) else { return title }
        let trimmed = title.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? "#\(tag)" : "\(trimmed) #\(tag)"
    }

    /// The title without `#tag` (any case, wherever it is), spaces tidied where it was.
    public static func removing(tag: String, from title: String) -> String {
        let tag = bare(tag)
        guard !tag.isEmpty else { return title }
        let escaped = NSRegularExpression.escapedPattern(for: tag)
        guard let re = try? NSRegularExpression(pattern: "(^|\\s)#\(escaped)(?![\\p{L}\\p{N}_-])", options: [.caseInsensitive]) else { return title }
        let removed = re.stringByReplacingMatches(in: title, range: NSRange(title.startIndex..., in: title), withTemplate: "$1")
        return removed.replacingOccurrences(of: "  +", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }

    static func bare(_ tag: String) -> String {
        var t = tag.trimmingCharacters(in: .whitespaces)
        while t.hasPrefix("#") { t.removeFirst() }
        return t
    }

    public static func hashtags(in text: String) -> [String] {
        var seen: [String] = []
        for m in text.matches(of: /(?:^|\s)#([\p{L}\p{N}_-]+)/) {
            let tag = m.output.1.lowercased()
            if !seen.contains(tag) { seen.append(tag) }
        }
        return seen
    }

    /// What a date found in typed text would set: offered to tap (the add fields), never
    /// taken on its own. `label` says it ("Tomorrow at 5 PM · Weekly"); `quick` has the dates
    /// and the title with their words taken out (a star or tags stay as typed).
    public struct Suggestion: Equatable, Sendable {
        public var label: String
        public var quick: QuickAdd
    }

    /// A date, time or repeat in `input` to offer (nil: none, or nothing would be left of the title).
    public static func suggestion(for input: String, now: Date = Date(), timeZone: TimeZone = .current) -> Suggestion? {
        let quick = parse(input, now: now, timeZone: timeZone, star: false)
        guard quick.dueDate != nil || quick.remindAt != nil || quick.recurrenceType != nil,
              quick.title != input.split(whereSeparator: \.isWhitespace).joined(separator: " ") else { return nil }
        return Suggestion(label: label(quick, now: now, timeZone: timeZone), quick: quick)
    }

    /// How an add reads dates: from its words (the CLI, MCP, mail-in), or only from the
    /// suggestion that was tapped (the apps' and web's add fields; nil: none was).
    public enum Dates: Sendable, Equatable {
        case read
        case tapped(QuickAdd?)
    }

    public static func reading(_ input: String, dates: Dates, now: Date = Date(), timeZone: TimeZone = .current) -> QuickAdd {
        switch dates {
        case .read: parse(input, now: now, timeZone: timeZone)
        case .tapped(let accepted): adding(input, accepted: accepted, now: now, timeZone: timeZone)
        }
    }

    /// What an add field adds: its words as typed (a star and tags read, no dates), with the
    /// dates of the suggestion that was tapped (nil: none).
    public static func adding(_ input: String, accepted: QuickAdd?, now: Date = Date(), timeZone: TimeZone = .current) -> QuickAdd {
        var quick = parse(input, now: now, timeZone: timeZone, dates: false)
        if let accepted {
            quick.dueDate = accepted.dueDate
            quick.remindAt = accepted.remindAt
            quick.recurrenceType = accepted.recurrenceType
            quick.recurrenceInterval = accepted.recurrenceInterval
            quick.recurrenceDays = accepted.recurrenceDays
        }
        return quick
    }

    /// "Today", "Tomorrow", "Friday" (this week), "Dec 12" (", 2027" in another year),
    /// "at 5 PM" / "at 5:30 PM", then "Daily"… or "Every 2 weeks" after a " · ".
    public static func label(_ quick: QuickAdd, now: Date = Date(), timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let today = calendar.startOfDay(for: now)
        var when: [String] = []
        if let due = quick.dueDate?.split(separator: "-").compactMap({ Int($0) }), due.count == 3,
           let day = calendar.date(from: DateComponents(year: due[0], month: due[1], day: due[2])) {
            let ahead = calendar.dateComponents([.day], from: today, to: day).day ?? 0
            let c = calendar.dateComponents([.year, .month, .day, .weekday], from: day)
            let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
            let weekdays = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
            if ahead == 0 { when.append(String(localized: "Today")) }
            else if ahead == 1 { when.append(String(localized: "Tomorrow")) }
            else if DisplayLocale.translated {
                // The device's language words and orders it: "Montag", "17. Dez.", "17. Dez. 2027".
                let sameYear = c.year == calendar.component(.year, from: today)
                let f = DisplayLocale.formatter(english: "", template: (2...6).contains(ahead) ? "EEEE" : (sameYear ? "MMMd" : "MMMdy"), timeZone: timeZone, calendar: calendar)
                when.append(f.string(from: day))
            }
            else if (2...6).contains(ahead) { when.append(weekdays[c.weekday! - 1]) }
            else {
                let year = c.year == calendar.component(.year, from: today) ? "" : ", \(c.year!)"
                when.append("\(months[c.month! - 1]) \(c.day!)\(year)")
            }
        }
        if let at = quick.remindAt, let date = ISO8601DateFormatter().date(from: at) {
            let c = calendar.dateComponents([.hour, .minute], from: date)
            let h = c.hour! % 12 == 0 ? 12 : c.hour! % 12
            let time = DisplayLocale.translated
                ? DisplayLocale.formatter(english: "", template: "jm", timeZone: timeZone, calendar: calendar).string(from: date)
                : (c.minute! == 0 ? "\(h)" : String(format: "%d:%02d", h, c.minute!)) + (c.hour! < 12 ? " AM" : " PM")
            when.append(when.isEmpty ? String(localized: "At \(time)") : String(localized: "at \(time)"))
        }
        var parts = when.isEmpty ? [] : [when.joined(separator: " ")]
        if let type = quick.recurrenceType {
            parts.append(When.repeatLabel(type: type, interval: quick.recurrenceInterval, days: quick.recurrenceDays))
        }
        return parts.joined(separator: " · ")
    }

    /// Repeats the data can't hold (several weekdays, weekdays only, hours, an end date): read
    /// nothing from the whole text, so the words stay as typed and no half of the repeat is set.
    static func unsupportedRepeat(_ input: String) -> Bool {
        let full = "montag|dienstag|mittwoch|donnerstag|freitag|samstag|sonntag", short = "mo|di|mi|do|fr|sa|so"
        let patterns = [
            "\\bjede[nrsm]?\\s+(?:\\S+\\s+)?(?:werktag|stunde|minute)",
            "\\balle\\s+\\d+\\s+(?:werktage|stunden|minuten)",
            "\\bjede[nr]\\s+(?:" + full + "|" + short + ")\\.?\\s*(?:,|und)\\s*(?:" + full + "|" + short + ")\\b",
            "\\bjede[nr]\\s+\\d{1,2}\\.\\s*(?:,|und)",
            "\\b(?:jeden|jede|jedes|alle)!",
            "\\b(?:jede[nrs]?|alle|täglich|wöchentlich|monatlich|jährlich)\\b.*\\b(?:bis\\s+(?:zum\\s+)?\\d{1,2}\\.|für\\s+\\d+\\s+(?:tage|wochen|monate|jahre))",
        ]
        return patterns.contains { p in
            (try? NSRegularExpression(pattern: p, options: [.caseInsensitive]))?
                .firstMatch(in: input, range: NSRange(input.startIndex..., in: input)) != nil
        }
    }

    /// `dates: false` reads no dates, times or repeats (their words stay in the title);
    /// `star: false` leaves a `*` or `!` in it.
    public static func parse(_ input: String, now: Date = Date(), timeZone: TimeZone = .current,
                             dates: Bool = true, star: Bool = true) -> QuickAdd {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.firstWeekday = 2
        let today = calendar.startOfDay(for: now)
        var text = " " + input + " "
        var result = QuickAdd(title: input)
        var due: Date?
        var time: (h: Int, m: Int)?
        var weekdayNamed = false  // a German weekday word: its time gone today means next week

        /// Removes the first case-insensitive match of `pattern` and returns its captures.
        /// With `accept`, a match that isn't wanted (an hour of 25) is left in the text.
        func take(_ pattern: String, accept: ([String]) -> Bool = { _ in true }) -> [String]? {
            guard let re = try? NSRegularExpression(pattern: "(?<=\\s)(?:(?:on|by|due|at|am|um|bis|ab)\\s+)?" + pattern + "(?=[\\s,.;]|$)", options: [.caseInsensitive]),
                let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
            else { return nil }
            let groups = (1..<m.numberOfRanges).map { i -> String in
                Range(m.range(at: i), in: text).map { String(text[$0]).lowercased() } ?? ""
            }
            guard accept(groups) else { return nil }
            text.replaceSubrange(Range(m.range, in: text)!, with: " ")
            return groups
        }

        let weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
        let weekdayPattern = "(sun|mon|tue|tues|wed|thu|thur|thurs|fri|sat)(?:day|nesday|sday|urday)?"
        /// A weekday before a date ("thu 3 dec", "friday, dec 4") goes with it.
        let weekdayPrefix = "(?:(?:sun|mon|tue|tues|wed|thu|thur|thurs|fri|sat)(?:day|nesday|sday|urday)?,?\\s+)?"
        func weekdayNumber(_ s: String) -> Int { weekdays.firstIndex { $0.hasPrefix(String(s.prefix(3))) }! + 1 }
        /// The next `weekday`, today included unless `strictlyAfter`.
        func next(weekday: Int, strictlyAfter: Bool) -> Date {
            var d = strictlyAfter ? calendar.date(byAdding: .day, value: 1, to: today)! : today
            while calendar.component(.weekday, from: d) != weekday { d = calendar.date(byAdding: .day, value: 1, to: d)! }
            return d
        }
        let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        let monthPattern = "(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*"
        /// The next date with this month and day, today included.
        /// A day past the end of its month is the month's last day ("the 31st" in
        /// November, "feb 30"); an impossible month is no date (as on the server).
        func clamped(year: Int, month: Int, day: Int) -> Date? {
            guard (1...12).contains(month),
                  let first = calendar.date(from: DateComponents(year: year, month: month, day: 1)),
                  let days = calendar.range(of: .day, in: .month, for: first)?.count else { return nil }
            return calendar.date(from: DateComponents(year: year, month: month, day: min(max(day, 1), days)))
        }
        func upcoming(month: Int, day: Int) -> Date? {
            let year = calendar.component(.year, from: today)
            for y in [year, year + 1] {
                if let d = clamped(year: y, month: month, day: day), d >= today { return d }
            }
            return nil
        }
        func unit(_ s: String) -> String { s.hasPrefix("d") ? "day" : s.hasPrefix("w") ? "week" : s.hasPrefix("m") ? "month" : "year" }

        // German words. Weekday numbers are Calendar's (1 = Sunday).
        let deWeekdayFull = "montag|dienstag|mittwoch|donnerstag|freitag|samstag|sonntag"
        let deWeekdayShort = "mo|di|mi|do|fr|sa|so"
        let deTime = "\\d{1,2}[:.]\\d{2}|\\d{4}|\\d{1,2}\\s*uhr"
        let deMonthNames = ["jan", "feb", "mär", "apr", "mai", "jun", "jul", "aug", "sep", "okt", "nov", "dez"]
        let deMonthPattern = "(jan|feb|mär|mar|apr|mai|jun|jul|aug|sep|okt|nov|dez)[a-zä]*"
        func deWeekdayNumber(_ s: String) -> Int { ["so": 1, "mo": 2, "di": 3, "mi": 4, "do": 5, "fr": 6, "sa": 7][String(s.prefix(2))] ?? 2 }
        func deMonthNumber(_ m: String) -> Int { m == "mar" ? 3 : (deMonthNames.firstIndex(of: String(m.prefix(3))) ?? 0) + 1 }
        func deUnit(_ s: String) -> String {
            s.hasPrefix("t") || s.hasPrefix("d") ? "day" : s.hasPrefix("w") ? "week" : s.hasPrefix("m") ? "month" : "year"
        }
        func isoWeekday(_ d: Date) -> Int { let w = calendar.component(.weekday, from: d); return w == 1 ? 7 : w - 1 }
        /// "nächsten Freitag", as Todoist reads it (weeks start on Monday): a day still ahead this week
        /// means the one of next week; a day already gone this week (or today) means its next turn.
        func following(weekday wd: Int) -> Date {
            let iso = wd == 1 ? 7 : wd - 1
            let week = calendar.date(byAdding: .day, value: iso - isoWeekday(today), to: today)!
            return week > today ? calendar.date(byAdding: .day, value: 7, to: week)! : next(weekday: wd, strictlyAfter: true)
        }
        func holiday(_ h: String) -> (month: Int, day: Int) {
            switch h {
            case "silvester": return (12, 31)
            case "neujahr", "neujahrstag": return (1, 1)
            case "halloween": return (10, 31)
            default: return (2, 14)
            }
        }
        /// "6 Wochen vor dem 21. Juli": the first such day that isn't past, this year's or next year's.
        func around(_ n: Int, _ unit: String, _ dir: String, month: Int, day: Int) -> Date? {
            var days = unit.hasPrefix("w") ? 7 * n : n
            if dir == "vor" { days = -days }
            let year = calendar.component(.year, from: today)
            for y in [year, year + 1] {
                if let base = clamped(year: y, month: month, day: day), let d = calendar.date(byAdding: .day, value: days, to: base), d >= today { return d }
            }
            return nil
        }
        /// "dritter Freitag im Januar" (`n` nil: the last): the next one that isn't past.
        func nthWeekday(_ n: Int?, weekday wd: Int, month: Int) -> Date? {
            let iso = wd == 1 ? 7 : wd - 1
            let year = calendar.component(.year, from: today)
            for y in [year, year + 1] {
                guard let first = calendar.date(from: DateComponents(year: y, month: month, day: 1)),
                      let count = calendar.range(of: .day, in: .month, for: first)?.count,
                      let last = calendar.date(from: DateComponents(year: y, month: month, day: count)) else { continue }
                let offset = n.map { (iso - isoWeekday(first) + 7) % 7 + 7 * ($0 - 1) } ?? 0
                let d = n != nil
                    ? calendar.date(byAdding: .day, value: offset, to: first)!
                    : calendar.date(byAdding: .day, value: -((isoWeekday(last) - iso + 7) % 7), to: last)!
                if d >= today { return d }
            }
            return nil
        }
        /// "5.12." is the next 5 December, "5.12.2027" that day. An impossible date is no date.
        func germanDate(_ day: Int, _ month: Int, _ year: String) -> Date? {
            guard (1...12).contains(month), (1...31).contains(day) else { return nil }
            return year.isEmpty ? upcoming(month: month, day: day) : clamped(year: Int(year) ?? 0, month: month, day: day)
        }

        if dates && !unsupportedRepeat(input) {
        // Repeats first ("every monday" is a repeat, not just a date). German before English.
        let anyWeekday = "(?:sun|mon|tue|tues|wed|thu|thur|thurs|fri|sat)(?:day|nesday|sday|urday)?"
        if let g = take("(?:jeden|jeder)\\s+zweiten\\s+(" + deWeekdayFull + ")") {
            // Todoist starts with the weekday after the next one, not the next one.
            result.recurrenceType = "week"
            result.recurrenceInterval = 2
            due = calendar.date(byAdding: .day, value: 7, to: next(weekday: deWeekdayNumber(g[0]), strictlyAfter: false))
        } else if let g = take("(?:jeden|jede|jedes)\\s+(zweit|dritt|viert)(?:e|en|es)\\s+(tag|woche|monat|jahr)") {
            result.recurrenceType = deUnit(g[1])
            result.recurrenceInterval = ["zweit": 2, "dritt": 3, "viert": 4][g[0]] ?? 1
        } else if let g = take("alle\\s+(zwei|drei|vier|fünf|sechs)\\s+(tage|wochen|monate|jahre)") {
            result.recurrenceType = deUnit(g[1])
            result.recurrenceInterval = ["zwei": 2, "drei": 3, "vier": 4, "fünf": 5, "sechs": 6][g[0]] ?? 1
        } else if take("(?:jedes\\s+quartal|vierteljährlich)") != nil {
            result.recurrenceType = "month"
            result.recurrenceInterval = 3
        } else if let g = take("(?:jeden|jeder)\\s+(" + deWeekdayFull + ")") {
            result.recurrenceType = "week"
            result.recurrenceInterval = 1
            due = next(weekday: deWeekdayNumber(g[0]), strictlyAfter: false)
        } else if let g = take("alle\\s+(\\d{1,3})\\s+(tage|wochen|monate|jahre)") {
            result.recurrenceType = deUnit(g[1])
            result.recurrenceInterval = max(1, Int(g[0]) ?? 1)
        } else if let g = take("(?:jeden|jede|jedes)\\s+(tag|woche|monat|jahr)") {
            result.recurrenceType = deUnit(g[0])
            result.recurrenceInterval = 1
        } else if let g = take("(täglich|wöchentlich|monatlich|jährlich)") {
            result.recurrenceType = deUnit(g[0])
            result.recurrenceInterval = 1
        } else if let g = take("every\\s+(other\\s+)?(" + anyWeekday + "(?:\\s*(?:,\\s*(?:and\\s+|&\\s*)?|and\\s+|&\\s*)" + anyWeekday + ")+)") {
            // Several weekdays ("every mon and thu"): a weekly repeat on them, due on the soonest.
            let names = g[1].lowercased().components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty && $0 != "and" }
            let days = Array(Set(names.map { weekdayNumber($0) })).sorted()
            result.recurrenceType = "week"
            result.recurrenceInterval = g[0].isEmpty ? 1 : 2
            result.recurrenceDays = Array(Set(days.map { $0 == 1 ? 7 : $0 - 1 })).sorted()
            due = days.map { next(weekday: $0, strictlyAfter: false) }.min()
        } else if let g = take("every\\s+(?:other\\s+)?" + weekdayPattern) {
            result.recurrenceType = "week"
            result.recurrenceInterval = input.lowercased().contains("every other") ? 2 : 1
            due = next(weekday: weekdayNumber(g[0]), strictlyAfter: false)
        } else if let g = take("every\\s+month\\s+on\\s+the\\s+(\\d{1,2})(?:st|nd|rd|th)?") {
            result.recurrenceType = "month"
            result.recurrenceInterval = 1
            let day = Int(g[0]) ?? 1
            let (year, month) = (calendar.component(.year, from: today), calendar.component(.month, from: today))
            var d = clamped(year: year, month: month, day: day)
            if let this = d, this < today {
                // Next month, on that day (or its last day).
                d = month == 12 ? clamped(year: year + 1, month: 1, day: day) : clamped(year: year, month: month + 1, day: day)
            }
            due = d
        } else if let g = take("every\\s+(\\d{1,4})\\s+(day|week|month|year)s?") {
            result.recurrenceType = unit(g[1])
            result.recurrenceInterval = max(1, Int(g[0]) ?? 1)
        } else if let g = take("every\\s+(other\\s+)?(day|week|month|year)") {
            result.recurrenceType = unit(g[1])
            result.recurrenceInterval = g[0].isEmpty ? 1 : 2
        } else if let g = take("(daily|weekly|monthly|yearly|annually)") {
            result.recurrenceType = g[0] == "annually" ? "year" : unit(g[0])
            result.recurrenceInterval = 1
        }

        // Dates.
        if due == nil {
            if take("heute?\\s+abend") != nil {
                due = today
                time = (19, 0)
            } else if take("(?:heute?|heu)") != nil {
                due = today
            } else if take("(?:übermorgen|uebermorgen)") != nil {
                due = calendar.date(byAdding: .day, value: 2, to: today)
            } else if take("(?:morgen|mor)") != nil {
                due = calendar.date(byAdding: .day, value: 1, to: today)
            } else if take("(?:nächste|naechste)\\s+woche") != nil {
                due = next(weekday: 2, strictlyAfter: true)
            } else if let g = take("in\\s+(\\d+|einem|einer|ein|zwei|drei)\\s+(tag|woche|monat|jahr)(?:e|en|n)?") {
                let n = ["ein": 1, "einem": 1, "einer": 1, "zwei": 2, "drei": 3][g[0]] ?? Int(g[0]) ?? 1
                let component: Calendar.Component = ["day": .day, "week": .weekOfYear, "month": .month, "year": .year][deUnit(g[1])]!
                due = calendar.date(byAdding: component, value: n, to: today)
            } else if let g = take("(\\d{1,3})\\s+(tage|tagen|wochen)\\s+(vor|nach)\\s+(?:dem\\s+)?(\\d{1,2})\\.\\s*" + deMonthPattern) {
                due = around(Int(g[0]) ?? 0, g[1], g[2], month: deMonthNumber(g[4]), day: Int(g[3]) ?? 1)
            } else if let g = take("(\\d{1,3})\\s+(tage|tagen|wochen)\\s+(vor|nach)\\s+(silvester|neujahrstag|neujahr|halloween|valentinstag|valentin)") {
                let h = holiday(g[3])
                due = around(Int(g[0]) ?? 0, g[1], g[2], month: h.month, day: h.day)
            } else if let g = take("(silvester|neujahrstag|neujahr|halloween|valentinstag|valentin)") {
                let h = holiday(g[0])
                due = upcoming(month: h.month, day: h.day)
            } else if let g = take("(erst|zweit|dritt|viert|letzt)(?:e|er|en|em|es)\\s+(" + deWeekdayFull + ")\\s+im\\s+" + deMonthPattern) {
                due = nthWeekday(["erst": 1, "zweit": 2, "dritt": 3, "viert": 4][g[0]], weekday: deWeekdayNumber(g[1]), month: deMonthNumber(g[2]))
            } else if let g = take("(\\d{1,2})\\.(\\d{1,2})\\.(\\d{4})?") {
                due = germanDate(Int(g[0]) ?? 0, Int(g[1]) ?? 0, g[2])
            } else if let g = take("(\\d{1,2})\\.\\s*" + deMonthPattern) {
                due = germanDate(Int(g[0]) ?? 0, deMonthNumber(g[1]), "")
            } else if let g = take("((?:nächste|naechste)[nrs]?\\s+)?(" + deWeekdayFull + ")") {
                due = g[0].isEmpty ? next(weekday: deWeekdayNumber(g[1]), strictlyAfter: false) : following(weekday: deWeekdayNumber(g[1]))
                weekdayNamed = g[0].isEmpty
            } else if let g = take("(" + deWeekdayShort + ")\\.?(?=\\s+(?:um\\s+\\d{1,2}(?!\\d)|" + deTime + "))") {
                due = next(weekday: deWeekdayNumber(g[0]), strictlyAfter: false)
                weekdayNamed = true
            } else if take("today") != nil {
                due = today
            } else if take("tonight") != nil {
                due = today
                time = (20, 0)
            } else if take("tomorrow|tmrw") != nil {
                due = calendar.date(byAdding: .day, value: 1, to: today)
            } else if take("next\\s+week") != nil {
                due = next(weekday: 2, strictlyAfter: true)
            } else if let g = take("in\\s+(\\d+|a|an|one|two|three)\\s+(day|week|month|year)s?") {
                let n = ["a": 1, "an": 1, "one": 1, "two": 2, "three": 3][g[0]] ?? Int(g[0]) ?? 1
                let component: Calendar.Component = [ "day": .day, "week": .weekOfYear, "month": .month, "year": .year][unit(g[1])]!
                due = calendar.date(byAdding: component, value: n, to: today)
            } else if let g = take("(\\d{4})-(\\d{2})-(\\d{2})") {
                due = clamped(year: Int(g[0]) ?? 0, month: Int(g[1]) ?? 0, day: Int(g[2]) ?? 0)
            } else if let g = take(weekdayPrefix + monthPattern + "\\s+(\\d{1,2})(?:st|nd|rd|th)?") {
                due = upcoming(month: months.firstIndex(of: g[0])! + 1, day: Int(g[1])!)
            } else if let g = take(weekdayPrefix + "(\\d{1,2})(?:st|nd|rd|th)?\\s+" + monthPattern) {
                due = upcoming(month: months.firstIndex(of: g[1])! + 1, day: Int(g[0])!)
            } else if let g = take("(next\\s+)?" + weekdayPattern) {
                due = next(weekday: weekdayNumber(g[1]), strictlyAfter: !g[0].isEmpty)
            }
        }

        // Times: "um 17:30", "17 Uhr", "mittags", "at 5pm", "at 17:00", "noon".
        func clock(_ g: [String]) -> Bool { (Int(g[0]) ?? 99) < 24 && (Int(g[1]) ?? 99) < 60 }
        if time == nil {
            if take("(?:noon|mittags?)") != nil {
                time = (12, 0)
            } else if let g = take("(morgens|früh|abends?|nachts?|in\\s+der\\s+nacht)") {
                time = g[0].hasPrefix("abend") ? (19, 0) : ["morgens", "früh"].contains(g[0]) ? (9, 0) : (22, 0)
            } else if let g = take("(\\d{1,2})\\s*uhr(?:\\s*(\\d{2}))?") {
                time = (Int(g[0])!, Int(g[1]) ?? 0)
            } else if let g = take("um\\s+(\\d{1,2})[:.](\\d{2})", accept: clock) {
                time = (Int(g[0])!, Int(g[1])!)
            } else if let g = take("um\\s+(\\d{1,2})(?![\\d:.])", accept: { (Int($0[0]) ?? 99) < 24 }) {
                time = (Int(g[0])!, 0)
            // "12:34" is a time even on its own (a colon, hours under 24, minutes under 60), as is "17.30 Uhr";
            // "17.30" and "1700" alone could be anything, so those wait for a day.
            } else if let g = take("(\\d{1,2}):(\\d{2})(?:\\s*uhr)?", accept: clock) {
                time = (Int(g[0])!, Int(g[1])!)
            } else if let g = take("(\\d{1,2})\\.(\\d{2})\\s*uhr", accept: clock) {
                time = (Int(g[0])!, Int(g[1])!)
            } else if due != nil, let g = take("(\\d{1,2})[:.](\\d{2})", accept: clock) {
                time = (Int(g[0])!, Int(g[1])!)
            } else if due != nil, let g = take("(\\d{2})(\\d{2})", accept: clock) {
                time = (Int(g[0])!, Int(g[1])!)
            } else if let g = take("(\\d{1,2})(?::(\\d{2}))?\\s*(am|pm)") {
                var h = Int(g[0])! % 12
                if g[2] == "pm" { h += 12 }
                time = (h, Int(g[1]) ?? 0)
            } else if let g = take("at\\s+(\\d{1,2}):(\\d{2})") {
                time = (Int(g[0])!, Int(g[1])!)
            }
        }
        if let t = time, t.h < 24, t.m < 60 {
            // A time with no date: today if it's still ahead, otherwise tomorrow.
            let day = due ?? today
            var at = calendar.date(bySettingHour: t.h, minute: t.m, second: 0, of: day)!
            let past = at <= now
            if due == nil && past { at = calendar.date(byAdding: .day, value: 1, to: at)! }
            // A weekday named for today whose time has gone is next week's.
            if weekdayNamed && due == today && past { at = calendar.date(byAdding: .day, value: 7, to: at)! }
            due = calendar.startOfDay(for: at)
            let iso = ISO8601DateFormatter()
            result.remindAt = iso.string(from: at)
        }

        }

        if star, take("[*!]") != nil { result.starred = true }

        if let due {
            let c = calendar.dateComponents([.year, .month, .day], from: due)
            result.dueDate = String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
        } else if result.recurrenceType != nil {
            result.dueDate = nil  // counts from today when completed
        }

        let title = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,;"))
        // Never leave an empty to-do: if everything was a date, keep what was typed.
        result.title = title.isEmpty ? input.trimmingCharacters(in: .whitespaces) : title
        result.tags = hashtags(in: result.title)
        return result
    }
}

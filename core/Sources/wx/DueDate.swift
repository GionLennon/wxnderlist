import Foundation
import WxCore

/// Turns a `--due` value into a YYYY-MM-DD day: a real YYYY-MM-DD date, or a
/// phrase the apps' quick add understands on its own ("tomorrow", "fri",
/// "dec 3"), read with the same calendar and today. Anything else is an error.
func parseDue(_ text: String, now: Date = Date(), timeZone: TimeZone = .current) throws -> String {
    let input = text.trimmingCharacters(in: .whitespaces)
    if input.wholeMatch(of: /\d{4}-\d{2}-\d{2}/) != nil {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timeZone
        f.dateFormat = "yyyy-MM-dd"
        f.isLenient = false
        // Round-trips only if it's a real day (no 2026-02-30).
        guard let d = f.date(from: input), f.string(from: d) == input else { throw CLIError("\(input) isn't a real date") }
        return input
    }
    // The whole phrase must be one date: QuickAdd keeps the input as the title
    // when everything was read as a date, and nothing else may come with it.
    let parsed = QuickAdd.parse(input, now: now, timeZone: timeZone)
    guard !input.isEmpty, let due = parsed.dueDate, parsed.title == input,
        parsed.recurrenceType == nil, parsed.remindAt == nil, !parsed.starred
    else {
        throw CLIError("Couldn't read \"\(text)\" as a due date. Use YYYY-MM-DD or a day like \"tomorrow\", \"fri\" or \"dec 3\".")
    }
    return due
}

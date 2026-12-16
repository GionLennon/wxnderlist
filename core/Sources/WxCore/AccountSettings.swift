import Foundation

/// Account settings that affect more than one screen.
extension Store {
    /// The calendars' first weekday (Calendar.firstWeekday: 1 Sunday, 2 Monday, 7 Saturday).
    public func firstWeekday() -> Int {
        switch (try? setting("start_week")) ?? "monday" {
        case "sunday": 1
        case "saturday": 7
        default: 2
        }
    }

    /// A calendar that starts the week where the person chose.
    public func calendar() -> Calendar {
        var calendar = Calendar.current
        calendar.firstWeekday = firstWeekday()
        return calendar
    }

}

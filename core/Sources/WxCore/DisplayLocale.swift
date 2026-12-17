import Foundation

/// The locale for dates and names of months and days that people read in the apps.
///
/// The iPhone app has translations, so it follows the device. The Mac app, `wx` and the tests have
/// none (their main bundle only has English), so they keep `en_US_POSIX`, which is what every
/// display format here was written for. Formats the apps send or store never use this: they stay
/// `en_US_POSIX` (ISO days and times, `QuickAdd` keywords).
public enum DisplayLocale {
    /// True when the app has a translation for the language the device is set to (not English).
    public static var translated: Bool { (Bundle.main.preferredLocalizations.first ?? "en") != "en" }

    public static var current: Locale { translated ? Locale.current : Locale(identifier: "en_US_POSIX") }

    /// A formatter that writes `pattern` in English, or `template` in the device's language
    /// (a template says which parts and lets the language order and word them).
    public static func formatter(english pattern: String, template: String, timeZone: TimeZone? = nil, calendar: Calendar? = nil) -> DateFormatter {
        let f = DateFormatter()
        if let timeZone { f.timeZone = timeZone }
        if let calendar { f.calendar = calendar }
        f.locale = current
        if translated { f.setLocalizedDateFormatFromTemplate(template) } else { f.dateFormat = pattern }
        return f
    }
}

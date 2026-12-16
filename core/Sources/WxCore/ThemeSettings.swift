import Foundation

/// The account's look, from its settings (per account, not shared with anyone):
/// the theme, light or dark (the `appearance` setting), the font (the theme's
/// own, or a chosen one) and whether the completion sound plays (the sound
/// itself is the theme's).
public struct Appearance: Sendable, Equatable {
    /// Which of a theme's two sets to draw with.
    public enum Mode: String, Sendable, CaseIterable {
        /// Follow the device (the default).
        case system, light, dark
        public var label: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

        /// The mode for a stored `appearance` setting (nil when never set) and
        /// `theme` setting: an older dark theme with none set stays dark.
        public init(setting: String?, theme: String?) {
            self = setting.flatMap(Mode.init(rawValue:)) ?? (theme.map(Theme.formerDarkNames.contains) == true ? .dark : .system)
        }
    }

    public let theme: Theme
    public let mode: Mode
    public let font: Theme.Font
    /// The font setting as stored: "theme" or a font's name.
    public let fontChoice: String
    public let soundOn: Bool

    public var sound: Theme.Sound { theme.sound }

    public init(theme: Theme, mode: Mode = .system, fontChoice: String, soundOn: Bool) {
        self.theme = theme
        self.mode = mode
        self.fontChoice = fontChoice
        self.font = Theme.Font(rawValue: fontChoice) ?? theme.font
        self.soundOn = soundOn
    }

    /// Whether to draw dark, given whether the device is dark now.
    public func isDark(systemDark: Bool) -> Bool {
        switch mode {
        case .system: systemDark
        case .light: false
        case .dark: true
        }
    }

    /// The set to draw with.
    public func set(systemDark: Bool) -> ColorSet { theme.set(dark: isDark(systemDark: systemDark)) }

    /// The colours to draw with.
    public func colors(systemDark: Bool) -> ColorSet.Colors { set(systemDark: systemDark).colors }

    public static let `default` = Appearance(theme: Theme.named(nil), fontChoice: "theme", soundOn: true)

    /// The settings to write, in order, to choose the theme `name`: the theme,
    /// and first, while the font follows the theme, the font shown now. So
    /// choosing a theme never changes the font (fixtures/theme-choice.json).
    /// Choosing the theme already shown writes nothing.
    public func settingsToChoose(theme name: String) -> [(key: String, value: String)] {
        let chosen = Theme.named(name)
        guard chosen != theme else { return [] }
        let pin: [(key: String, value: String)] = Theme.Font(rawValue: fontChoice) == nil ? [("font", font.rawValue)] : []
        return pin + [("theme", chosen.name)]
    }
}

extension Store {
    public func appearance() -> Appearance {
        let theme = try? setting("theme")
        return Appearance(
            theme: Theme.named(theme),
            mode: Appearance.Mode(setting: try? storedSetting("appearance"), theme: theme),
            fontChoice: (try? setting("font")) ?? "theme",
            soundOn: ((try? setting("sounds")) ?? "true") != "false"
        )
    }
}

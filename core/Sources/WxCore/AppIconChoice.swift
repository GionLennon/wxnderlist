import Foundation

/// Which app icon this device shows: the theme's, or one picked in Settings ▸ Appearance.
/// Kept on the device, not synced: an icon belongs to one Dock or Home Screen.
public struct AppIconChoice: Equatable, Sendable {
    /// The icon goes with the theme until someone picks one.
    public private(set) var matchesTheme: Bool
    /// The picked icon's theme (its id); only counts when `matchesTheme` is off.
    public private(set) var picked: String

    public init(matchesTheme: Bool = true, picked: String = Theme.named(nil).id) {
        self.matchesTheme = matchesTheme
        self.picked = picked
    }

    /// The theme whose icon to show.
    public func icon(theme: Theme) -> Theme {
        matchesTheme ? theme : Theme.all.first { $0.id == picked } ?? Theme.named(nil)
    }

    /// Picking an icon stops it following the theme.
    public static func picking(_ icon: Theme) -> AppIconChoice { AppIconChoice(matchesTheme: false, picked: icon.id) }

    /// Match theme, turned on or off. Off keeps the icon that's showing.
    public static func matching(_ on: Bool, showing: Theme) -> AppIconChoice { AppIconChoice(matchesTheme: on, picked: showing.id) }

    private static let matchesKey = "appIconMatchesTheme", pickedKey = "appIcon", shownKey = "appIconShown"

    public init(from defaults: UserDefaults) {
        self.init(matchesTheme: defaults.object(forKey: Self.matchesKey) as? Bool ?? true,
                  picked: defaults.string(forKey: Self.pickedKey) ?? Theme.named(nil).id)
    }

    public func save(to defaults: UserDefaults) {
        defaults.set(matchesTheme, forKey: Self.matchesKey)
        defaults.set(picked, forKey: Self.pickedKey)
    }

    /// The theme whose icon is on the Home Screen. `systemName` is iOS's own answer, but on some installs
    /// (an app signed by a signing service) it's nil though the icon did change: then what this device
    /// last set counts, or else the icon picked here.
    public static func shown(systemName: String?, in defaults: UserDefaults) -> Theme {
        if let systemName, let theme = Theme.all.first(where: { $0.appIconName == systemName }) { return theme }
        let choice = AppIconChoice(from: defaults)
        let id = defaults.string(forKey: shownKey) ?? (choice.matchesTheme ? nil : choice.picked)
        return Theme.all.first { $0.id == id } ?? Theme.named(nil)
    }

    /// This device set that icon.
    public static func remember(shown icon: Theme, in defaults: UserDefaults) { defaults.set(icon.id, forKey: shownKey) }
}

extension Theme {
    /// Its app icon in the apps (apple/AppIcons, from bin/gen-app-icons); nil for the app's own, Classic's.
    public var appIconName: String? { id == Theme.named(nil).id ? nil : "AppIcon-\(id)" }
    /// Its app icon as a picture, for Settings (apple/AppIconPictures.xcassets).
    public var appIconPicture: String { "app-icon-\(id)" }
    /// Its app icon as the Mac app sets it in the Dock (apple/DockIcons.xcassets); nil for the app's own, Classic's.
    public var dockIconPicture: String? { appIconName == nil ? nil : "dock-icon-\(id)" }
    /// The theme whose app icon has that name.
    public static func appIcon(named name: String?) -> Theme { all.first { $0.appIconName == name } ?? named(nil) }
}

/// The app icons' places in Settings ▸ Appearance: the ring around the one showing.
public enum AppIconRing {
    public static let gap: Double = 4
    public static let width: Double = 2
    /// Round an icon `size` wide, at the ring's middle.
    public static func radius(_ size: Double) -> Double { size * 0.235 + gap + width / 2 }
}

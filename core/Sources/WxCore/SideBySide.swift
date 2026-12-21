import Foundation

/// An iPhone that folds, open and wider than it's tall: the lists (or a list) in the left half and
/// the open to-do in the right one, the same width, so they meet at the fold. Everywhere else the
/// iPhone shows one screen at a time. Both are drawn from the one path, so folding the phone
/// with a to-do open shows that to-do, with Back to its list.
public enum SideBySide {
    /// Halves narrower than this would be less than an iPhone's width.
    public static let narrowest = 375.0

    /// `tall`: there's room for more than a phone on its side has (a regular height).
    public static func shows(width: Double, tall: Bool) -> Bool { tall && width >= narrowest * 2 }

    /// How wide each half is inside a window's safe area, so both reach its middle.
    public static func halves(width: Double, leading: Double, trailing: Double) -> (left: Double, right: Double) {
        let half = (leading + width + trailing) / 2
        return (max(0, half - leading), max(0, half - trailing))
    }

    /// The path's two parts: what's on the left, and the to-dos on the right (the first one,
    /// then those opened from it).
    public static func split<Screen>(_ path: [Screen], isTodo: (Screen) -> Bool) -> (left: [Screen], right: [Screen]) {
        let at = path.firstIndex(where: isTodo) ?? path.count
        return (Array(path[..<at]), Array(path[at...]))
    }

    /// The path after the left half went somewhere: the to-do stays only while its list does.
    public static func leftWent<Screen: Equatable>(to left: [Screen], from path: [Screen], isTodo: (Screen) -> Bool) -> [Screen] {
        left == split(path, isTodo: isTodo).left ? path : left
    }

    /// The path after the right half went deeper into to-dos, or back (`deeper`: what's over its first one).
    public static func rightWent<Screen>(to deeper: [Screen], from path: [Screen], isTodo: (Screen) -> Bool) -> [Screen] {
        let parts = split(path, isTodo: isTodo)
        return parts.left + parts.right.prefix(1) + deeper
    }
}

/// The iPad's three panes, shaped as the Mac's: the lists narrow on the left, the open to-do narrow on
/// the right (gone when none is open), and the list with all the room between them.
public enum PadPanes {
    public static let lists = (least: 230.0, usual: 264.0, most: 320.0)

    /// The open to-do's width in a window this wide.
    public static func todo(window: Double) -> Double { min(max((window * 0.28).rounded(), 352), 440) }

    /// The open to-do is a card, as on the Mac: this much ground to its right and below it (none to its
    /// left: it follows the list), and a little under the status bar.
    public static let cardMargin = (top: 4.0, side: 12.0)
}

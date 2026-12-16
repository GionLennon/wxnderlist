import Foundation

/// A Home screen row lifted (held for its menu, or dragged) is its card: exactly the cell
/// the row is drawn in, rounded where its group is rounded. The iPhone measures the cell (its
/// row background's frame) and the row's content, and shapes the lift from them, so the
/// card is the cell's size whatever the row's padding (a group's first and last rows are 6
/// taller: `cardEdges`), text size or insets. (It guessed the cell from the content once,
/// 44 tall and 12 round, and lifted a squat pill shorter than the card it came from.)
public enum HomeRowCard {
    /// An inset group's corners on iOS 26: 26 round (measured from the simulator's pixels;
    /// UIKit's list header background says the same).
    public static let groupRadius = 26.0
    /// A corner inside a group (between two rows). The cell is square there, but a lifted
    /// card with square corners reads as a box torn out of the group, beside a rounded menu:
    /// rounded a little, it's still a card, and at the lift's start it differs from the
    /// cell by only a few points in its corners.
    public static let innerRadius = 10.0

    public struct Box: Equatable, Sendable {
        public var x, y, width, height: Double
        public init(x: Double, y: Double, width: Double, height: Double) {
            self.x = x; self.y = y; self.width = width; self.height = height
        }
    }

    public struct Card: Equatable, Sendable {
        /// The cell, in the row content's own coordinates (its origin at the content's top left).
        public var frame: Box
        public var topRadius: Double
        public var bottomRadius: Double
    }

    /// The card for a row whose content is at `content` in a cell at `cell` (both in one
    /// coordinate space, the screen's), its group's `first` and/or `last` row.
    public static func card(cell: Box, content: Box, first: Bool, last: Bool) -> Card {
        Card(frame: Box(x: cell.x - content.x, y: cell.y - content.y, width: cell.width, height: cell.height),
             topRadius: first ? groupRadius : innerRadius,
             bottomRadius: last ? groupRadius : innerRadius)
    }
}

/// Where a scrolled list may be scrolled to, on every client. A list that gets shorter while it's
/// scrolled to (or near) its end, a to-do moved to another list or deleted, has to scroll up with
/// it: its end meets the bottom of the view, and the rows above come into view. Left where it was,
/// it would stand scrolled past its end, with the view's bottom empty.
public enum ScrollClamp {
    /// The top of what's in view (`top`, as far down the content as it's scrolled) kept within the
    /// content: no higher than its start, no lower than where its end meets the view's bottom.
    /// The insets are the room the view leaves above and below the content (a title bar, a last
    /// row's space). nil: it's already within, nothing to do.
    public static func top(_ top: Double, contentHeight: Double, viewHeight: Double, insetTop: Double = 0, insetBottom: Double = 0) -> Double? {
        let first = -insetTop
        let last = max(first, contentHeight + insetBottom - viewHeight)
        let kept = min(max(top, first), last)
        return kept == top ? nil : kept
    }
}

/// Whether a list's rows going and coming may slide (the Mac's table animates them). A row taken
/// out or put in above the first one in view moves every row in view down or up, and brings a
/// row in from above that was never drawn: the table's animation moves only the rows it had
/// drawn, so that one would stand blank at the top. Then the change happens at once, no slide.
/// `removals` are rows of the list before, `insertions` rows of the list after, `firstInView`
/// the first row in view before.
public enum RowMotion {
    public static func slides(removals: [Int], insertions: [Int], firstInView: Int) -> Bool {
        removals.allSatisfy { $0 >= firstInView } && insertions.allSatisfy { $0 >= firstInView }
    }
}

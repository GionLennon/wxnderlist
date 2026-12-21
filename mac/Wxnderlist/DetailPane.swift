import AppKit

/// Opens and closes the window's detail pane.
@MainActor final class DetailPane {
    private let item: NSSplitViewItem
    /// Whether the pane should be open now.
    private let wanted: () -> Bool
    private var waiting = false

    init(item: NSSplitViewItem, wanted: @escaping () -> Bool) {
        self.item = item
        self.wanted = wanted
    }

    /// Opens or closes the pane to match. Animated, it slides once everything that happens now is
    /// done: going to a to-do in another list clears the selection, then selects it, and a pane
    /// asked to close and open at the same moment ends up closed.
    func follow(animated: Bool) {
        guard animated else {
            // Not animated: the animator doesn't collapse a plain (non-inspector) split item.
            if item.isCollapsed == wanted() { item.isCollapsed = !wanted() }
            return
        }
        guard !waiting else { return }
        waiting = true
        DispatchQueue.main.async { [self] in
            waiting = false
            let show = wanted()
            guard item.isCollapsed == show else { return }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.2
                context.allowsImplicitAnimation = true
                item.animator().isCollapsed = !show
            }
        }
    }
}

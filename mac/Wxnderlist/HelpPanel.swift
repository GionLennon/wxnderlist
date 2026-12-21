import AppKit
import WxCore

/// Help ▸ Keyboard Shortcuts and Quick Add Tips: small panels you can keep open.
final class HelpPanel: NSWindowController {
    enum Kind { case shortcuts, quickAdd }
    nonisolated(unsafe) static var open: [HelpPanel] = []

    static let shortcuts: [(String, String)] = CommandBar.shortcuts.map { ($0.keys, $0.what) } + [
        ("⌘N", "New to-do (in the add field)"),
        ("⌘⇧N", "New list"),
        ("⌘⌥N", "New folder"),
        ("⌘D", "Complete or reopen"),
        ("⌘S", "Star"),
        ("⌘⌥T / ⌘⌥Y", "Due today / tomorrow"),
        ("⌘⇧M", "Move to another list"),
        ("⌘⌃C", "Copy a link to it"),
        ("⌘⇧H", "Show or hide completed"),
        ("Return", "Edit the title"),
        ("⌫", "Delete (⌘Z brings it back)"),
        ("⌘C / ⌘V", "Copy titles / paste lines as to-dos"),
        ("⌘⇧S", "Share the list"),
        ("⌘F", "Search"),
        ("⌘R", "Sync now"),
        ("⌘,", "Settings"),
        ("⌘0", "Show the main window"),
        ("⌘/", "This panel"),
    ]

    static let quickAdd: [(String, String)] = [
        ("tomorrow", "Offers “Tomorrow”: click it (or Tab) to set it"),
        ("friday at 5pm", "Offers Friday with a reminder at 5pm"),
        ("every 2 weeks", "Offers a repeat"),
        ("*", "Star it"),
        ("#home", "A tag (click it to find the rest)"),
        ("@Helper …", "Assign it to that member (an agent works it)"),
    ]

    static func show(_ kind: Kind) {
        if let existing = open.first(where: { $0.kind == kind }) { return existing.showWindow(nil) }
        let panel = HelpPanel(kind)
        open.append(panel)
        panel.showWindow(nil)
    }

    let kind: Kind

    init(_ kind: Kind) {
        self.kind = kind
        let rows = kind == .shortcuts ? Self.shortcuts : Self.quickAdd
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 380, height: 300), styleMask: [.titled, .closable, .utilityWindow], backing: .buffered, defer: false)
        panel.title = kind == .shortcuts ? String(localized: "Keyboard Shortcuts") : String(localized: "Quick Add Tips")
        panel.isFloatingPanel = false
        panel.hidesOnDeactivate = false
        super.init(window: panel)
        let grid = NSGridView(views: rows.map { key, what in
            let k = NSTextField(labelWithString: key)
            k.font = kind == .shortcuts ? .monospacedSystemFont(ofSize: 12, weight: .medium) : .systemFont(ofSize: 12, weight: .semibold)
            if kind == .shortcuts, let font = k.font {
                k.attributedStringValue = .keys(key, font: font, color: .labelColor)
                k.setAccessibilityLabel(key)
            }
            let w = NSTextField(labelWithString: what)
            w.textColor = .secondaryLabelColor
            return [k, w]
        })
        grid.column(at: 0).xPlacement = .trailing
        grid.rowSpacing = 6
        grid.columnSpacing = 14
        let stack = NSStackView(views: [grid])
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 22, bottom: 18, right: 22)
        panel.contentView = stack
        panel.setContentSize(stack.fittingSize)
        panel.center()
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: panel, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { HelpPanel.open.removeAll { $0 === self } }
        }
    }

    required init?(coder: NSCoder) { fatalError() }
}

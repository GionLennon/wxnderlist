import AppKit
import WxCore

/// History for a to-do or a list: who did what and when, drawn as the activity
/// is (an `ActivityViewController` given the entries: days, events, cards, Show
/// N more), with a way to go back from a card's menu (one change, or the whole
/// list to that moment). A list's opens from its ⋯, or beside its sidebar row, as a popover on the activity's
/// material (`HistoryPanel.popover`); a to-do's in a window (`HistoryWindowController`).
/// Both are a `HistoryPanel`.
final class HistoryPanel: NSViewController {
    enum Subject: Hashable {
        case task(String)
        case list(String)
    }

    /// The entries last fetched for each subject (this run only): a history opens with
    /// them at once and catches up when the server answers.
    static var fetched: [Subject: [HistoryEntry]] = [:]

    let model: AppModel
    let subject: Subject
    let status = NSTextField(labelWithString: "")
    var feed: ActivityViewController!
    var entries: [HistoryEntry] { feed.history?.entries ?? [] }
    /// Called when the subject goes away (deleted) or is renamed.
    var onTitle: ((String) -> Void)?
    var onGone: (() -> Void)?
    /// A list's popover: what makes it a window when it's dragged away.
    var tearOff: HistoryTearOff?

    init(model: AppModel, subject: Subject, onMaterial: Bool) {
        self.model = model
        self.subject = subject
        super.init(nibName: nil, bundle: nil)
        feed = ActivityViewController(model: model, history: .init(subject: subject, entries: Self.fetched[subject] ?? [], loaded: Self.fetched[subject] != nil, restore: { [weak self] entry, wholeList in
            if wholeList { self?.restoreList(to: entry) } else { self?.restore(entry) }
        }))
        feed.paintsGround = onMaterial
        feed.staysOpen = !onMaterial
        for name in [Notification.Name.storeDidChange, .pagesDidChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(storeChanged), name: name, object: model)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        status.textColor = .secondaryLabelColor
        status.font = ActivityLayout.font(11)
        status.lineBreakMode = .byTruncatingTail
        let stack = NSStackView(views: [feed.view, status])
        stack.orientation = .vertical
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: 10, right: 0)
        stack.distribution = .fill
        // The events take the width and whatever height the status line leaves.
        feed.view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        feed.view.setContentHuggingPriority(.defaultLow, for: .vertical)
        status.setContentHuggingPriority(.required, for: .vertical)
        addChild(feed)
        view = stack
    }

    /// As tall as the events (the activity's rule, up to 746) plus the status line.
    func fit() {
        preferredContentSize = NSSize(width: ActivityViewController.width, height: feed.preferredContentSize.height + 32)
    }

    /// The subject as stored now: its title, and its revision
    /// (every edit, and every change inside a list, bumps it).
    var current: (title: String, revision: Int)? {
        switch subject {
        case .task(let id): model.task(id).map { ($0.title, $0.revision) }
        case .list(let id): model.list(id).map { ($0.isInbox ? "Inbox" : $0.title, $0.revision) }
        }
    }
    private var loadedRevision: Int?

    /// History follows the subject: a new edit adds an entry, a rename retitles
    /// the window, and a deleted to-do or list takes its history with it.
    @objc func storeChanged() {
        guard let current else { onGone?(); return }
        onTitle?(current.title)
        if current.revision != loadedRevision { load() }
    }

    func load() {
        loadedRevision = current?.revision
        let engine = model.engine, subject = subject
        Task {
            do {
                let entries: [HistoryEntry]
                switch subject {
                case .task(let id): entries = try await engine.history(task: id)
                case .list(let id): entries = try await engine.history(list: id)
                }
                Self.fetched[subject] = entries
                feed.history?.entries = entries
                feed.history?.loaded = true
                feed.reload()
                fit()
                status.stringValue = entries.count > 1 ? String(localized: "Right-click a change to go back to it.") : ""
            } catch {
                feed.history?.loaded = true
                feed.reload()
                status.stringValue = String(localized: "History needs a connection to the server.")
            }
        }
    }

    func restore(_ entry: HistoryEntry) {
        let engine = model.engine
        status.stringValue = String(localized: "Restoring…")
        Task {
            do {
                try await engine.restore(entry)
                load()
            } catch {
                status.stringValue = String(localized: "Couldn't restore that (it may have changed meanwhile).")
            }
        }
    }

    func restoreList(to entry: HistoryEntry) {
        guard case .list(let listID) = subject else { return }
        guard Prompt.confirm(String(localized: "Restore the list to \(entry.at.shortTimestamp)?"),
                             message: String(localized: "To-dos added since then are deleted, deleted ones come back, and changes are undone. You can undo this from History too."),
                             button: String(localized: "Restore"))
        else { return }
        let engine = model.engine
        status.stringValue = String(localized: "Restoring…")
        Task {
            do {
                try await engine.restoreList(listID, to: entry.at)
                load()
            } catch {
                status.stringValue = String(localized: "Some things couldn't be restored; try again.")
            }
        }
    }

    // MARK: A list's, from its ⋯

    nonisolated(unsafe) static weak var shown: NSPopover?

    /// Opens at once (with what was fetched last, if anything), on the activity's material,
    /// and fills in as the server answers. Dragged away it becomes a History window, as the
    /// activity does (`HistoryTearOff`): the popover closes as it's torn off.
    static func popover(model: AppModel, list id: String, from button: NSView, edge: NSRectEdge = .minY) {
        // Torn off into a window: ⋯ brings it forward, or closes it when it's in front already.
        if let torn = HistoryWindowController.open.first(where: { $0.subject == .list(id) }), let window = torn.window, window.isVisible {
            return window.isKeyWindow ? window.performClose(nil) : window.makeKeyAndOrderFront(nil)
        }
        if let shown, shown.isOnScreen {
            shown.close()
            // Asked for again: it closes. Another list's takes its place.
            if (shown.contentViewController as? HistoryPanel)?.subject == .list(id) { return }
        }
        let panel = HistoryPanel(model: model, subject: .list(id), onMaterial: true)
        let popover = NSPopover()
        popover.contentViewController = panel
        popover.behavior = .semitransient
        // A popover holds its delegate weakly: the panel keeps it.
        panel.tearOff = HistoryTearOff(model: model, list: id)
        popover.delegate = panel.tearOff
        panel.onGone = { [weak popover] in popover?.close() }
        _ = panel.view
        panel.feed.reload()
        panel.fit()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: edge)
        shown = popover
        panel.load()
    }
}

extension NSPopover {
    /// Up and visible: a popover can still say `isShown` once its window is gone.
    var isOnScreen: Bool { isShown && contentViewController?.view.window?.isVisible == true }
}

/// A list's history popover dragged away becomes a History window of its own, as the activity's
/// does (`MainWindowController.detachableWindow`). AppKit's own torn-off popover keeps saying it's
/// shown after its window is closed, and its close button sits over "History". With a window of our own AppKit closes the popover as it's torn off.
@MainActor final class HistoryTearOff: NSObject, NSPopoverDelegate {
    let model: AppModel
    let list: String
    init(model: AppModel, list: String) { self.model = model; self.list = list }

    func popoverShouldDetach(_ popover: NSPopover) -> Bool { true }

    /// A window with a history of its own (AppKit asks for its own content, not the popover's),
    /// as big as the popover was; it opens with what the popover showed and catches up.
    func detachableWindow(for popover: NSPopover) -> NSWindow? {
        guard let title = model.list(list)?.title else { return nil }
        let controller = HistoryWindowController(model: model, subject: .list(list), title: title)
        HistoryWindowController.open.append(controller)
        if let size = popover.contentViewController?.view.frame.size, size.height > 0 { controller.window?.setContentSize(size) }
        controller.panel.load()
        return controller.window
    }
}

/// A to-do's (or a list's, from the menus) history in a window of its own.
final class HistoryWindowController: NSWindowController {
    typealias Subject = HistoryPanel.Subject

    nonisolated(unsafe) static var open: [HistoryWindowController] = []
    let panel: HistoryPanel
    var subject: Subject { panel.subject }
    var feed: ActivityViewController { panel.feed }
    var entries: [HistoryEntry] { panel.entries }

    static func show(model: AppModel, _ subject: Subject, title: String) {
        if let existing = open.first(where: { $0.subject == subject }) {
            existing.showWindow(nil)
            return existing.panel.load()
        }
        let controller = HistoryWindowController(model: model, subject: subject, title: title)
        open.append(controller)
        controller.showWindow(nil)
        controller.panel.load()
    }

    init(model: AppModel, subject: Subject, title: String) {
        panel = HistoryPanel(model: model, subject: subject, onMaterial: false)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: ActivityViewController.width, height: 560), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = String(localized: "History of “\(title)”")
        // The activity's events are laid out for its width: taller or shorter, not wider.
        window.contentMinSize = NSSize(width: ActivityViewController.width, height: 240)
        window.contentMaxSize = NSSize(width: ActivityViewController.width, height: .greatestFiniteMagnitude)
        super.init(window: window)
        window.contentViewController = panel
        window.setContentSize(NSSize(width: ActivityViewController.width, height: 560))
        window.center()
        panel.onTitle = { [weak window] title in
            let text = String(localized: "History of “\(title)”")
            if window?.title != text { window?.title = text }
        }
        panel.onGone = { [weak self] in self?.close() }
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { HistoryWindowController.open.removeAll { $0 === self } }
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    var status: NSTextField { panel.status }
    func load() { panel.load() }
}

import AppKit
import WxCore

/// Copy Link (a to-do's row menu and the detail's ⋯) and opening `wx://task/<id>`
/// (or `wxnderlist://task/<id>`): see `TaskLink` in WxCore.
enum TaskLinks {
    /// The person's pasteboard, or a check's own.
    static var pasteboard: NSPasteboard { Checks.pasteboard }

    static let urlName = NSPasteboard.PasteboardType("public.url-name")

    /// One to-do: its link as text and as a URL titled by the to-do (Notes and Mail show the
    /// title). Several: a line each, "Title — wx://task/<id>". Says so in the toast.
    static func copy(_ tasks: [TaskRecord], model: AppModel) {
        guard !tasks.isEmpty else { return }
        write(tasks, to: pasteboard)
        let message = tasks.count == 1 ? String(localized: "Copied a link to “\(tasks[0].title)”") : String(localized: "Copied links to \(tasks.count) to-dos")
        NotificationCenter.default.post(name: .showToast, object: model, userInfo: ["message": message])
    }

    static func write(_ tasks: [TaskRecord], to board: NSPasteboard) {
        let item = NSPasteboardItem()
        item.setString(TaskLink.text(for: tasks.map { ($0.id, $0.title) }), forType: .string)
        if let one = tasks.first, tasks.count == 1 {
            item.setString(TaskLink.string(for: one.id), forType: .URL)
            item.setString(one.title, forType: urlName)
        }
        board.clearContents()
        board.writeObjects([item])
    }

    /// Is it a to-do's link (either scheme)? Other wx:// links (join, apple-sign-in) are handled elsewhere.
    static func isTaskLink(_ url: URL) -> Bool {
        TaskLink.schemes.contains(url.scheme?.lowercased() ?? "") && url.host?.lowercased() == "task"
    }

    /// Shows the to-do: its list, it selected, its detail open. One this Mac hasn't synced yet
    /// gets a sync first; one that isn't in this account says so in the toast.
    @MainActor static func open(_ url: URL, in window: MainWindowController) {
        let model = window.model
        guard let id = TaskLink.id(from: url.absoluteString) else {
            NotificationCenter.default.post(name: .showToast, object: model, userInfo: ["message": String(localized: "That isn't a link to a to-do")])
            return
        }
        window.showWindow(nil)
        NSApp.activate()
        func show() -> Bool {
            guard let task = model.task(id) else { return false }
            model.selection = .list(task.listID)
            model.selectedTaskIDs = [task.id]
            return true
        }
        if show() { return }
        Task { @MainActor in
            await model.coordinator.syncNow()
            if !show() {
                NotificationCenter.default.post(name: .showToast, object: model, userInfo: ["message": String(localized: "That to-do isn't in this account")])
            }
        }
    }
}

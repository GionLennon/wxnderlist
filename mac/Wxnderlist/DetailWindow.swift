import AppKit
import WxCore

/// An item's detail as a window of its own (double-click a row). Its own model
/// keeps the item selected, so the window draws that item from the store like
/// the pane does, and closes if the item goes away.
final class DetailWindowController: NSWindowController, NSWindowDelegate {
    let model: AppModel
    let taskID: String
    let detail: TaskDetailViewController

    init(model: AppModel, taskID: String) {
        self.model = model
        self.taskID = taskID
        detail = TaskDetailViewController(model: model)
        detail.fillsWindow = true
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 640),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        // The item's title is the card's heading: the title bar doesn't repeat it
        // (the Window menu still names the window by it).
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.title = model.task(taskID)?.title ?? ""
        window.contentViewController = detail
        window.setContentSize(NSSize(width: 420, height: 640))
        window.center()
        super.init(window: window)
        window.delegate = self
        NotificationCenter.default.addObserver(self, selector: #selector(changed), name: .storeDidChange, object: model)
        NotificationCenter.default.addObserver(self, selector: #selector(changed), name: .localPaletteChanged, object: model)
        changed()
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc func changed() {
        guard let task = model.task(taskID) else { return close() }
        if window?.title != task.title { window?.title = task.title }
        // The to-do fills the window (no card): the window is the card's colour.
        window?.backgroundColor = model.palette.bgRaised
    }
}

#if DEBUG
import AppKit
import WxCore

/// Snapshot runs (bin/mac-check) with real dialogs. A step queues the
/// buttons to press; when an alert runs, its picture is saved next to the
/// snapshot (`<name>-dialog1.png`, …), its text is kept for the report, and
/// the queued button is pressed, as a person would.
@MainActor
enum SnapshotDialogs {
    struct Seen: Encodable {
        let title: String
        let text: String
        let pressed: String
        /// What the dialog's field held when it came (before anything was typed): "" without one.
        var field = ""
        /// The main queue didn't run while it was open: it was opened inside a main-queue job
        /// (a Task or a queued block) instead of from the run loop (Dialog.run).
        var stalled = false
    }

    /// The dialog being answered, and whether a block queued on the main queue when it came has run.
    static var probe: (window: ObjectIdentifier, ran: Bool, ticks: Int)?

    static var answers: [String] = []
    static var seen: [Seen] = []
    /// Typed into the next dialog that has a field.
    static var typeNext: String?
    static var picturePath = ""
    static var timer: Timer?

    static func answer(_ buttons: [String], picturePath: String) {
        answers += buttons
        self.picturePath = picturePath
        guard timer == nil else { return }
        // .common includes the modal panel mode, so this runs while an alert waits.
        let timer = Timer(timeInterval: 0.25, repeats: true) { _ in MainActor.assumeIsolated { pressNext() } }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    static func pressNext() {
        // An app-modal alert, or one begun as a sheet on a window.
        guard !answers.isEmpty, let window = NSApp.modalWindow ?? NSApp.windows.lazy.compactMap(\.attachedSheet).first,
              let content = window.contentView else { return }
        // First, a block on the main queue: it runs while the dialog waits, unless the dialog
        // holds the queue. Pressed once it ran, or after 2 seconds.
        let id = ObjectIdentifier(window)
        if probe?.window != id {
            probe = (id, false, 0)
            DispatchQueue.main.async { MainActor.assumeIsolated { if probe?.window == id { probe?.ran = true } } }
            return
        }
        probe?.ticks += 1
        guard let probed = probe, probed.ran || probed.ticks >= 8 else { return }
        probe = nil
        let held = textFields(in: content).first(where: \.isEditable)?.stringValue ?? ""
        if let text = typeNext, let field = textFields(in: content).first(where: \.isEditable) {
            field.stringValue = text
            typeNext = nil
        }
        let labels = textFields(in: content).filter { !$0.isEditable }.map(\.stringValue).filter { !$0.isEmpty }
        let picture = picturePath.replacingOccurrences(of: ".png", with: "-dialog\(seen.count + 1).png")
        Snapshot.writeWindow(window, to: picture)
        let answer = answers.removeFirst()
        seen.append(Seen(title: labels.first ?? "", text: labels.dropFirst().joined(separator: "\n"), pressed: answer, field: held, stalled: !probed.ran))
        if let button = buttons(in: content).first(where: { $0.title == answer }) {
            button.performClick(nil)
        } else {
            // A typo in a check, or a dialog with other buttons: don't hang.
            NSApp.abortModal()
        }
    }

    // Every alert or sheet in a run, for the report: the ones on screen at the end, and every one that
    // appeared (an alert that became key, a sheet begun on a window), even if something closed it.
    static var alertsOrSheetsSeen: [String] = []
    static var watchingWindows: [NSObjectProtocol] = []

    static func watchWindows() {
        guard watchingWindows.isEmpty else { return }
        let center = NotificationCenter.default
        watchingWindows = [
            center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { note in
                // Delivered on the main queue (queue: .main).
                nonisolated(unsafe) let window = note.object as? NSWindow
                MainActor.assumeIsolated {
                    if let window, isAlertOrSheet(window) { alertsOrSheetsSeen.append(describe(window)) }
                }
            },
            center.addObserver(forName: NSWindow.willBeginSheetNotification, object: nil, queue: .main) { note in
                nonisolated(unsafe) let parent = note.object as? NSWindow
                MainActor.assumeIsolated {
                    alertsOrSheetsSeen.append("a sheet on “\(parent?.title ?? "")”")
                }
            },
        ]
    }

    static func isAlertOrSheet(_ window: NSWindow) -> Bool {
        window.isSheet || window.isModalPanel || window === NSApp.modalWindow || String(describing: type(of: window)).contains("Alert")
    }

    static func describe(_ window: NSWindow) -> String {
        let labels = window.contentView.map { textFields(in: $0).map(\.stringValue).filter { !$0.isEmpty } } ?? []
        return "\(type(of: window)): \(labels.first ?? window.title)"
    }

    /// Alerts and sheets on screen now (as an attached sheet or a window of their own).
    static func visibleAlertsOrSheets() -> [String] {
        var windows = NSApp.windows.filter { $0.isVisible && isAlertOrSheet($0) }
        for sheet in NSApp.windows.compactMap(\.attachedSheet) where !windows.contains(sheet) { windows.append(sheet) }
        return windows.map(describe)
    }

    static func textFields(in view: NSView) -> [NSTextField] {
        ((view as? NSTextField).map { [$0] } ?? []) + view.subviews.flatMap(textFields)
    }

    static func buttons(in view: NSView) -> [NSButton] {
        ((view as? NSButton).map { [$0] } ?? []) + view.subviews.flatMap(buttons)
    }
}

extension Snapshot {
    /// Steps that answer dialogs, through the same code the menus and Settings use.
    /// True if the verb was one of them.
    static func dialogStep(_ verb: String, _ arg: String, _ controller: MainWindowController, picturePath: String) async -> Bool {
        let model = controller.model
        switch verb {
        case "answer":
            // The buttons to press on the next dialogs, in order ("Delete|OK").
            SnapshotDialogs.answer(arg.split(separator: "|").map(String.init), picturePath: picturePath)
        case "restoredServer":
            // What a server put back from a backup says when the app connects ("restoredServer:a1").
            RestoredServerQuestion.askSoon(WeakModel(model), restored: arg)
        case "typeInDialog":
            // Typed into the next dialog's field before its button is pressed.
            SnapshotDialogs.typeNext = arg
        case "addDevice":
            // Settings ▸ Account ▸ Add a Device…, and a picture of its sheet (<name>-add-device.png)
            // once it shows a QR code.
            SettingsWindowController.show(model: model)
            guard let settings = SettingsWindowController.shared else { return false }
            settings.choose(pane: "Account")
            settings.showAddDevice()
            guard let view = settings.account.addDevice, let sheet = settings.account.sheet else { return false }
            for _ in 0..<40 { guard view.qrView.image == nil else { break }; try? await Task.sleep(for: .milliseconds(250)) }
            await Settle.drain()
            if view.qrView.image != nil { writeWindow(sheet, to: picturePath.replacingOccurrences(of: ".png", with: "-add-device.png")) }
        case "deleteAccount":
            // Settings ▸ Account ▸ Delete Account… (its dialogs take the answers given).
            SettingsWindowController.show(model: model)
            // From the run loop, as a click comes.
            RunLoop.main.perform { MainActor.assumeIsolated { SettingsWindowController.shared?.deleteAccount() } }
            // Until its questions are answered: the next step could settle before the first one shows.
            for _ in 0..<40 {
                if SnapshotDialogs.answers.isEmpty { break }
                try? await Task.sleep(for: .milliseconds(250))
            }
        case "addEmail":
            // Settings ▸ Account ▸ Add Your Email… (a guest); a development server fills in the code.
            SnapshotDialogs.typeNext = arg
            SettingsWindowController.show(model: model)
            await Settle.drain()
            SettingsWindowController.shared?.addEmail()
            for _ in 0..<40 {
                if ((try? model.store.me()) ?? nil)?.isGuest == false { break }
                try? await Task.sleep(for: .milliseconds(250))
            }
        default:
            return false
        }
        return true
    }
}
#endif

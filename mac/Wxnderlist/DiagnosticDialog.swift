import AppKit
import WxCore

/// Help ▸ Send Diagnostic Report… (docs/diagnostics.md). It shows the report first, as plain
/// text you can read and select, with Send and Cancel; Send posts it, then says the code it got
/// (or why it couldn't, with the report still there to copy). What it says is WxCore's
/// `DiagnosticReport`; the text is made once, when it opens, and sent exactly as shown.
/// Signed out there's no account to send from: the report is shown with Copy Report instead.
@MainActor
enum DiagnosticDialog {
    /// What the last one showed and how it ended (the snapshot report's `diagnostic`, for mac-check).
    static var lastText: String?
    static var lastCode: String?
    static var lastProblem: String?

    static func run(model: AppModel?, window: NSWindow?) {
        Task { @MainActor in
            let size = window.map { DiagnosticReport.Size($0.frame.width, $0.frame.height) }
            let screen = (window?.screen ?? NSScreen.main).map { DiagnosticReport.Size($0.frame.width, $0.frame.height) }
            let text: String
            if let model {
                text = DiagnosticReport.text(from: await DiagnosticReport.gather(
                    platform: "macOS", server: model.account.server, store: model.store, coordinator: model.coordinator,
                    status: model.syncStatus, window: size, screen: screen))
            } else {
                text = DiagnosticReport.text(from: DiagnosticReport.appFacts(platform: "macOS", window: size, screen: screen))
            }
            lastText = text
            lastCode = nil
            lastProblem = nil
            let alert = NSAlert()
            alert.messageText = DiagnosticReport.title
            alert.informativeText = DiagnosticReport.intro
            alert.accessoryView = reportView(text)
            if model != nil {
                alert.addButton(withTitle: DiagnosticReport.sendButton)
                alert.addButton(withTitle: String(localized: "Cancel"))
                guard await Dialog.run({ alert.runModal() }) == .alertFirstButtonReturn, let model else { return }
                send(text, model: model)
            } else {
                alert.addButton(withTitle: DiagnosticReport.copyButton)
                alert.addButton(withTitle: String(localized: "Cancel"))
                if await Dialog.run({ alert.runModal() }) == .alertFirstButtonReturn { copy(text) }
            }
        }
    }

    static func send(_ text: String, model: AppModel) {
        let engine = model.engine
        // Counted until it's sent and said (a check waits for it).
        Deferred.begin()
        Task { @MainActor in
            defer { Deferred.end() }
            do {
                let receipt = try await engine.sendDiagnosticReport(text)
                lastCode = receipt.code
                let alert = NSAlert()
                alert.messageText = DiagnosticReport.sentTitle
                alert.informativeText = DiagnosticReport.sent(code: receipt.code, support: receipt.support)
                alert.addButton(withTitle: String(localized: "Done"))
                _ = await Dialog.run { alert.runModal() }
            } catch {
                DiagnosticLog.shared.record("diagnostic", error: error)
                let words = UserFacingError.words(for: error)
                lastProblem = words
                // The report stays, to copy and send another way.
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = DiagnosticReport.failedTitle
                alert.informativeText = words + "\n\n" + DiagnosticReport.copyInstead(support: DiagnosticReport.support(in: error))
                alert.accessoryView = reportView(text)
                alert.addButton(withTitle: DiagnosticReport.copyButton)
                alert.addButton(withTitle: String(localized: "Done"))
                if await Dialog.run({ alert.runModal() }) == .alertFirstButtonReturn { copy(text) }
            }
        }
    }

    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// The report: monospaced, selectable, scrolling; not editable (what's sent is what's shown).
    static func reportView(_ text: String) -> NSView {
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 460, height: 300))
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        let view = NSTextView(frame: scroll.bounds)
        view.isEditable = false
        view.isSelectable = true
        view.isRichText = false
        view.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        view.textContainerInset = NSSize(width: 6, height: 6)
        view.autoresizingMask = [.width]
        view.isVerticallyResizable = true
        view.textContainer?.widthTracksTextView = true
        view.string = text
        view.setAccessibilityLabel(String(localized: "Diagnostic report"))
        view.setAccessibilityIdentifier("diagnostic-report-text")
        scroll.documentView = view
        return scroll
    }
}

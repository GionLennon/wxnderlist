import AppKit
import ApplicationServices
import WxCore

/// What's selected in the frontmost app, as something to add: Mail's selected
/// message (an email to answer, with its message link), a browser's page (its
/// title and address, plus any selected text), or selected text anywhere.
///
/// Mail and the browsers are asked with AppleScript (macOS asks once to allow
/// Wxnderlist to control each); selected text comes through Accessibility
/// (allowed once in System Settings ▸ Privacy & Security ▸ Accessibility).
/// Without either, capturing still works: you get an empty capture to type into.
enum Capture {
    static let browsers: [String: Browser] = [
        "com.apple.Safari": .safari, "com.apple.SafariTechnologyPreview": .safari,
        "com.google.Chrome": .chromium, "company.thebrowser.Browser": .chromium,
        "com.brave.Browser": .chromium, "com.microsoft.edgemac": .chromium,
    ]

    enum Browser { case safari, chromium }

    /// The app to capture from: the frontmost one that isn't Wxnderlist.
    static var frontmostApp: NSRunningApplication? {
        let me = Bundle.main.bundleIdentifier
        if let front = NSWorkspace.shared.frontmostApplication, front.bundleIdentifier != me { return front }
        return nil
    }

    /// The capture for an app (nil when there's nothing to capture).
    static func from(_ app: NSRunningApplication?) -> SharedInbox.Item? {
        guard let app, let id = app.bundleIdentifier else { return nil }
        if id == "com.apple.mail" { return mailSelection() }
        let text = selectedText(in: app)
        if let browser = browsers[id], let page = page(in: browser, bundleID: id) {
            let base = SharedInbox.Item.from(text: text, url: page.url, pageTitle: page.title)
            return base.map { item in
                var item = item
                item.linkTitle = page.title
                item.text = text
                return item
            }
        }
        return text.flatMap { SharedInbox.Item.from(text: $0, url: nil) }
    }

    // MARK: Mail

    /// Mail's selected message: subject, sender and Message-ID.
    static func mailSelection() -> SharedInbox.Item? {
        let script = """
        tell application "Mail"
            set picked to selection
            if picked is {} then return ""
            set m to item 1 of picked
            return (subject of m) & (ASCII character 30) & (sender of m) & (ASCII character 30) & (message id of m)
        end tell
        """
        guard let result = run(script), !result.isEmpty else { return nil }
        let parts = result.components(separatedBy: "\u{1E}")
        guard parts.count == 3, !parts[2].isEmpty else { return nil }
        return SharedInbox.Item.email(subject: parts[0], sender: parts[1], messageID: parts[2])
    }

    /// A message by its Message-ID, from Mail's selection (a dragged message is selected).
    static func mailMessage(id messageID: String) -> SharedInbox.Item? {
        guard let selected = mailSelection(), selected.url == LinkRecord.mailURL(messageID: messageID) else { return nil }
        return selected
    }

    // MARK: Browsers

    static func page(in browser: Browser, bundleID: String) -> (url: String, title: String?)? {
        let name = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.localizedName ?? "Safari"
        let script = switch browser {
        case .safari:
            "tell application \"\(name)\" to return (URL of front document) & (ASCII character 30) & (name of front document)"
        case .chromium:
            "tell application \"\(name)\" to return (URL of active tab of front window) & (ASCII character 30) & (title of active tab of front window)"
        }
        guard let result = run(script) else { return nil }
        let parts = result.components(separatedBy: "\u{1E}")
        guard let url = parts.first, LinkRecord.isAddress(url) else { return nil }
        return (url, parts.count > 1 ? parts[1] : nil)
    }

    // MARK: Selected text (Accessibility)

    /// Whether Wxnderlist may read other apps' selected text; `prompt` asks macOS to ask.
    static func canReadSelections(prompt: Bool = false) -> Bool {
        let key = "AXTrustedCheckOptionPrompt"  // kAXTrustedCheckOptionPrompt (a C global Swift 6 won't read)
        return AXIsProcessTrustedWithOptions([key: prompt] as CFDictionary)
    }

    static func selectedText(in app: NSRunningApplication) -> String? {
        guard canReadSelections() else { return nil }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXFocusedUIElementAttribute as CFString, &focused) == .success, let focused else { return nil }
        var selected: CFTypeRef?
        // swiftlint:disable:next force_cast
        guard AXUIElementCopyAttributeValue(focused as! AXUIElement, kAXSelectedTextAttribute as CFString, &selected) == .success,
              let text = selected as? String else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : String(trimmed.prefix(5000))
    }

    // MARK: -

    /// Runs an AppleScript; nil if it failed (not allowed, nothing open).
    static func run(_ source: String) -> String? {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        return error == nil ? result?.stringValue : nil
    }
}

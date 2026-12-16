import Foundation
import OSLog
import SafariServices
import WxCore

/// The Safari extension's native side (Mac and iPhone): "settings" says whether
/// to take a snapshot; "capture" writes the page into the shared inbox (with the
/// snapshot as a file beside it), like the share sheet, and tells the app.
/// Every reply says what went wrong when something did (the button shows it),
/// and each step is in the system log (subsystem: the extension's bundle id), never the page's address.
final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
    static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "wxnderlist.safari", category: "capture")

    func beginRequest(with context: NSExtensionContext) {
        let request = context.inputItems.first as? NSExtensionItem
        let message = request?.userInfo?[SFExtensionMessageKey] as? [String: Any] ?? [:]
        let type = message["type"] as? String ?? "?"
        Self.log.info("message: \(type, privacy: .public)")
        let reply: [String: Any]
        switch type {
        case "settings":
            reply = ["snapshot": SharedInbox.snapshotsOn]
        case "capture":
            reply = Self.capture(message["page"] as? [String: Any])
        default:
            Self.log.error("unknown message (keys: \(message.keys.sorted().joined(separator: ","), privacy: .public))")
            reply = ["ok": false, "error": "Wxnderlist didn't understand Safari's message (\(type))."]
        }
        let response = NSExtensionItem()
        response.userInfo = [SFExtensionMessageKey: reply]
        context.completeRequest(returningItems: [response], completionHandler: nil)
    }

    static func capture(_ page: [String: Any]?) -> [String: Any] {
        guard let page else {
            log.error("capture: no page in the message")
            return ["ok": false, "error": "Safari sent no page."]
        }
        guard SharedInbox.directory() != nil else {
            log.error("capture: no app group container for \(SharedInbox.appGroup, privacy: .public)")
            return ["ok": false, "error": "Wxnderlist's shared folder isn't available (app group \(SharedInbox.appGroup)). Open Wxnderlist once."]
        }
        guard SharedInbox.Item.from(page: page) != nil else {
            log.error("capture: nothing to add")
            return ["ok": false, "error": "Nothing to capture on this page."]
        }
        do {
            try SharedInbox.addCapture(page: page, throwing: ())
            SharedInbox.notifyAdded()
            log.info("capture: added")
            return ["ok": true]
        } catch {
            log.error("capture: couldn't save: \(String(describing: error), privacy: .public)")
            return ["ok": false, "error": "Couldn't save it: \(error.localizedDescription)"]
        }
    }
}

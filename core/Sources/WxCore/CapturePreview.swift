import Foundation

/// The quick capture panel's link preview (the Mac's capture keys and Services): what's said
/// under the title for a link that came with a capture. The page's description from what came
/// with it (a browser extension tells it), else from the page as read on this device
/// (`LinkPreviews`); the site line with 🔗 (✉ for an email); a picture only for a web page.
public struct CapturePreview: Equatable, Sendable {
    /// "🔗 example.com" or "✉ Mail".
    public var site: String
    /// What the page says about itself (nil: nothing known yet, or nothing to say).
    public var description: String?
    /// A web page: worth reading for its picture and description. An email isn't.
    public var fetches: Bool

    /// Nil when the capture has no link.
    public init?(_ item: SharedInbox.Item, preview: LinkPreview? = nil) {
        guard let url = item.link else { return nil }
        let link = LinkRecord(id: "", revision: 0, taskID: "", listID: "", url: url, title: item.linkTitle, siteName: item.siteName, position: "a0", createdByID: nil)
        // The site by its host (www. off), as the link previews elsewhere name it.
        let host = URL(string: url)?.host.map { $0.lowercased().hasPrefix("www.") ? String($0.dropFirst(4)) : $0 }
        site = link.isEmail ? "✉ " + (item.siteName ?? String(localized: "Mail")) : "🔗 " + (item.siteName ?? host ?? LinkRecord.shortAddress(url))
        fetches = !link.isEmail && ["http", "https"].contains(URL(string: url)?.scheme?.lowercased() ?? "")
        let said = [item.linkDescription, preview?.description].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty }
        description = said.map { String($0.prefix(300)) }
    }
}

import AppKit
import UniformTypeIdentifiers
import WxCore

/// "Wxnderlist" in the Mac's Share menu: the page, link or text becomes a
/// to-do in the list you pick. Like the iPhone's, it only writes a small file
/// into the app group (SharedInbox); the app adds it as soon as it's running.
final class ShareViewController: NSViewController {
    let titleField = NSTextField()
    let listPopup = NSPopUpButton()
    let note = NSTextField(labelWithString: "")
    let lists = SharedInbox.lists()
    var url: String?
    var text: String?
    var pageTitle: String?
    /// What Safari's preprocessing found on the page (Preprocess.js).
    var page: [String: String]?

    /// What was shared: the page with its details when Safari ran the script, else the link and text.
    var captured: SharedInbox.Item? {
        page.flatMap(SharedInbox.Item.from(page:)) ?? SharedInbox.Item.from(text: text, url: url, pageTitle: pageTitle)
    }

    override var nibName: NSNib.Name? { nil }

    override func loadView() {
        let heading = NSTextField(labelWithString: String(localized: "Add to Wxnderlist"))
        heading.font = .boldSystemFont(ofSize: 13)
        titleField.placeholderString = String(localized: "To-do")
        titleField.widthAnchor.constraint(equalToConstant: 320).isActive = true
        for list in lists {
            listPopup.addItem(withTitle: list.title)
            listPopup.lastItem?.representedObject = list.id
        }
        if let last = UserDefaults(suiteName: SharedInbox.appGroup)?.string(forKey: "share.lastList"),
           let index = lists.firstIndex(where: { $0.id == last }) {
            listPopup.selectItem(at: index)
        }
        listPopup.isHidden = lists.isEmpty
        note.textColor = .secondaryLabelColor
        note.font = .systemFont(ofSize: 11)
        note.lineBreakMode = .byTruncatingMiddle
        note.widthAnchor.constraint(lessThanOrEqualToConstant: 320).isActive = true

        let cancel = NSButton(title: String(localized: "Cancel"), target: self, action: #selector(cancel))
        cancel.keyEquivalent = "\u{1b}"
        let add = NSButton(title: String(localized: "Add"), target: self, action: #selector(add))
        add.keyEquivalent = "\r"
        let buttons = NSStackView(views: [NSView(), cancel, add])
        let stack = NSStackView(views: [heading, titleField, listPopup, note, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        buttons.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32).isActive = true
        view = stack
        load()
    }

    func load() {
        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        let group = DispatchGroup()
        for item in items {
            if pageTitle == nil, let t = item.attributedContentText?.string, !t.isEmpty { pageTitle = t }
            for provider in item.attachments ?? [] {
                if provider.hasItemConformingToTypeIdentifier(UTType.propertyList.identifier) {
                    group.enter()
                    provider.loadItem(forTypeIdentifier: UTType.propertyList.identifier) { value, _ in
                        let found = ((value as? NSDictionary)?[NSExtensionJavaScriptPreprocessingResultsKey] as? [String: Any])?.compactMapValues { $0 as? String }
                        DispatchQueue.main.async {
                            if self.page == nil { self.page = found }
                            group.leave()
                        }
                    }
                }
                if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                    group.enter()
                    provider.loadItem(forTypeIdentifier: UTType.url.identifier) { value, _ in
                        let found: String? = (value as? URL)?.absoluteString ?? (value as? Data).flatMap { URL(dataRepresentation: $0, relativeTo: nil)?.absoluteString }
                        DispatchQueue.main.async {
                            if self.url == nil { self.url = found }
                            group.leave()
                        }
                    }
                } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                    group.enter()
                    provider.loadItem(forTypeIdentifier: UTType.plainText.identifier) { value, _ in
                        let found = value as? String
                        DispatchQueue.main.async {
                            if self.text == nil { self.text = found }
                            group.leave()
                        }
                    }
                }
            }
        }
        group.notify(queue: .main) {
            if self.url == nil, let found = self.page?["url"] as? String { self.url = found }
            self.titleField.stringValue = self.captured?.title ?? ""
            self.note.stringValue = self.url ?? ""
        }
    }

    @objc func add() {
        let typed = titleField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var item = captured ?? SharedInbox.Item.from(text: typed, url: nil) else { return cancel() }
        if !typed.isEmpty { item.title = typed }
        if let id = listPopup.selectedItem?.representedObject as? String {
            item.listID = id
            UserDefaults(suiteName: SharedInbox.appGroup)?.set(id, forKey: "share.lastList")
        }
        do {
            try SharedInbox.add(item)
            extensionContext?.completeRequest(returningItems: nil)
        } catch {
            note.stringValue = "Couldn't save it. Open Wxnderlist once, then try again."
        }
    }

    @objc func cancel() {
        extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
    }
}

import Foundation

/// Things shared to Wxnderlist from other apps (the share sheet on iPhone,
/// Services on the Mac) wait here until the app picks them up and adds them
/// as to-dos. The share extension only writes a small file into the app
/// group's container: it needs no network, no sign-in and no database, so it
/// works offline and can't conflict with the app.
public enum SharedInbox {
    /// The app group, from the bundle's `WXAppGroup` (set from `WX_APP_GROUP` in
    /// Signing.xcconfig, so your own bundle IDs carry over), else the project's.
    public static let appGroup: String = {
        if let group = Bundle.main.object(forInfoDictionaryKey: "WXAppGroup") as? String, group.hasPrefix("group.") { return group }
        return "group.com.example.wxnderlist"  // Signing.xcconfig's placeholder: tests, a bare command line build
    }()

    public struct Item: Codable, Sendable, Equatable {
        public var id: String
        public var title: String
        /// A link that came with it: a link on the to-do (or, in a mixed list, a
        /// web page becomes a link item). An email is `message://<Message-ID>`.
        public var url: String?
        /// Longer text that came with it (a selection, say): written on the to-do's page.
        public var text: String?
        /// What the link's page said about itself (from a browser extension or
        /// Mail): its title, description, image and site.
        public var linkTitle: String?
        public var linkDescription: String?
        public var imageURL: String?
        public var siteName: String?
        /// A snapshot of the page (an image file in the shared folder), attached to the to-do.
        public var snapshotPath: String?
        /// The list it should go to (nil: the Inbox). Falls back to the Inbox
        /// if the list is gone by the time the app picks it up.
        public var listID: String?
        public var createdAt: Date
        /// Whose it is: the user signed in when it was captured. Nil when nobody was (or it's
        /// from an older version).
        public var userID: String?

        public init(title: String, url: String? = nil, text: String? = nil, listID: String? = nil, createdAt: Date = Date(),
                    linkTitle: String? = nil, linkDescription: String? = nil, imageURL: String? = nil, siteName: String? = nil, snapshotPath: String? = nil) {
            self.id = UUIDv7.generate()
            self.title = title
            self.url = url
            self.text = text
            self.listID = listID
            self.createdAt = createdAt
            self.linkTitle = linkTitle
            self.linkDescription = linkDescription
            self.imageURL = imageURL
            self.siteName = siteName
            self.snapshotPath = snapshotPath
        }

        /// The link it carries, if it's an address a link can hold.
        public var link: String? { url.flatMap { LinkRecord.isAddress($0) ? $0 : nil } }

        /// What goes on the to-do's page: the text (a link that isn't an address stays in it too).
        public var note: String? {
            let parts = [text, link == nil ? url : nil].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty && $0 != title }
            return parts.isEmpty ? nil : parts.joined(separator: "\n\n")
        }

        /// A page shared from a browser, from what its preprocessing script found
        /// (Preprocess.js: url, title, description, image, site, selection): a to-do
        /// titled by the page with its link (filled in already), the selection on its page.
        public static func from(page: [String: Any]) -> Item? {
            let get = { (key: String) in (page[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty }
            guard let url = get("url"), var item = from(text: get("selection"), url: url, pageTitle: get("title")) else { return nil }
            item.text = get("selection")
            item.linkTitle = get("title")
            item.linkDescription = get("description").map { String($0.prefix(1000)) }
            item.imageURL = get("image").flatMap { LinkRecord.isAddress($0) ? $0 : nil }
            item.siteName = get("site") ?? URL(string: url)?.host.map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 }
            return item
        }

        /// An email: titled by its subject (what you'll do about it is yours to
        /// write), with the message's link. `sender` is Mail's ("Sam <s@example.com>");
        /// no subject: "Email from Sam".
        public static func email(subject: String, sender: String, messageID: String) -> Item {
            let subject = subject.trimmingCharacters(in: .whitespacesAndNewlines)
            var name = sender.trimmingCharacters(in: .whitespacesAndNewlines)
            if let lt = name.firstIndex(of: "<") {
                let before = name[..<lt].trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\"")))
                name = before.isEmpty ? String(name[name.index(after: lt)...]).replacingOccurrences(of: ">", with: "") : before
            }
            let title = !subject.isEmpty ? subject : (name.isEmpty ? String(localized: "Email") : String(localized: "Email from \(name)"))
            return Item(title: String(title.prefix(250)), url: LinkRecord.mailURL(messageID: messageID),
                        linkTitle: subject.isEmpty ? nil : subject, siteName: name.isEmpty ? String(localized: "Mail") : name)
        }

        /// Builds an item from whatever was shared: a title is made from the
        /// page title, the first line of text, or the link's host and path.
        public static func from(text: String?, url: String?, pageTitle: String? = nil) -> Item? {
            let text = text?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            let url = url?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            // The first line, without the link if the link is in it.
            let firstLine = text?.split(whereSeparator: \.isNewline).first.map { line in
                (url.map { line.replacingOccurrences(of: $0, with: "") } ?? String(line)).trimmingCharacters(in: .whitespacesAndNewlines)
            }?.nilIfEmpty
            let fromURL = url.flatMap(URL.init(string:)).map { u in ((u.host ?? "") + u.path).trimmingCharacters(in: CharacterSet(charactersIn: "/")) }
            guard let title = (pageTitle?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? firstLine ?? fromURL)?.prefix(250) else { return nil }
            let extra = text.flatMap { t in url.map { t.replacingOccurrences(of: $0, with: "") } ?? t }?.trimmingCharacters(in: .whitespacesAndNewlines)
            return Item(title: String(title), url: url, text: extra == firstLine && pageTitle == nil ? nil : text)
        }
    }

    /// The folder in the app group (nil when the group isn't available, as
    /// in an unsigned build).
    public static func directory(base: URL? = nil) -> URL? {
        (base ?? SharedInbox.groupContainer(appGroup))?.appendingPathComponent("SharedInbox")
    }

    /// Whether pages captured from Safari's toolbar button keep a snapshot of what
    /// was visible (a file on the to-do). Off unless turned on in the app; kept in
    /// the app group so the extension can read it.
    public static var snapshotsOn: Bool {
        get { UserDefaults(suiteName: appGroup)?.bool(forKey: "capture.snapshot") ?? false }
        set { UserDefaults(suiteName: appGroup)?.set(newValue, forKey: "capture.snapshot") }
    }

    /// A page captured by Safari's toolbar button (its script's findings, and a
    /// snapshot as a `data:` URL when snapshots are on): written into the shared
    /// inbox, the snapshot as a file beside it. False if there's nothing to add.
    @discardableResult
    public static func addCapture(page: [String: Any], base: URL? = nil) -> Bool {
        (try? addCapture(page: page, base: base, throwing: ())) != nil
    }

    /// The same, saying why it couldn't save (the Safari extension shows it).
    public static func addCapture(page: [String: Any], base: URL? = nil, throwing: Void) throws {
        guard var item = Item.from(page: page) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: String(localized: "Nothing to capture on this page.")])
        }
        if let snapshot = page["snapshot"] as? String, snapshot.hasPrefix("data:image/"), let comma = snapshot.firstIndex(of: ","),
           let data = Data(base64Encoded: String(snapshot[snapshot.index(after: comma)...])), data.count < 15_000_000,
           let dir = directory(base: base) {
            let ext = snapshot.hasPrefix("data:image/png") ? "png" : "jpg"
            let name = "\(item.id)-snapshot.\(ext)"
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            if (try? data.write(to: dir.appendingPathComponent(name), options: .atomic)) != nil { item.snapshotPath = name }
        }
        try add(item, base: base)
    }

    /// The system-wide notice that something was captured (the app picks it up at once).
    public static var addedNotification: String { appGroup + ".shared-inbox" }

    /// The app group's folder (nil on Linux: no share sheet or widgets there).
    public static func groupContainer(_ group: String) -> URL? {
        #if canImport(Darwin)
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
        #else
        nil
        #endif
    }

    public static func notifyAdded() {
        #if canImport(Darwin)
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(addedNotification as CFString), nil, nil, true)
        #endif
    }

    /// Calls `handler` (on the main queue) whenever something is captured elsewhere.
    public static func observeAdded(_ handler: @escaping @Sendable () -> Void) {
        #if canImport(Darwin)
        let box = Unmanaged.passRetained(HandlerBox(handler)).toOpaque()
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), box, { _, observer, _, _, _ in
            guard let observer else { return }
            let box = Unmanaged<HandlerBox>.fromOpaque(observer).takeUnretainedValue()
            DispatchQueue.main.async { box.handler() }
        }, addedNotification as CFString, nil, .deliverImmediately)
        #endif
    }

    final class HandlerBox: @unchecked Sendable {
        let handler: @Sendable () -> Void
        init(_ handler: @escaping @Sendable () -> Void) { self.handler = handler }
    }

    private static func ownerFile(base: URL?) -> URL? { directory(base: base)?.deletingLastPathComponent().appendingPathComponent("account-id") }

    /// Who's signed in, for what's captured from here on (`ExtensionFiles`).
    static func setOwner(_ userID: String?, base: URL? = nil) {
        guard let url = ownerFile(base: base) else { return }
        if let userID { try? Data(userID.utf8).write(to: url, options: .atomic) } else { try? FileManager.default.removeItem(at: url) }
    }

    static func owner(base: URL? = nil) -> String? {
        ownerFile(base: base).flatMap { try? Data(contentsOf: $0) }.map { String(decoding: $0, as: UTF8.self) }?.nilIfEmpty
    }

    public static func add(_ item: Item, base: URL? = nil) throws {
        guard let dir = directory(base: base) else { throw CocoaError(.fileNoSuchFile) }
        var item = item
        item.userID = item.userID ?? owner(base: base)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(item).write(to: dir.appendingPathComponent("\(item.id).json"), options: .atomic)
    }

    /// What's waiting for this user, oldest first: theirs, and what was captured when nobody
    /// was signed in. Someone else's waits until they sign in here again.
    public static func pending(for userID: String, base: URL? = nil) -> [Item] {
        pending(base: base).filter { $0.userID == nil || $0.userID == userID }
    }

    /// Everything waiting, whoever it's for, oldest first. Call `remove` once each is added.
    public static func pending(base: URL? = nil) -> [Item] {
        guard let dir = directory(base: base),
              let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return files.filter { $0.pathExtension == "json" }
            .compactMap { try? decoder.decode(Item.self, from: Data(contentsOf: $0)) }
            .sorted { $0.createdAt < $1.createdAt }
    }

    /// The lists the share sheet offers, written by the app (extensions can't
    /// open the database). Inbox first, then the sidebar order.
    public struct ListChoice: Codable, Sendable, Equatable, Identifiable {
        public var id: String
        public var title: String
        public init(id: String, title: String) {
            self.id = id
            self.title = title
        }
    }

    @discardableResult
    public static func saveLists(_ lists: [ListChoice], base: URL? = nil) -> Bool {
        guard let dir = directory(base: base)?.deletingLastPathComponent() else { return false }
        let url = dir.appendingPathComponent("lists.json")
        if let data = try? Data(contentsOf: url), (try? JSONDecoder().decode([ListChoice].self, from: data)) == lists { return false }
        return (try? JSONEncoder().encode(lists).write(to: url, options: .atomic)) != nil
    }

    /// The share sheet's title once the link's page is read: the page's title, unless one was
    /// typed (the title isn't what was captured any more) or the page has none.
    public static func titleAfterPreview(_ title: String, captured: String, previewTitle: String?) -> String {
        guard title == captured, let found = previewTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !found.isEmpty else { return title }
        return found
    }

    public static func lists(base: URL? = nil) -> [ListChoice] {
        guard let url = directory(base: base)?.deletingLastPathComponent().appendingPathComponent("lists.json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([ListChoice].self, from: data)) ?? []
    }

    /// The store's lists as share-sheet choices (Inbox first, then sidebar order).
    public static func choices(_ store: Store) throws -> [ListChoice] {
        let lists = try store.lists()
        let inbox = lists.filter(\.isInbox).map { ListChoice(id: $0.id, title: String(localized: "Inbox")) }
        return inbox + lists.filter { !$0.isInbox }.map { ListChoice(id: $0.id, title: $0.title) }
    }

    public static func remove(_ item: Item, base: URL? = nil) {
        guard let dir = directory(base: base) else { return }
        try? FileManager.default.removeItem(at: dir.appendingPathComponent("\(item.id).json"))
    }
}

extension SyncEngine {
    /// Adds whatever's waiting in the shared inbox to `listID` (or the list each
    /// names): a to-do with its link (an email, a page) and the text on its page.
    /// A web page becomes a link item. Returns the new to-dos;
    /// `describeLinks(of:)` then fills their links in from their pages.
    ///
    /// Each step does nothing when it's done already (the item's id becomes the to-do's), so
    /// an import that was cut short carries on at the next one, and one that finished without
    /// removing the item can't add it twice.
    @discardableResult
    public func importShared(into listID: String, base: URL? = nil) throws -> [TaskRecord] {
        var added: [TaskRecord] = []
        for item in SharedInbox.pending(for: userID, base: base) {
            var task: TaskRecord
            if let started = try store.fetch(TaskRecord.self, id: item.id) {
                task = started
            } else {
                let named = try item.listID.flatMap { try store.fetch(ListRecord.self, id: $0) }
                // Nobody's in particular, for a list that isn't here: it may be another account's.
                if named == nil, item.listID != nil, item.listID != listID, item.userID == nil { continue }
                // Captures arrive like mail: the newest at the top.
                task = try createTask(listID: named?.id ?? listID, title: item.title, id: item.id, atTop: true)
            }
            if let url = item.link {
                let isPage = ["http", "https"].contains(URL(string: url)?.scheme?.lowercased() ?? "")
                if isPage {
                    if task.kind != .link { try edit(TaskRecord.self, task.id) { $0.kind = .link; $0.url = url } }
                    task = try self.task(task.id)
                } else if try store.links(forTask: task.id).isEmpty {
                    try addLink(to: task.id, url: url, title: item.linkTitle, description: item.linkDescription, imageURL: item.imageURL, siteName: item.siteName)
                }
            }
            if let note = item.note, try store.page(forTask: task.id) == nil { _ = try writeAtEndOfPage(taskID: task.id, text: note) }
            if let path = item.snapshotPath, let base = SharedInbox.directory(base: base) {
                let file = base.appendingPathComponent(path)
                if FileManager.default.fileExists(atPath: file.path) {
                    let kept = FileManager.default.temporaryDirectory.appendingPathComponent("wx-snapshot-\(item.id)-\(file.lastPathComponent)")
                    let snapshot: FileRecord
                    if let attached = try store.files(forTask: task.id).first(where: { $0.name == kept.lastPathComponent }) {
                        snapshot = attached
                    } else {
                        try? FileManager.default.removeItem(at: kept)
                        try? FileManager.default.copyItem(at: file, to: kept)
                        snapshot = try attachFile(to: task.id, path: kept.path, contentType: file.pathExtension.lowercased() == "png" ? "image/png" : "image/jpeg")
                        try? FileManager.default.removeItem(at: kept)
                    }
                    if let link = try store.links(forTask: task.id).first, link.snapshotFileID == nil { try edit(LinkRecord.self, link.id) { $0.snapshotFileID = snapshot.id } }
                    try? FileManager.default.removeItem(at: file)
                }
            }
            SharedInbox.remove(item, base: base)
            added.append(task)
        }
        return added
    }

    /// Fills the links on these to-dos in from their pages (read on this device).
    public func describeLinks(of tasks: [TaskRecord]) async {
        for task in tasks {
            for link in (try? store.links(forTask: task.id)) ?? [] where link.title == nil || link.description == nil {
                await describeFromPage(link.id)
            }
        }
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

import Foundation
import GRDB

/// A to-do's page: one Automerge document (`PageDocument`) whose blocks hold
/// the to-do's writing and place its subtasks, files, links and notes. At
/// most one per to-do. The page owns nothing: those rows stay their own, and
/// the page only says where each one goes. See docs/architecture.md
/// (### page) and `PageText` for how it draws.
public struct PageRecord: SyncRecord {
    public static let entityType = EntityType.page
    public static let databaseTableName = "pages"
    public static let editableFields = ["body", "plain_text"]
    public var id: String
    public var revision: Int
    /// When the server made it and last changed it (its clock, ISO 8601; never edited here).
    /// Nil until the server has answered, and on rows saved before v20.
    public var createdAt: String? = nil
    public var updatedAt: String? = nil
    public var taskID: String
    public var listID: String
    public var body: Data
    public var plainText: String
    public var createdByID: String?

    public init(id: String, revision: Int, taskID: String, listID: String, body: Data, plainText: String, createdByID: String?) {
        self.id = id
        self.revision = revision
        self.taskID = taskID
        self.listID = listID
        self.body = body
        self.plainText = plainText
        self.createdByID = createdByID
    }

    enum CodingKeys: String, CodingKey {
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case id, revision, body
        case taskID = "task_id"
        case listID = "list_id"
        case plainText = "plain_text"
        case createdByID = "created_by_id"
    }

    /// The page's blocks, read from its document.
    public var blocks: [PageBlock] { (try? PageDocument(bytes: body).blocks) ?? [] }
}

/// Where editing a page began: the page and its document as they were. A
/// save puts my edits on top of this and merges them into the stored page.
public struct PageBase: Sendable, Equatable {
    public var pageID: String
    public var body: Data

    public init(pageID: String, body: Data) {
        self.pageID = pageID
        self.body = body
    }

    /// The blocks as they were when editing began.
    public var blocks: [PageBlock] { (try? PageDocument(bytes: body).blocks) ?? [] }
}

// MARK: - Store

extension Store {
    static func registerPagesMigration(_ migrator: inout DatabaseMigrator) {
        migrator.registerMigration("v17 pages") { db in
            try db.create(table: "pages") { t in
                t.primaryKey("id", .text)
                t.column("revision", .integer).notNull()
                t.column("task_id", .text).notNull().indexed()
                t.column("list_id", .text).notNull().indexed()
                t.column("body", .blob).notNull()
                t.column("plain_text", .text).notNull()
                t.column("created_by_id", .text)
            }
        }
    }

    /// The to-do's page, if it has one.
    public func page(forTask taskID: String) throws -> PageRecord? {
        try read { db in try Self.page(db, forTask: taskID) }
    }

    /// The start of the to-do's page text (`plain_text`), without its document: what a row draws from.
    /// A row shows one line of it and a mark that's full at 600 characters, so a long page's rest
    /// isn't read (splitting and counting all of a 40,000-character page cost a scrolling row ~1 ms).
    public func pageText(forTask taskID: String, upTo characters: Int = Store.rowPageText) throws -> String? {
        try read { db in
            try String.fetchOne(db, sql: "SELECT substr(plain_text, 1, ?) FROM pages WHERE task_id = ? ORDER BY id LIMIT 1",
                                arguments: [characters, taskID])
        }
    }

    /// How much of a page's text a row reads.
    public static let rowPageText = 2000

    static func page(_ db: Database, forTask taskID: String) throws -> PageRecord? {
        try PageRecord.filter(Column("task_id") == taskID).order(Column("id")).fetchOne(db)
    }

    /// The to-do's subtasks, files and links, as its page draws them.
    public func pageChildren(forTask taskID: String) throws -> PageChildren {
        try read { db in try Self.pageChildren(db, forTask: taskID) }
    }

    static func pageChildren(_ db: Database, forTask taskID: String) throws -> PageChildren {
        PageChildren(
            subtasks: try SubtaskRecord.filter(Column("task_id") == taskID).fetchAll(db),
            files: try FileRecord.filter(Column("task_id") == taskID).fetchAll(db),
            links: try LinkRecord.filter(Column("task_id") == taskID).fetchAll(db))
    }

    /// What the to-do's page draws (no page draws like an empty one).
    public func drawPage(taskID: String) throws -> [PageDrawn] {
        try read { db in
            let blocks = try Self.page(db, forTask: taskID)?.blocks ?? []
            return PageText.draw(blocks, try Self.pageChildren(db, forTask: taskID))
        }
    }

    /// The to-do's page as Markdown (Copy Page as Markdown, `PageText.markdown`); "" when it has nothing to copy.
    public func pageMarkdown(taskID: String) throws -> String {
        try read { db in
            PageText.markdown(try Self.page(db, forTask: taskID)?.blocks ?? [], try Self.pageChildren(db, forTask: taskID))
        }
    }

    /// Writing `text` at the end of the to-do's page, as typing it would turn
    /// out (`PageText.writing`): the edits, and the subtasks and links to make
    /// for the blocks that place them. No page yet: the same edits make one.
    /// The server does the same (`Wx.Pages.write_at_end/3`).
    public func endOfPageWriting(taskID: String, text: String) throws -> PageWriting {
        try read { db in
            let blocks = try Self.page(db, forTask: taskID)?.blocks ?? []
            return PageText.writing(text, atEndOf: blocks, unplaced: try Self.unplaced(db, blocks, taskID: taskID))
        }
    }

    /// The to-do's subtasks, files and links no block on its page places, in the order they're drawn.
    public func unplacedChildren(taskID: String) throws -> [PageChild] {
        try read { db in try Self.unplaced(db, try Self.page(db, forTask: taskID)?.blocks ?? [], taskID: taskID) }
    }

    static func unplaced(_ db: Database, _ blocks: [PageBlock], taskID: String) throws -> [PageChild] {
        PageText.draw(blocks, try Self.pageChildren(db, forTask: taskID)).compactMap { item -> PageChild? in
            guard case .child(let child, nil) = item else { return nil }
            return child
        }
    }
}

// MARK: - Writing

extension SyncEngine {
    /// Edits the to-do's page as it is now. Makes the page, with a new id,
    /// the first time there's something on it (writing that isn't blank, or a
    /// block); edits that leave a to-do without a page with nothing make
    /// nothing. Returns the page, if there is one.
    @discardableResult
    public func editPage(taskID: String, _ edits: [PageEdit]) throws -> PageRecord? {
        _ = try editPageLive(taskID: taskID, from: try pageBase(taskID: taskID), edits)
        return try store.page(forTask: taskID)
    }

    /// Writes `text` at the end of the to-do's page (`wx page write`, the
    /// write_page tool): see `endOfPageWriting`. Returns the page.
    @discardableResult
    public func writeAtEndOfPage(taskID: String, text: String) throws -> PageRecord? {
        let writing = try store.endOfPageWriting(taskID: taskID, text: text)
        try makeRows(writing, taskID: taskID)
        return try editPage(taskID: taskID, writing.edits)
    }

    /// Writes `text` as a paragraph at the top of the to-do's page (the rest of a title that was too
    /// long, `TaskRecord.split`). No page yet: makes one. The server does the same
    /// (`Wx.Pages.write_at_start/3`).
    @discardableResult
    public func writeAtStartOfPage(taskID: String, text: String) throws -> PageRecord? {
        try editPage(taskID: taskID, [.insert(after: nil, block: .text(text))])
    }

    /// Adds a subtask and places it on the to-do's page, at its end (`wx subtask add`, the
    /// add_subtask tool, Tab on a to-do): it shows where a subtask typed there would, not as
    /// a row no block places. The server's add_subtask does the same (`Wx.Pages.place_at_end/2`).
    @discardableResult
    public func addSubtaskOnPage(to taskID: String, title: String, completed: Bool = false) throws -> SubtaskRecord {
        let subtask = try addSubtask(to: taskID, title: title, completed: completed)
        try placeAtEndOfPage(taskID: taskID)
        return subtask
    }

    /// Gives the rows no block on the to-do's page places their blocks, at its end, in the
    /// order they're drawn: nothing moves on the page, and each is placed from then on.
    /// No page yet: makes one.
    public func placeAtEndOfPage(taskID: String) throws {
        let unplaced = try store.unplacedChildren(taskID: taskID)
        guard !unplaced.isEmpty else { return }
        try editPage(taskID: taskID, [.append(unplaced.map { PageBlock.child($0.kind, ref: $0.id) })])
    }

    /// Makes the subtasks and links that writing on a page places (at the
    /// end of the to-do's subtasks and links). Returns the links' ids, to
    /// describe from their pages.
    @discardableResult
    public func makeRows(_ writing: PageWriting, taskID: String) throws -> [String] {
        var links: [String] = []
        for row in writing.rows {
            switch row {
            case .subtask(let id, let title, let completed): try addSubtask(to: taskID, title: title, completed: completed, id: id)
            case .link(let id, let url): links.append(try addLink(to: taskID, url: url, id: id).id)
            }
        }
        return links
    }

    /// The to-do's page as it is now, to start editing from (nil: no page yet).
    public func pageBase(taskID: String) throws -> PageBase? {
        try store.page(forTask: taskID).map { PageBase(pageID: $0.id, body: $0.body) }
    }

    /// Edits the page from `base` (`pageBase` when editing began), so only
    /// what I changed is written: my edits go on the base document, and that
    /// is merged into the stored page, so an edit someone made meanwhile
    /// stays. Nothing is saved when the merge changes nothing. Returns where
    /// the next save of the same editing starts from.
    ///
    /// No page yet: my edits on an empty page make it (if there's something
    /// on it). A page made elsewhere while I wrote: my blocks go at its end.
    @discardableResult
    public func editPage(taskID: String, from base: PageBase?, _ edits: [PageEdit]) throws -> PageBase? {
        try editPageLive(taskID: taskID, from: base, edits).base
    }

    /// Like `editPage(taskID:from:_:)`, and returns the changes it saved (to send live).
    func editPageLive(taskID: String, from base: PageBase?, _ edits: [PageEdit]) throws -> (base: PageBase?, changes: Data) {
        let task = try task(taskID)
        let page = try store.page(forTask: taskID)
        let ours = try base.map { try PageDocument(bytes: $0.body) } ?? PageDocument()
        try ours.apply(edits)

        guard let page else {
            // The first time there's something on it, the page is made (a line made a list item
            // or a heading is something, before its words: "- " on an empty page stays a bullet).
            guard ours.blocks.contains(where: { !$0.isBlank || $0.style != nil }) else { return (nil, Data()) }
            let blocks = ours.blocks
            let made = PageRecord(id: UUIDv7.generate(), revision: 0, taskID: task.id, listID: task.listID, body: ours.save(),
                                  plainText: PageText.plainText(blocks, try store.pageChildren(forTask: taskID)), createdByID: userID)
            try insertNew(made)
            return (PageBase(pageID: made.id, body: made.body), Data())
        }

        let doc = try PageDocument(bytes: page.body)
        let before = doc.blocks
        let heads = doc.heads
        var next: PageBase?
        if let base, base.pageID == page.id {
            try doc.merge(ours)
            next = PageBase(pageID: page.id, body: ours.save())
        } else {
            // Someone else made the page while this one was being written.
            try doc.append(from: ours.blocks)
        }
        let after = doc.blocks
        if after != before {
            let changes = try doc.changes(since: heads)
            let plain = PageText.plainText(after, try store.pageChildren(forTask: taskID))
            try edit(PageRecord.self, page.id) { $0.body = doc.save(); $0.plainText = plain }
            return (next ?? PageBase(pageID: page.id, body: doc.save()), changes)
        }
        return (next ?? PageBase(pageID: page.id, body: page.body), Data())
    }

    /// Deletes a subtask, file, link or note from its page: the row goes,
    /// and so does each block that placed it.
    public func deletePageChild(taskID: String, kind: PageBlock.Kind, id: String) throws {
        switch kind {
        case .subtask: try deleteSubtask(id)
        case .file: try deleteFile(id)
        case .link: try deleteLink(id)
        case .note: try deleteNote(id)
        case .text, .divider: return
        }
        let blocks = try store.page(forTask: taskID)?.blocks ?? []
        let removes = blocks.filter { $0.kind == kind && $0.ref?.lowercased() == id.lowercased() }.map { PageEdit.remove(block: $0.id) }
        if !removes.isEmpty { try editPage(taskID: taskID, removes) }
    }

    /// Deletes the page. Its subtasks, files, links and notes stay (and draw
    /// in their usual order in the detail page).
    public func deletePage(_ pageID: String) throws {
        try deleteEntity(PageRecord.self, pageID)
    }

    /// Merges changes relayed from another open copy into the local page.
    /// Doesn't touch revision or pending state: like wet paint, the walk
    /// confirms it once someone saves. Returns the merged blocks.
    public func mergeLivePageChanges(_ pageID: String, _ changes: Data) throws -> [PageBlock] {
        try store.write { db in
            guard var page = try PageRecord.fetchOne(db, key: pageID) else { throw EngineError.notFound(pageID) }
            let doc = try PageDocument(bytes: page.body)
            try doc.apply(changes: changes)
            page.body = doc.save()
            let blocks = doc.blocks
            page.plainText = PageText.plainText(blocks, try Store.pageChildren(db, forTask: page.taskID))
            try page.update(db)
            return blocks
        }
    }

    /// Sends a new page. If another device made the to-do's page first, the
    /// server answers 409 with that page: store it, and this page's blocks go
    /// at its end (`foldLocalPages`), to be sent as an edit of that one.
    func sendNewPage(_ item: Store.Pending) async throws {
        guard let page = try store.fetch(PageRecord.self, id: item.id) else {
            try store.write { db in try Store.clearPending(db, .page, item.id) }
            return
        }
        let sent = try store.sending(item, try page.json())
        do {
            let reply = try await transport.request("POST", EntityType.page.path, .object(sent.json))
            try applyCreateReply(PageRecord.self, reply, for: item, sent: sent)
        } catch let error as ApiError where error.status == 409 && error.body["current"]?["task_id"]?.stringValue == page.taskID {
            try store.write { db in
                try Self.storeServerObject(db, error.body["current"] ?? .null, keepRevision: false)
                try Self.foldLocalPages(db)
            }
        } catch let error as ApiError where error.isRefusal {
            // Refused: the to-do is gone, no access, or invalid. Undo the local create.
            try store.write { db in
                guard try Self.settle(db, item, sent: sent) else { return }
                _ = try PageRecord.deleteOne(db, key: item.id)
                try Store.clearPending(db, .page, item.id)
            }
        }
    }

    /// Merges a page's 409 reply: the server's document into mine (both
    /// sides' edits survive), with the projection worked out again here.
    static func mergePageConflict(_ db: Database, mine page: PageRecord, theirs: JSONValue) throws {
        var page = page
        let server = try PageRecord.decode(theirs)
        let doc = try PageDocument(bytes: page.body)
        try doc.merge(bytes: server.body)
        page.body = doc.save()
        page.plainText = PageText.plainText(doc.blocks, try Store.pageChildren(db, forTask: page.taskID))
        page.revision = server.revision
        try page.update(db)
        if let json = theirs.objectValue { try Store.setBase(db, .page, page.id, json) }
    }

    /// One page per to-do. If a to-do has the server's page and a page made
    /// here that never reached the server (two devices started its page at
    /// once), this one's blocks go at the end of the server's, sent as an
    /// edit, and this one goes.
    static func foldLocalPages(_ db: Database) throws {
        let taskIDs = try String.fetchAll(db, sql: "SELECT task_id FROM pages GROUP BY task_id HAVING COUNT(*) > 1")
        for taskID in taskIDs {
            let pages = try PageRecord.filter(Column("task_id") == taskID).order(Column("id")).fetchAll(db)
            var local: [PageRecord] = []
            var server: [PageRecord] = []
            for page in pages {
                if try Store.pending(db, .page, page.id)?.kind == .create { local.append(page) } else { server.append(page) }
            }
            guard var target = server.first, !local.isEmpty else { continue }
            let doc = try PageDocument(bytes: target.body)
            let before = doc.blocks
            for page in local {
                try doc.append(from: page.blocks)
                _ = try PageRecord.deleteOne(db, key: page.id)
                try Store.clearPending(db, .page, page.id)
            }
            let after = doc.blocks
            guard after != before else { continue }
            if try Store.pending(db, .page, target.id) == nil, try Store.base(db, .page, target.id) == nil {
                try Store.setBase(db, .page, target.id, try target.json())
            }
            target.body = doc.save()
            target.plainText = PageText.plainText(after, try Store.pageChildren(db, forTask: taskID))
            try target.update(db)
            try Store.markPending(db, .page, target.id, .update)
        }
    }
}

// MARK: - Live editing

/// Live co-editing of one open page.
///
/// Joins `page:<id>`, sends your edits as Automerge changes the moment you
/// make them, and merges other people's changes into the local copy as they
/// arrive. Your edits are also saved the normal way (pending, then a
/// revisioned PUT), so the saved page never depends on this live layer.
/// The page must exist first (`SyncEngine.editPage` makes it).
public actor PageSession {
    public let pageID: String
    let engine: SyncEngine
    let transport: SocketTransport
    var receiveTask: _Concurrency.Task<Void, Never>?
    var onChange: (@Sendable ([PageBlock]) -> Void)?

    public init(engine: SyncEngine, transport: SocketTransport, pageID: String) {
        self.engine = engine
        self.transport = transport
        self.pageID = pageID
    }

    var topic: String { "page:\(pageID)" }

    /// Joins the page's topic. `onChange` gets the page's blocks after each remote edit.
    public func open(onChange: (@Sendable ([PageBlock]) -> Void)? = nil) async throws {
        self.onChange = onChange
        let messages = await transport.subscribe(topic)
        try await transport.join(topic)
        joined = true
        receiveTask = _Concurrency.Task { [weak self] in
            for await message in messages where message.event == "changes" {
                await self?.receive(message.payload)
            }
        }
    }

    var joined = false

    /// Stops listening and leaves the page's topic (so a fresh socket doesn't join it again).
    public func close() async {
        receiveTask?.cancel()
        receiveTask = nil
        guard joined else { return }
        joined = false
        try? await transport.leave(topic)
    }

    /// Edits the page from `base` (see `SyncEngine.editPage(taskID:from:_:)`):
    /// saved locally (and pushed on the next sync), and sent right away to
    /// everyone else with the page open. Returns where the next edit starts from.
    @discardableResult
    public func edit(from base: PageBase?, _ edits: [PageEdit]) async throws -> PageBase? {
        guard let page = try engine.store.fetch(PageRecord.self, id: pageID) else { throw SyncEngine.EngineError.notFound(pageID) }
        let (next, changes) = try await engine.editPageLive(taskID: page.taskID, from: base, edits)
        // The edit is stored and pending, so the next sync sends it anyway: a push that fails
        // (offline, a timeout) mustn't fail the edit, or a caller writing it again doubles it.
        if !changes.isEmpty {
            _ = try? await transport.push(topic, event: "changes", payload: engine.livePayload(changes))
        }
        return next
    }

    /// Edits the page as it is now.
    public func edit(_ edits: [PageEdit]) async throws {
        guard let page = try engine.store.fetch(PageRecord.self, id: pageID) else { throw SyncEngine.EngineError.notFound(pageID) }
        try await edit(from: try await engine.pageBase(taskID: page.taskID), edits)
    }

    func receive(_ payload: JSONValue) async {
        guard let changes = engine.liveChanges(payload),
              let blocks = try? await engine.mergeLivePageChanges(pageID, changes) else { return }
        onChange?(blocks)
    }
}

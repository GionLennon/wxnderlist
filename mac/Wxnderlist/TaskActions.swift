import AppKit
import UniformTypeIdentifiers
import WxCore

extension NSPasteboard.PasteboardType {
    /// Dragged to-dos: their ids, joined by newlines.
    static let wxTasks = NSPasteboard.PasteboardType("wxnderlist.tasks")
    /// A dragged sidebar row (list or folder): its node id.
    static let wxSidebarItem = NSPasteboard.PasteboardType("wxnderlist.sidebar-item")
}

/// What a row's right-click menu acts on. The detail shows only for one selected to-do, and
/// right-clicking never opens it: with it closed (nothing selected, or several) a row outside
/// the selection is acted on alone, ringed, and not selected. A row in the selection: the
/// selection. Another row while the detail is open: that row, selected (the detail switches
/// to it, as a click would).
struct RowMenuTarget: Equatable {
    /// The to-dos the menu's commands act on.
    let ids: [String]
    /// The clicked row becomes the selection.
    let selects: Bool
    /// The row ringed while the menu is open (acted on alone, outside the selection).
    let ring: String?

    /// `clicked`: the to-do under the pointer (nil: not on a to-do).
    static func of(clicked: String?, selection: [String]) -> RowMenuTarget {
        guard let clicked, !selection.contains(clicked) else { return RowMenuTarget(ids: selection, selects: false, ring: nil) }
        let detailOpen = selection.count == 1
        return RowMenuTarget(ids: [clicked], selects: detailOpen, ring: detailOpen ? nil : clicked)
    }

    /// The row menu's last item: "Delete" for one (a to-do, page, link or file: the web's and
    /// the iPhone's word), "Delete 3 To-Dos" or "Delete 3 Items" for several (some not to-dos).
    static func deleteTitle(kinds: [TaskRecord.Kind]) -> String {
        if kinds.count <= 1 { return String(localized: "Delete") }
        return kinds.allSatisfy { $0 == .todo } ? String(localized: "Delete \(kinds.count) To-Dos") : String(localized: "Delete \(kinds.count) Items")
    }
}

/// Everything you can do to the selected to-dos: menu commands, shortcuts,
/// the context menu, drag to reorder and drag onto a list in the sidebar.
/// Commands act on every selected to-do (the row menu's on its target) and register an undo.
extension TaskListViewController: NSMenuItemValidation, NSMenuDelegate {
    var selectedTasks: [TaskRecord] { model.selectedTaskIDs.compactMap(model.task) }

    /// What a command acts on: the row menu's target when it's chosen from that menu
    /// (RowMenuTarget), otherwise (keys, the menu bar) the selection.
    func targetIDs(_ sender: Any?) -> [String] {
        guard let item = sender as? NSMenuItem, let menuTargetIDs, let rowMenu = table.menu else { return model.selectedTaskIDs }
        var root = item.menu
        while let parent = root?.supermenu { root = parent }
        return root === rowMenu ? menuTargetIDs : model.selectedTaskIDs
    }

    func targetTasks(_ sender: Any?) -> [TaskRecord] { targetIDs(sender).compactMap(model.task) }

    // MARK: Commands

    @objc func toggleCompleted(_ sender: Any?) {
        // Only to-dos complete (a page, link or file in the selection is left as it is).
        let tasks = targetTasks(sender).filter { $0.kind == .todo }
        guard !tasks.isEmpty else { return }
        // Complete all unless all already look done (completed, or ticked a moment ago).
        let done = tasks.contains { !TaskRowState(task: $0, pending: model.pendingCompletions).checked }
        if done { Sounds.play(.complete) }
        setCompleted(tasks.map(\.id), done)
    }

    func setCompleted(_ ids: [String], _ done: Bool) {
        if done { model.beginCompleting(ids, pause: Motion.completionPause) } else { model.reopen(ids) }
        model.registerCompletionUndo(ids, done: done, with: undoManager)
    }

    /// To-Do ▸ Show History.
    /// Pages, links and files among the selection become to-dos.
    @objc func turnIntoTodos(_ sender: Any?) {
        let ids = targetTasks(sender).filter { $0.kind != .todo }.map(\.id)
        model.perform { engine in for id in ids { try await engine.setKind(id, .todo) } }
    }

    /// Open to-dos among the selection become pages.
    @objc func turnIntoPages(_ sender: Any?) {
        let ids = openTodos(targetTasks(sender)).map(\.id)
        model.perform { engine in for id in ids { try await engine.setKind(id, .page) } }
    }

    /// The ones that can turn into a page (a completed to-do can't: pages don't complete).
    func openTodos(_ tasks: [TaskRecord]) -> [TaskRecord] {
        tasks.filter { TaskRowState(task: $0, pending: model.pendingCompletions).canTurnIntoPage }
    }

    @objc func showTaskHistory(_ sender: Any?) {
        guard model.selectedTaskIDs.count == 1, let task = model.task(model.selectedTaskIDs[0]) else { return }
        HistoryWindowController.show(model: model, .task(task.id), title: task.title)
    }

    /// To-Do ▸ Edit Title (also Return, or a double-click).
    @objc func editTitle(_ sender: Any?) {
        guard model.selectedTaskIDs.count == 1 else { return }
        NotificationCenter.default.post(name: .editTaskTitle, object: model)
    }

    @objc func toggleStarred(_ sender: Any?) {
        let tasks = targetTasks(sender)
        guard !tasks.isEmpty else { return }
        setStarred(tasks.map(\.id), tasks.contains { !$0.starred })
    }

    func setStarred(_ ids: [String], _ value: Bool) {
        model.changeStars(ids, to: value, undo: undoManager)
    }

    @objc func dueToday(_ sender: Any?) { setDue(Store.localDate(), sender) }
    @objc func dueTomorrow(_ sender: Any?) { setDue(Store.localDate(addingDays: 1), sender) }
    @objc func removeDueDate(_ sender: Any?) { setDue(nil, sender) }

    func setDue(_ due: String?, _ sender: Any?) {
        let before = targetTasks(sender).map { ($0.id, $0.dueDate) }
        guard !before.isEmpty else { return }
        undoManager?.registerUndo(withTarget: self) { target in
            target.model.perform { engine in for (id, old) in before { try await engine.updateTask(id) { $0.dueDate = old } } }
        }
        undoManager?.setActionName(String(localized: "Change Due Date"))
        model.perform { engine in for (id, _) in before { try await engine.updateTask(id) { $0.dueDate = due } } }
    }

    @objc func deleteTasks(_ sender: Any?) {
        let ids = targetIDs(sender)
        guard !ids.isEmpty else { return }
        // The engine remembers deletes; undo brings them back (locally, or from the server once sent).
        undoManager?.registerUndo(withTarget: self) { target in
            target.model.perform { engine in for _ in ids { try await engine.undoDelete() } }
        }
        undoManager?.setActionName(ids.count == 1 ? "Delete To-Do" : "Delete \(ids.count) To-Dos")
        let title = ids.count == 1 ? "Deleted “\(model.task(ids[0])?.title ?? "to-do")”" : "Deleted \(ids.count) to-dos"
        // What's deleted leaves the selection (a right-clicked row outside it leaves it as it is).
        if model.selectedTaskIDs.contains(where: ids.contains) { model.selectedTaskIDs.removeAll(where: ids.contains) }
        model.perform { engine in for id in ids { try await engine.deleteTask(id) } }
        NotificationCenter.default.post(name: .showToast, object: model, userInfo: ["message": title, "undo": true])
    }

    /// Tags in these to-dos, for "Search #tag" in the context menu.
    func tags(of tasks: [TaskRecord]) -> [String] { Array(Set(tasks.flatMap { QuickAdd.hashtags(in: $0.title) })).sorted() }

    @objc func searchTag(_ sender: NSMenuItem) {
        guard let tag = sender.representedObject as? String else { return }
        NotificationCenter.default.post(name: .searchFor, object: model, userInfo: ["query": "#" + tag])
    }

    @objc func moveToList(_ sender: NSMenuItem) {
        guard let listID = sender.representedObject as? String else { return }
        move(targetIDs(sender), to: listID)
    }

    func move(_ ids: [String], to listID: String) {
        let before = ids.compactMap(model.task).map { ($0.id, $0.listID) }.filter { $0.1 != listID }
        guard !before.isEmpty else { return }
        undoManager?.registerUndo(withTarget: self) { target in
            target.model.perform { engine in for (id, old) in before { try await engine.moveTask(id, toList: old) } }
        }
        undoManager?.setActionName(String(localized: "Move"))
        model.perform { engine in for (id, _) in before { try await engine.moveTask(id, toList: listID) } }
    }

    /// ⌘C with to-dos selected copies them as a Markdown task list (`- [ ] title`, `- [x]`
    /// when done), their subtasks indented under them (TaskMarkdown). More than that: export.
    @objc func copy(_ sender: Any?) {
        guard let text = try? model.store.markdown(forTasks: targetTasks(sender)), !text.isEmpty else { return }
        TaskLinks.pasteboard.clearContents()
        TaskLinks.pasteboard.setString(text, forType: .string)
    }

    /// Copy Link: wx://task/<id> for one, "Title — link" lines for several (TaskLinks).
    @objc func copyLink(_ sender: Any?) { TaskLinks.copy(targetTasks(sender), model: model) }

    /// Refresh Link Details: the page read again; its title replaces the item's. A page that
    /// can't be read says so (nothing changes).
    @objc func refreshLinkDetails(_ sender: Any?) {
        guard let item = targetTasks(sender).first(where: \.isWebLink) else { return }
        let engine = model.engine, model = model
        Task { @MainActor in
            guard await engine.refreshLinkItem(item.id) == false else { return }
            NotificationCenter.default.post(name: .showToast, object: model, userInfo: ["message": String(localized: "Couldn't read that page")])
        }
    }

    /// ⌘V pastes lines of text as new to-dos (as typed: a star and tags read, no dates).
    @objc func paste(_ sender: Any?) {
        guard let text = TaskLinks.pasteboard.string(forType: .string) else { return }
        // Without their list marks: what ⌘C copies pastes back as the same titles.
        for line in text.split(whereSeparator: \.isNewline) {
            if let title = TaskMarkdown.title(fromLine: String(line)) { model.addTask(title, dates: .tapped(nil)) }
        }
    }

    /// The open list's link (ListLink): the ⋯ menu, and File ▸ Copy Link to List.
    @objc func copyListLink(_ sender: Any?) {
        guard case .list(let id) = model.selection, let list = model.list(id) else { return }
        TaskLinks.copy(list, model: model)
    }

    @objc func copyListAsText(_ sender: Any?) {
        guard case .list(let id) = model.selection, let text = try? model.store.listAsText(id) else { return }
        TaskLinks.pasteboard.clearContents()
        TaskLinks.pasteboard.setString(text, forType: .string)
    }

    @objc override func selectAll(_ sender: Any?) { table.selectAll(sender) }

    @objc func setSort(_ sender: NSMenuItem) {
        guard case .list(let id) = model.selection, let sort = sender.representedObject as? String else { return }
        model.perform { try await $0.setSort(listID: id, sort) }
    }

    /// The open list is the Inbox (never shared).
    var isInbox: Bool {
        guard case .list(let id) = model.selection else { return false }
        return ((try? model.store.fetch(ListRecord.self, id: id)) ?? nil)?.isInbox == true
    }

    var currentSort: String {
        guard case .list(let id) = model.selection else { return "shared" }
        return ((try? model.store.preference(forList: id)) ?? nil)?.sort ?? "shared"
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        // The row menu's items act on its target; the menu bar's on the selection.
        let selectedTasks = targetTasks(item)
        let hasSelection = !selectedTasks.isEmpty
        switch item.action {
        case #selector(newPage(_:)):
            // Page items live in mixed lists.
            return model.currentMixedList != nil
        case #selector(toggleCompleted(_:)):
            // The same rule the action uses: ticked-but-not-written counts as done. Only to-dos complete.
            let todos = selectedTasks.filter { $0.kind == .todo }
            item.title = !todos.isEmpty && todos.allSatisfy { TaskRowState(task: $0, pending: model.pendingCompletions).checked } ? "Uncomplete" : "Complete"
            return !todos.isEmpty
        case #selector(toggleStarred(_:)):
            item.title = !selectedTasks.isEmpty && selectedTasks.allSatisfy(\.starred) ? "Unstar" : "Star"
            return hasSelection
        case #selector(removeDueDate(_:)):
            return selectedTasks.contains { $0.dueDate != nil }
        case #selector(turnIntoTodos(_:)):
            let count = selectedTasks.filter { $0.kind != .todo }.count
            item.title = count > 1 ? String(localized: "Turn Into To-Dos") : String(localized: "Turn Into To-Do")
            return count > 0
        case #selector(turnIntoPages(_:)):
            let count = openTodos(selectedTasks).count
            item.title = count > 1 ? String(localized: "Turn Into Pages") : String(localized: "Turn Into Page")
            return count > 0
        case #selector(copyLink(_:)):
            return hasSelection
        case #selector(refreshLinkDetails(_:)):
            return selectedTasks.count == 1 && selectedTasks[0].isWebLink
        case #selector(dueToday(_:)), #selector(dueTomorrow(_:)), #selector(deleteTasks(_:)),
             #selector(copy(_:)), #selector(moveToList(_:)):
            return hasSelection
        case #selector(paste(_:)):
            return model.listForNewTasks != nil && TaskLinks.pasteboard.string(forType: .string) != nil
        case #selector(toggleShowCompleted(_:)):
            item.title = showCompleted ? "Hide Completed To-Dos" : "Show Completed To-Dos"
            return true
        case #selector(setSort(_:)):
            // The Inbox can't be shared: one manual order ("Manual Order"), no "My Own Order".
            let value = item.representedObject as? String
            let inInbox = isInbox
            switch value {
            case "shared":
                item.title = inInbox ? String(localized: "Manual Order") : String(localized: "Shared Order")
                item.state = currentSort == "shared" || (inInbox && currentSort == "manual") ? .on : .off
            case "manual":
                item.isHidden = inInbox
                item.state = currentSort == "manual" ? .on : .off
            default:
                item.state = value == currentSort ? .on : .off
            }
            if case .list = model.selection { return true }
            return false
        case #selector(copyListAsText(_:)), #selector(copyListLink(_:)):
            if case .list = model.selection { return true }
            return false
        default:
            return true
        }
    }

    // MARK: Context menu

    /// Right-click ▸ Assign To ▸ a person (no one: Unassign), for every to-do the menu acts on.
    @objc func assignSelected(_ sender: NSMenuItem) {
        let assignee = sender.representedObject as? String
        for id in targetIDs(sender) {
            model.perform { try await $0.updateTask(id) { $0.assigneeID = assignee } }
        }
    }

    func buildContextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        return menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) { prepareRowMenu(menu, clickedRow: table.clickedRow) }

    /// The menu has closed; its chosen command comes after this, so the target stays (until it opens again).
    func menuDidClose(_ menu: NSMenu) { menuRingID = nil }

    /// Rings the row the open menu acts on alone (or none).
    func ringMenuTarget() {
        table.enumerateAvailableRowViews { view, row in
            guard let view = view as? TaskRowView, rows.indices.contains(row), case .task(let t) = rows[row] else { return }
            view.menuTarget = t.id == menuRingID
        }
    }

    /// The row menu for a right-click on `clickedRow` (-1: not on a row): see RowMenuTarget.
    func prepareRowMenu(_ menu: NSMenu, clickedRow row: Int) {
        menu.removeAllItems()
        let clicked: String? = if rows.indices.contains(row), case .task(let t) = rows[row] { t.id } else { nil }
        let target = RowMenuTarget.of(clicked: clicked, selection: model.selectedTaskIDs)
        if target.selects { table.selectRowIndexes([row], byExtendingSelection: false) }
        menuTargetIDs = target.ids
        menuRingID = target.ring
        let selectedTasks = target.ids.compactMap(model.task)
        guard !selectedTasks.isEmpty else { return }
        // A page, link or file can become a to-do (the detail's ⋯ has the same).
        let notTodos = selectedTasks.filter { $0.kind != .todo }
        if !notTodos.isEmpty {
            menu.addItem(withTitle: notTodos.count == 1 ? String(localized: "Turn Into To-Do") : String(localized: "Turn Into To-Dos"), action: #selector(turnIntoTodos(_:)), keyEquivalent: "").target = self
            menu.addItem(.separator())
        }
        // Only to-dos complete: no Complete when none of the selection is one.
        let completable = selectedTasks.contains { $0.kind == .todo }
        for (title, action) in (completable ? [("Complete", #selector(toggleCompleted(_:)))] : []) + [("Star", #selector(toggleStarred(_:)))] {
            menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
        }
        let open = openTodos(selectedTasks)
        if !open.isEmpty {
            menu.addItem(withTitle: open.count == 1 ? String(localized: "Turn Into Page") : String(localized: "Turn Into Pages"), action: #selector(turnIntoPages(_:)), keyEquivalent: "").target = self
        }
        menu.addItem(.separator())
        let dated = selectedTasks.contains { $0.dueDate != nil }
        for (title, action) in [("Due Today", #selector(dueToday(_:))), ("Due Tomorrow", #selector(dueTomorrow(_:)))] + (dated ? [("Remove Due Date", #selector(removeDueDate(_:)))] : []) {
            menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
        }
        // Assign To (when they're all in one list: its people are the choices).
        let people = NSMenu()
        if fillAssign(people, for: selectedTasks) {
            let assign = NSMenuItem(title: String(localized: "Assign To"), action: nil, keyEquivalent: "")
            assign.submenu = people
            menu.addItem(assign)
        }
        menu.addItem(.separator())
        let move = NSMenuItem(title: String(localized: "Move to List"), action: nil, keyEquivalent: "")
        let lists = NSMenu()
        fillMove(lists)
        move.submenu = lists
        menu.addItem(move)
        menu.addItem(withTitle: String(localized: "Copy"), action: #selector(copy(_:)), keyEquivalent: "").target = self
        menu.addItem(withTitle: String(localized: "Copy Link"), action: #selector(copyLink(_:)), keyEquivalent: "").target = self
        // A web link item: read its page again (its title, picture and description).
        if selectedTasks.count == 1, selectedTasks[0].isWebLink {
            menu.addItem(withTitle: String(localized: "Refresh Link Details"), action: #selector(refreshLinkDetails(_:)), keyEquivalent: "").target = self
        }
        fillTags(menu, for: selectedTasks)
        menu.addItem(.separator())
        menu.addItem(withTitle: RowMenuTarget.deleteTitle(kinds: selectedTasks.map(\.kind)), action: #selector(deleteTasks(_:)), keyEquivalent: "").target = self
    }

    // The row menu's Assign To, Move to List and Search #tag; the menu bar's To-Do menu fills its
    // own from these, for the selection (SelectionSubmenus).

    /// The people of the list these to-dos are all in (false, nothing added: they're in several).
    @discardableResult
    func fillAssign(_ people: NSMenu, for tasks: [TaskRecord]) -> Bool {
        guard let listID = tasks.first?.listID, tasks.allSatisfy({ $0.listID == listID }) else { return false }
        for person in TaskDetailViewController.assignable(inList: listID, model: model) {
            let item = people.addItem(withTitle: person.name, action: #selector(assignSelected(_:)), keyEquivalent: "")
            item.attributedTitle = person.member.owner == nil ? nil : person.member.attributed(font: .menuFont(ofSize: 0), color: .labelColor, ownerColor: .secondaryLabelColor)
            item.representedObject = person.id
            item.target = self
            item.state = tasks.allSatisfy({ $0.assigneeID == person.id }) ? .on : .off
        }
        if tasks.contains(where: { $0.assigneeID != nil }) {
            people.addItem(.separator())
            people.addItem(withTitle: String(localized: "Unassign"), action: #selector(assignSelected(_:)), keyEquivalent: "").target = self
        }
        return true
    }

    func fillMove(_ lists: NSMenu) {
        for list in (try? model.store.lists()) ?? [] {
            let item = lists.addItem(withTitle: list.isInbox ? "Inbox" : list.title, action: #selector(moveToList(_:)), keyEquivalent: "")
            item.representedObject = list.id
            item.target = self
        }
    }

    func fillTags(_ menu: NSMenu, for tasks: [TaskRecord]) {
        for tag in tags(of: tasks) {
            let item = menu.addItem(withTitle: "Search #\(tag)", action: #selector(searchTag(_:)), keyEquivalent: "")
            item.representedObject = tag
            item.target = self
        }
    }

    // MARK: Drag and drop

    /// Files dropped or picked (the add field.s + menu): in a mixed list each
    /// becomes a file item; in a to-do list, a to-do titled by the file with it attached.
    @discardableResult
    func addFiles(_ files: [URL]) -> Bool {
        guard !files.isEmpty, let listID = model.listForNewTasks else { return false }
        let mixed = model.currentMixedList != nil
        for file in files.prefix(50) {
            let path = file.path, type = UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            let title = file.deletingPathExtension().lastPathComponent
            model.perform { engine in
                if mixed {
                    _ = try await engine.addFileItem(toList: listID, path: path, contentType: type)
                } else {
                    let todo = try await engine.createTask(listID: listID, title: title)
                    _ = try await engine.attachFile(to: todo.id, path: path, contentType: type)
                }
            }
        }
        Sounds.play(.add)
        return true
    }

    /// + ▸ Choose File…: pick files to add.
    @objc func pickFilesToAdd(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.beginSheetModal(for: view.window ?? NSApp.mainWindow ?? NSWindow()) { [weak self] response in
            if response == .OK { self?.addFiles(panel.urls) }
        }
    }

    /// Links become to-dos titled by the page (the link on its page); text adds
    /// one to-do per line.
    func addDropped(_ pasteboard: NSPasteboard) -> Bool {
        let files = (pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        if !files.isEmpty { return addFiles(files) }
        let all = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: false]) as? [URL] ?? []
        let messages = all.filter { $0.scheme == "message" }
        let urls = all.filter { $0.scheme?.hasPrefix("http") == true }
        if !messages.isEmpty {
            guard let listID = model.listForNewTasks else { return false }
            for url in messages {
                var item = MailDrop.item(for: url) ?? SharedInbox.Item(title: "Email", url: url.absoluteString, linkTitle: nil, siteName: "Mail")
                item.listID = listID
                ServicesProvider.add(item, model: model)
            }
            return true
        }
        if !urls.isEmpty {
            guard let listID = model.listForNewTasks else { return false }
            let base = FileManager.default.temporaryDirectory.appendingPathComponent("wx-drop-\(UUID().uuidString)")
            for url in urls {
                if var item = SharedInbox.Item.from(text: pasteboard.string(forType: .string).flatMap { $0 == url.absoluteString ? nil : $0 }, url: url.absoluteString) {
                    item.listID = listID
                    try? SharedInbox.add(item, base: base)
                }
            }
            model.perform { engine in
                defer { try? FileManager.default.removeItem(at: base) }
                let added = try await engine.importShared(into: listID, base: base)
                await engine.describeLinks(of: added)
            }
            Sounds.play(.add)
            return true
        }
        guard let text = pasteboard.string(forType: .string) else { return false }
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard !lines.isEmpty else { return false }
        for line in lines.prefix(200) { model.addTask(line, dates: .tapped(nil)) }
        Sounds.play(.add)
        return true
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        // The rows can change under a drag that's starting (a sync, a new list): a row that's gone drags nothing.
        guard rows.indices.contains(row), case .task(let t) = rows[row] else { return nil }
        let item = NSPasteboardItem()
        item.setString(t.id, forType: .wxTasks)
        item.setString(t.title, forType: .string)
        dragSections[t.id] = t.section
        // Its picture now, while the row's still drawn: by the time the drag begins, nothing is left
        // to take a picture of. (On macOS 27.2 the table has already hidden the row here: see dragImage.)
        if let rowView = tableView.rowView(atRow: row, makeIfNecessary: false), let image = Self.dragImage(of: rowView) {
            dragPictures[t.id] = (rowView.frame, image)
        }
        return item
    }

    /// A row's drag picture and where it starts: the one taken as the drag started, or else the row now.
    func dragPicture(row: Int) -> (frame: NSRect, image: NSImage)? {
        if rows.indices.contains(row), case .task(let t) = rows[row], let taken = dragPictures[t.id] { return taken }
        // No such row (an empty list): asking the table for one would raise.
        guard (0..<table.numberOfRows).contains(row), let rowView = table.rowView(atRow: row, makeIfNecessary: false), let image = Self.dragImage(of: rowView) else { return nil }
        return (rowView.frame, image)
    }

    /// The drag image is the whole row, card and all (by default AppKit draws only
    /// the cell's views, so the title floats without its card).
    func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession, willBeginAt screenPoint: NSPoint, forRowIndexes rowIndexes: IndexSet) {
        draggingBegan()
        if let window = tableView.window {
            dragStart = tableView.convert(window.convertPoint(fromScreen: screenPoint), from: nil)
        }
        let dragged = Array(rowIndexes)
        // Each to-do's row and card, in one frame for the whole drag (DragLook.Morph).
        var rowPictures: [(id: String, title: String, frame: NSRect, image: NSImage)] = []
        for row in dragged {
            guard rows.indices.contains(row), case .task(let t) = rows[row], let picture = dragPicture(row: row) else { continue }
            rowPictures.append((t.id, t.title, picture.frame, picture.image))
        }
        let palette = model.palette
        let width = DragLook.stackWidth(titleWidths: rowPictures.map { DragLook.titleWidth($0.title, palette: palette) })
        let cardSize = NSSize(width: width, height: DragLook.compactHeight)
        let start = dragStart ?? .zero
        dragMorphs = [:]
        for (index, picture) in rowPictures.enumerated() {
            dragMorphs[picture.id] = DragLook.Morph(
                rowFrame: picture.frame, rowImage: picture.image,
                cardFrame: DragLook.compactFrame(index: index, cardSize: cardSize, pointer: start, flipped: tableView.isFlipped),
                cardImage: DragLook.compactPicture(title: picture.title, palette: palette, width: width))
        }
        dragProgress = 0
        dragPlace = .list
        dragSession = session
        dragBeganAt = CACurrentMediaTime()
        session.draggingFormation = .none
        showDragLook(session, moved: .zero)
        startMorph()
    }

    /// While a drag is over the list, the table draws the dragged items again (the gap feedback
    /// asks it to): by default from each row's cell view, and the drag has hidden those rows (the
    /// gap), so only the gap would show. Here
    /// each item gets back the picture taken as the drag started, held where the pointer took it
    /// (back from the sidebar's compact cards, DragLook).
    func tableView(_ tableView: NSTableView, updateDraggingItemsForDrag draggingInfo: NSDraggingInfo) {
        // A drag from this list draws itself (draggingMoved): restyled here, it jumps.
        if draggingFromList, (draggingInfo.draggingSource as AnyObject?) === tableView { return }
        let pictures = dragPictures
        draggingInfo.draggingFormation = .none
        let moved = dragStart.map { start -> CGVector in
            let pointer = tableView.convert(draggingInfo.draggingLocation, from: nil)
            return CGVector(dx: pointer.x - start.x, dy: pointer.y - start.y)
        }
        draggingInfo.enumerateDraggingItems(options: [], for: tableView, classes: [NSPasteboardItem.self], searchOptions: [:]) { item, _, _ in
            Self.restorePicture(of: item, from: pictures, moved: moved)
        }
    }

    /// A dragged item carrying a to-do (`.wxTasks`) whose picture was taken shows that picture
    /// (the whole row, card and all): moved as far as the pointer has since the drag began
    /// (`moved`), or where the item is now. Anything else is left as it is.
    static func restorePicture(of item: NSDraggingItem, from pictures: [String: (frame: NSRect, image: NSImage)], moved: CGVector? = nil) {
        guard let id = (item.item as? NSPasteboardItem)?.string(forType: .wxTasks), let picture = pictures[id] else { return }
        let frame = moved.map { picture.frame.offsetBy(dx: $0.dx, dy: $0.dy) } ?? NSRect(origin: item.draggingFrame.origin, size: picture.frame.size)
        item.setDraggingFrame(frame, contents: picture.image)
    }

    func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        draggingEnded()
    }

    /// The pointer moved (TaskTableView, the drag's source). Clearly over the sidebar, each to-do
    /// morphs into its compact card, stacked under the pointer; clearly back over the list, into
    /// its row again (DragLook). The list owns the look: neither destination restyles it.
    func draggingMoved(_ session: NSDraggingSession, to screenPoint: NSPoint) {
        guard draggingFromList, let window = table.window else { return }
        session.draggingFormation = .none
        let inWindow = window.convertPoint(fromScreen: screenPoint)
        dragPlace = DragLook.nextPlace(dragPlace, pointerX: inWindow.x, sidebarEdge: sidebarEdge())
        // Drawn every move: left alone, AppKit shrinks the items to nothing between the
        // list and the sidebar, where neither takes the drag.
        if let moved = dragMoved(to: inWindow) { showDragLook(session, moved: moved) }
        if dragProgress != (dragPlace == .sidebar ? 1 : 0) { startMorph() }
    }

    /// How far the pointer (window coordinates) is from where the drag was pressed.
    func dragMoved(to inWindow: NSPoint) -> CGVector? {
        dragStart.map { start in
            let pointer = table.convert(inWindow, from: nil)
            return CGVector(dx: pointer.x - start.x, dy: pointer.y - start.y)
        }
    }

    /// Draws the dragged rows frame by frame while they catch up with the pointer or morph.
    func startMorph() {
        guard morphTimer == nil else { return }
        lastMorphTick = CACurrentMediaTime()
        // Common modes: a drag runs the run loop in its event-tracking mode.
        let timer = Timer(timeInterval: 1.0 / 120, target: self, selector: #selector(morphTick), userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
        morphTimer = timer
    }

    /// One frame: progress eases toward the place's look, each item drawn there.
    @objc func morphTick() {
        guard let session = dragSession, let window = table.window,
              let moved = dragMoved(to: window.convertPoint(fromScreen: NSEvent.mouseLocation)) else { stopMorph(); return }
        let now = CACurrentMediaTime()
        dragProgress = DragLook.step(dragProgress, toward: dragPlace, elapsed: now - lastMorphTick)
        lastMorphTick = now
        showDragLook(session, moved: moved)
        if dragProgress == (dragPlace == .sidebar ? 1 : 0), liftLayers.isEmpty { stopMorph() }
    }

    func stopMorph() {
        morphTimer?.invalidate()
        morphTimer = nil
    }

    /// Each dragged to-do drawn at the morph's progress, in its frame for the whole drag. While they
    /// lift, they're drawn in the list's own window and the drag's pictures are empty: AppKit keeps
    /// those at the pointer, and moves them a frame before it draws them again.
    func showDragLook(_ session: NSDraggingSession, moved: CGVector) {
        let morphs = dragMorphs, progress = dragProgress, palette = model.palette
        let elapsed = CACurrentMediaTime() - dragBeganAt
        let lifting = elapsed < DragLook.liftDuration
        session.enumerateDraggingItems(options: [], for: table, classes: [NSPasteboardItem.self], searchOptions: [:]) { item, _, _ in
            guard let id = (item.item as? NSPasteboardItem)?.string(forType: .wxTasks), let morph = morphs[id] else { return }
            item.setDraggingFrame(morph.frame(moved: moved), contents: lifting ? NSImage(size: morph.frame.size) : morph.picture(progress, palette: palette))
        }
        // Both for a moment as the drag's pictures take over, so there's no frame with neither.
        if elapsed < DragLook.liftDuration + 0.03 {
            showLift(moved: DragLook.lifted(moved, elapsed: elapsed))
        } else {
            endLift()
        }
    }

    /// The dragged to-dos on their way from their rows to the pointer, above everything in the window.
    func showLift(moved: CGVector) {
        guard let view = table.window?.contentView, let over = view.layer else { return }
        let scale = view.window?.backingScaleFactor ?? 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (id, morph) in dragMorphs {
            let layer = liftLayers[id] ?? CALayer()
            if layer.superlayer == nil {
                layer.zPosition = 1000
                over.addSublayer(layer)
                liftLayers[id] = layer
            }
            layer.contentsScale = scale
            layer.contents = morph.picture(dragProgress, palette: model.palette).layerContents(forContentsScale: scale)
            layer.frame = view.convertToLayer(view.convert(morph.frame(moved: moved), from: table))
        }
        CATransaction.commit()
    }

    func endLift() {
        liftLayers.values.forEach { $0.removeFromSuperlayer() }
        liftLayers = [:]
    }

    /// The sidebar's right edge in the window's coordinates, or nil when it isn't showing.
    func sidebarEdge() -> CGFloat? {
        guard let content = table.window?.contentView else { return nil }
        func outline(in view: NSView) -> NSOutlineView? {
            if let found = view as? NSOutlineView { return found }
            for sub in view.subviews { if let found = outline(in: sub) { return found } }
            return nil
        }
        guard let sidebar = outline(in: content), !sidebar.isHiddenOrHasHiddenAncestor else { return nil }
        let shown = sidebar.enclosingScrollView ?? sidebar
        guard shown.visibleRect.width > 0 else { return nil }
        return shown.convert(shown.bounds, to: nil).maxX
    }

    /// The list holds its rows still while they're dragged (`draggingFromList`).
    func draggingBegan() {
        draggingFromList = true
    }

    /// However a drag ends: every row shows, then the list draws what the store holds now
    /// (the drop's own reorder, and whatever arrived while the drag was under way). Drawn once
    /// the table has closed its gap, after this: rows moved while it closes leave a gap behind
    /// and push the last row out.
    func draggingEnded() {
        draggingFromList = false
        dragPictures = [:]
        dragSections = [:]
        dragStart = nil
        stopMorph()
        dragSession = nil
        dragMorphs = [:]
        dragPlace = .list
        dragProgress = 0
        endLift()
        landing = true
        showDraggedRows()
        DispatchQueue.main.async { [weak self] in
            self?.reload()
            self?.landing = false
        }
    }

    /// The list hides rows while they're dragged (the gap) and shows them again only if the rows
    /// change: one dropped where it was, on a page or in the sidebar would stay hidden.
    /// However a drag ends, every row shows.
    func showDraggedRows() {
        if !table.hiddenRowIndexes.isEmpty { table.unhideRows(at: table.hiddenRowIndexes, withAnimation: []) }
    }

    /// A picture of a row as it shows (card and all) to drag around. On macOS 27.2 the table hides
    /// a dragged row before it asks for its pasteboard item, and a hidden view caches as nothing:
    /// the picture would be blank. It's drawn as if shown.
    static func dragImage(of rowView: NSView) -> NSImage? {
        guard let rep = rowView.bitmapImageRepForCachingDisplay(in: rowView.bounds) else { return nil }
        let hidden = rowView.isHidden
        rowView.isHidden = false
        rowView.cacheDisplay(in: rowView.bounds, to: rep)
        rowView.isHidden = hidden
        let image = NSImage(size: rowView.bounds.size)
        image.addRepresentation(rep)
        return image
    }

    /// How much of a row's drag picture is drawn (0…1): nothing drawn and the dragged item
    /// vanishes while it's dragged (its own place in the list is left as a gap).
    static func drawnShare(_ image: NSImage) -> Double {
        guard let rep = image.representations.first as? NSBitmapImageRep, rep.pixelsWide > 0, rep.pixelsHigh > 0 else { return 0 }
        var drawn = 0, total = 0
        for y in stride(from: 0, to: rep.pixelsHigh, by: 2) {
            for x in stride(from: 0, to: rep.pixelsWide, by: 2) {
                total += 1
                if (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.05 { drawn += 1 }
            }
        }
        return total == 0 ? 0 : Double(drawn) / Double(total)
    }

    /// Reordering works in a list sorted by the shared order or by hand, not grouped;
    /// alphabetical, newest-first and due-date lists have no order to change.
    var canReorder: Bool {
        // Grouped (Group by), rows sit in sections: a drag would mean moving it to another
        // section (another date, person…), which isn't what a drag in the list does.
        if model.grouping != .ungrouped { return false }
        // Today and Tomorrow are ordered by position: a drag there moves it in its list too.
        if case .smart(let kind) = model.selection { return kind == .today || kind == .tomorrow }
        guard case .list = model.selection else { return false }
        return currentSort == "shared" || currentSort == "manual"
    }

    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation op: NSTableView.DropOperation) -> NSDragOperation {
        // Text or links from another app: dropping adds them as to-dos.
        if info.draggingSource as? NSTableView !== table, model.listForNewTasks != nil,
           info.draggingPasteboard.canReadObject(forClasses: [NSURL.self, NSString.self], options: nil) {
            tableView.setDropRow(-1, dropOperation: .on)
            return .copy
        }
        // Grouped: onto another section, which changes the to-do so it belongs there. The gap opens where it will be.
        if model.grouping != .ungrouped, info.draggingSource as? NSTableView === table {
            let ids = draggedIDs(info)
            let above = op == .above ? row : row + 1
            guard let section = section(dropAt: tableView.convert(info.draggingLocation, from: nil), above: above) else { return [] }
            // Within its own section: it moves there (GroupReorder), where the gap is.
            if reordersWithin(ids, section) {
                tableView.setDropRow(above, dropOperation: .above)
                return .move
            }
            guard let landing = landingRow(ids, in: section) else { return [] }
            tableView.setDropRow(landing, dropOperation: .above)
            return .move
        }
        // Dragging in the list only reorders (an item dropped on another's page links them).
        guard canReorder, info.draggingSource as? NSTableView === table else { return [] }
        let openCount = rows.firstIndex { if case .task(let t) = $0 { t.completed } else { true } } ?? rows.count
        if op == .on { tableView.setDropRow(row, dropOperation: .above) }
        return row <= openCount ? .move : []
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        let ids = info.draggingPasteboard.pasteboardItems?.compactMap { $0.string(forType: .wxTasks) } ?? []
        guard !ids.isEmpty else { return addDropped(info.draggingPasteboard) }
        if model.grouping != .ungrouped {
            // The gap is in the section it was dropped on: within its own, it moves there.
            guard let section = section(dropAt: nil, above: row) else { return false }
            return reordersWithin(ids, section) ? reorder(ids, inSection: section, droppedAbove: row) : move(ids, toSection: section)
        }
        return reorder(ids, droppedAbove: row)
    }

    private func draggedIDs(_ info: NSDraggingInfo) -> [String] {
        info.draggingPasteboard.pasteboardItems?.compactMap { $0.string(forType: .wxTasks) } ?? []
    }

    /// The section a row is in (a heading: its own), or nil outside the sections (completed to-dos).
    func section(ofRow row: Int) -> String? {
        guard rows.indices.contains(row) else { return nil }
        if case .task(let t) = rows[row] { return t.section }
        guard case .header = rows[row], rows.indices.contains(row + 1), case .task(let t) = rows[row + 1] else { return nil }
        return t.section
    }

    /// The section under the pointer; in the gap (no row there), the one the gap is in: the row above it.
    func section(dropAt point: NSPoint?, above row: Int) -> String? {
        if let point, case let under = table.row(at: point), under >= 0 { return section(ofRow: under) }
        return section(ofRow: row - 1)
    }

    /// What dropping these to-dos on a section changes (none: it doesn't take them).
    func changes(_ ids: [String], toSection section: String) -> [(id: String, change: GroupChange)] {
        let dragged = ids.compactMap { id in model.task(id).flatMap { t in dragSections[id].map { (task: t, from: $0) } } }
        return (try? model.store.groupDrop(dragged, on: section, by: model.grouping)) ?? []
    }

    /// The row a drop on a section lands at: where the list's order puts it there (last, when it
    /// moves to another list). Nil when the section doesn't take it.
    func landingRow(_ ids: [String], in section: String) -> Int? {
        guard let first = changes(ids, toSection: section).first else { return nil }
        let rowsIn = rows.indices.filter { if case .task(let t) = rows[$0] { t.section == section } else { false } }
        guard let top = rowsIn.first, let last = rowsIn.last else { return nil }
        if case .list = first.change { return last + 1 }
        let order = Dictionary(model.visibleTasks().open.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        guard let place = order[first.id] else { return top }
        return rowsIn.first { if case .task(let t) = rows[$0] { (order[t.id] ?? 0) > place } else { false } } ?? last + 1
    }

    /// Dragged to-dos dropped on another section of a grouped list.
    @discardableResult
    func move(_ ids: [String], toSection section: String) -> Bool {
        let changes = changes(ids, toSection: section)
        guard !changes.isEmpty else { return false }
        model.perform { try await $0.apply(changes) }
        return true
    }

    /// Dragged to-dos all from this section, in a view where moving within a group is allowed.
    func reordersWithin(_ ids: [String], _ section: String) -> Bool {
        let smart: String? = if case .smart(let kind) = model.selection { kind.rawValue } else { nil }
        return !ids.isEmpty && ids.allSatisfy { dragSections[$0] == section }
            && GroupReorder.allowed(smart: smart, sort: currentSort, grouping: model.grouping)
    }

    /// Dragged to-dos dropped above row `row`, within their section: next to their neighbours there.
    @discardableResult
    func reorder(_ ids: [String], inSection section: String, droppedAbove row: Int) -> Bool {
        let inSection = rows.indices.compactMap { i -> (row: Int, id: String)? in
            if case .task(let t) = rows[i], !t.completed, t.section == section { (i, t.id) } else { nil }
        }
        let above = inSection.filter { $0.row < row }.count
        guard let first = GroupReorder.placement(section: inSection.map(\.id), dragged: ids, above: above) else { return false }
        place(ids, first)
        return true
    }

    /// Dragged items dropped above row `row` of the list (rows.count: at the end).
    @discardableResult
    func reorder(_ ids: [String], droppedAbove row: Int) -> Bool {
        let open = rows.compactMap { if case .task(let t) = $0, !t.completed { t.id } else { nil } }
        // Drop before the first open to-do at or after `row` that isn't being dragged.
        let target = open.dropFirst(min(row, open.count)).first { !ids.contains($0) }
        place(ids, target.map { .before($0) } ?? .bottom)
        return true
    }

    /// The first of these to-dos goes at `first`, each next one after the one before. Today and
    /// Tomorrow order by position across lists; another smart list (grouped by list) moves it in
    /// its list; a list sorted by me, in my own order.
    func place(_ ids: [String], _ first: SyncEngine.Placement) {
        let privately = currentSort == "manual" && { if case .list = model.selection { true } else { false } }()
        let smart: Store.SmartList? = if case .smart(let kind) = model.selection, kind == .today || kind == .tomorrow { kind } else { nil }
        model.perform { engine in
            var previous: String?
            for id in ids {
                let placement: SyncEngine.Placement = previous.map { .after($0) } ?? first
                if let smart { try await engine.reorderInSmartList(id, smart, placement) }
                else if privately { try await engine.reorderTaskPrivately(id, placement) } else { try await engine.reorderTask(id, placement) }
                previous = id
            }
        }
    }
}

extension TaskTableView {
    override func keyDown(with event: NSEvent) {
        guard let controller = delegate as? TaskListViewController else { return super.keyDown(with: event) }
        switch event.keyCode {
        case 51, 117:  // delete, forward delete
            controller.deleteTasks(nil)
        case 36, 76 where event.modifierFlags.contains(.command):  // ⌘↩: complete
            controller.toggleCompleted(nil)
        case 36, 76:  // return, enter: edit the title
            if model?.selectedTaskIDs.count == 1 { NotificationCenter.default.post(name: .editTaskTitle, object: model) }
        case 49:  // space: Quick Look
            controller.quickLookSelected()
        case 53:  // esc: deselect
            model?.selectedTaskIDs = []
        case _ where event.charactersIgnoringModifiers == "s" && event.modifierFlags.intersection([.command, .option, .control]).isEmpty:
            controller.toggleStarredSelected()
        case _ where event.characters == "?":
            HelpPanel.show(.shortcuts)
        default:
            super.keyDown(with: event)
        }
    }
}


extension TaskListViewController {
    /// Space: Quick Look the selected item's files (a file item, or any to-do with attachments).
    func quickLookSelected() {
        guard model.selectedTaskIDs.count == 1, let id = model.selectedTaskIDs.first else { return }
        let files = (try? model.store.files(forTask: id)) ?? []
        if files.isEmpty { return NSSound.beep() }
        QuickLooker.shared.show(files, model: model)
    }

    /// S: star or unstar the selection.
    func toggleStarredSelected() {
        let tasks = model.selectedTaskIDs.compactMap { model.task($0) }
        guard !tasks.isEmpty else { return }
        let value = !tasks.allSatisfy(\.starred)
        let ids = tasks.map(\.id)
        model.changeStars(ids, to: value)
    }
}

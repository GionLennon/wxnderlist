import AppKit
import WxCore

/// What can be shared: a list (not in a shared folder) or a shared folder.
enum ShareTarget {
    case list(ListRecord)
    case folder(SharedFolderRecord)

    var title: String {
        switch self {
        case .list(let l): l.title
        case .folder(let f): f.title
        }
    }

    /// Which list or folder, whatever its current title or revision.
    var id: String {
        switch self {
        case .list(let l): "list:" + l.id
        case .folder(let f): "folder:" + f.id
        }
    }
}

/// The sidebar's context menu and folder commands.
extension SidebarViewController: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        let node = outline.item(atRow: outline.clickedRow) as? SidebarNode
        menuRingID = node?.isHeader == false ? node?.id : nil
        fill(menu, for: node)
    }

    /// The menu has closed: no row is ringed.
    func menuDidClose(_ menu: NSMenu) { menuRingID = nil }

    /// The right-click menu for a sidebar row (nil: the empty space below the rows).
    func fill(_ menu: NSMenu, for node: SidebarNode?) {
        menu.removeAllItems()
        guard let node else {
            menu.addItem(withTitle: String(localized: "New List"), action: #selector(newList(_:)), keyEquivalent: "").target = self
            menu.addItem(withTitle: String(localized: "New Folder"), action: #selector(newFolder(_:)), keyEquivalent: "").target = self
            menu.addItem(withTitle: String(localized: "New Shared Folder"), action: #selector(newSharedFolder(_:)), keyEquivalent: "").target = self
            return
        }
        func add(_ title: String, _ action: Selector) {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = node
        }
        let me = model.me
        switch node.kind {
        case .list(let list):
            let mine = ((try? model.store.memberships(ofList: list.id)) ?? []).first { $0.userID == me }
            let owner = mine?.role == "owner" || isFolderOwner(list.sharedFolderID)
            add(String(localized: "Open in New Window"), #selector(openInNewWindow(_:)))
            menu.addItem(.separator())
            add(String(localized: "Rename…"), #selector(renameItem(_:)))
            add(String(localized: "Duplicate"), #selector(duplicateItem(_:)))
            add(String(localized: "Show History…"), #selector(showListHistory(_:)))
            add(String(localized: "Share…"), #selector(shareItem(_:)))
            menu.addItem(.separator())
            let folders = ((try? model.store.sidebar()) ?? []).compactMap { if case .privateFolder(let f, _) = $0 { f } else { nil } }
            if list.sharedFolderID == nil, !folders.isEmpty {
                let move = NSMenuItem(title: String(localized: "Move to Folder"), action: nil, keyEquivalent: "")
                let sub = NSMenu()
                for f in folders {
                    let item = sub.addItem(withTitle: f.title, action: #selector(placeInFolder(_:)), keyEquivalent: "")
                    item.representedObject = (list.id, f.id as String?)
                    item.target = self
                }
                if mine?.privateFolderID != nil {
                    sub.addItem(.separator())
                    let item = sub.addItem(withTitle: String(localized: "Out of the Folder"), action: #selector(placeInFolder(_:)), keyEquivalent: "")
                    item.representedObject = (list.id, nil as String?)
                    item.target = self
                }
                move.submenu = sub
                menu.addItem(move)
            }
            let shared = ((try? model.store.sidebar()) ?? []).compactMap { if case .sharedFolder(let f, _, _) = $0 { f } else { nil } }
            if owner, !shared.isEmpty || list.sharedFolderID != nil {
                let move = NSMenuItem(title: String(localized: "Move to Shared Folder"), action: nil, keyEquivalent: "")
                let sub = NSMenu()
                for f in shared where f.id != list.sharedFolderID {
                    let item = sub.addItem(withTitle: f.title, action: #selector(moveToSharedFolder(_:)), keyEquivalent: "")
                    item.representedObject = (list.id, f.id as String?)
                    item.target = self
                }
                if list.sharedFolderID != nil {
                    let item = sub.addItem(withTitle: String(localized: "Out of the Shared Folder"), action: #selector(moveToSharedFolder(_:)), keyEquivalent: "")
                    item.representedObject = (list.id, nil as String?)
                    item.target = self
                }
                move.submenu = sub
                menu.addItem(move)
            }
            switch leaving(list) {
            case .delete?: menu.addItem(.separator()); add(String(localized: "Delete List…"), #selector(deleteItem(_:)))
            case .leaveList?: menu.addItem(.separator()); add(String(localized: "Leave List…"), #selector(deleteItem(_:)))
            // In someone's shared folder: the list comes through the folder, so leaving it leaves the folder.
            case .leaveFolder?: menu.addItem(.separator()); add(String(localized: "Leave Folder…"), #selector(deleteItem(_:)))
            case nil: break
            }
        case .privateFolder:
            add(String(localized: "New List in Folder"), #selector(newListInFolder(_:)))
            menu.addItem(.separator())
            add(String(localized: "Rename…"), #selector(renameItem(_:)))
            add(String(localized: "Share Folder…"), #selector(sharePrivateFolder(_:)))
            menu.addItem(.separator())
            add(String(localized: "Delete Folder…"), #selector(deleteItem(_:)))
        case .sharedFolder(let f):
            if canAddList(toSharedFolder: f.id) {
                add(String(localized: "New List in Folder"), #selector(newListInFolder(_:)))
                menu.addItem(.separator())
            }
            add(String(localized: "Rename…"), #selector(renameItem(_:)))
            add(String(localized: "Share…"), #selector(shareItem(_:)))
            menu.addItem(.separator())
            add(isFolderOwner(f.id) ? "Delete Folder…" : "Leave Folder…", #selector(deleteItem(_:)))
        case .invitation(let i):
            // Report or Block… whoever sent it; after blocking it's declined, so it closes if open.
            let model = model
            if let item = ReportDialog.item(TaskListViewController.invitationPrompt(i.membershipID, model: model), model: model, blocked: { model.leaveInvitation(i.membershipID) }) {
                menu.addItem(item)
            }
        case .inbox, .smart, .header, .search:
            break
        }
    }

    /// Adding a list to a shared folder takes write access to it (the server's rule).
    func canAddList(toSharedFolder folderID: String) -> Bool {
        let mine = ((try? model.store.memberships(ofFolder: folderID)) ?? []).first { $0.userID == model.me }
        return Roles.can(mine?.role ?? "", accepted: mine?.isAccepted == true, "write_tasks")
    }

    /// New List in Folder (the folder's menu, or the + on its row): made at once
    /// as "New List" inside the folder, which opens, then named in place.
    @objc func newListInFolder(_ sender: Any?) {
        let node = (sender as? NSMenuItem)?.representedObject as? SidebarNode
            ?? ((sender as? NSView)?.superview as? SidebarCell)?.node
        guard let node, node.isFolder else { return }
        let privateID: String?, sharedID: String?
        switch node.kind {
        case .privateFolder(let f): (privateID, sharedID) = (f.id, nil)
        case .sharedFolder(let f): (privateID, sharedID) = (nil, f.id)
        default: return
        }
        outline.expandItem(node)
        let title = String(localized: "New List")
        model.perform { [weak self, weak model] engine in
            let list = try await engine.createList(title: title, inPrivateFolder: privateID, inSharedFolder: sharedID)
            await MainActor.run {
                model?.selection = .list(list.id)
                self?.renameInPlace(id: "list:\(list.id)")
            }
        }
    }

    func isFolderOwner(_ folderID: String?) -> Bool {
        guard let folderID else { return false }
        return ((try? model.store.memberships(ofFolder: folderID)) ?? []).contains { $0.userID == model.me && $0.role == "owner" }
    }

    /// New Folder: made at once as "New Folder", opened, and named in place.
    @objc func newFolder(_ sender: Any?) {
        let title = String(localized: "New Folder")
        model.perform { [weak self] engine in
            let folder = try await engine.createPrivateFolder(title: title)
            await MainActor.run { self?.renameInPlace(id: "folder:\(folder.id)") }
        }
    }

    @objc func newSharedFolder(_ sender: Any?) {
        guard let title = Prompt.text(String(localized: "New Shared Folder"), message: String(localized: "Everyone you invite to a shared folder can open every list in it."), placeholder: String(localized: "Folder name")) else { return }
        model.perform { _ = try await $0.createSharedFolder(title: title) }
    }

    @objc func showListHistory(_ sender: NSMenuItem) {
        guard let node = sender.representedObject as? SidebarNode, case .list(let l) = node.kind else { return }
        HistoryWindowController.show(model: model, .list(l.id), title: l.title)
    }

    @objc func duplicateItem(_ sender: NSMenuItem) {
        guard let node = sender.representedObject as? SidebarNode, case .list(let l) = node.kind else { return }
        let model = model
        Task {
            do {
                let id = try await model.engine.duplicateList(l.id)
                model.selection = .list(id)
            } catch {
                model.present(error)
            }
        }
    }

    /// Rename: in place, in the sidebar row.
    @objc func renameItem(_ sender: NSMenuItem) {
        guard let node = sender.representedObject as? SidebarNode else { return }
        renameInPlace(id: node.id)
    }

    @objc func deleteItem(_ sender: NSMenuItem) {
        guard let node = sender.representedObject as? SidebarNode else { return }
        let me = model.me
        switch node.kind {
        case .list(let l):
            deleteOrLeave(l)
        case .privateFolder(let f):
            guard Prompt.confirm("Delete the folder “\(f.title)”?", message: String(localized: "Its lists stay; they move back to the top of your sidebar."), button: String(localized: "Delete")) else { return }
            model.perform { try await $0.deletePrivateFolder(f.id) }
        case .sharedFolder(let f):
            if isFolderOwner(f.id) {
                guard Prompt.confirm("Delete “\(f.title)” and every list in it?", message: String(localized: "This deletes the lists for everyone in the folder."), button: String(localized: "Delete")) else { return }
                model.perform { try await $0.deleteSharedFolder(f.id) }
            } else if let mine = ((try? model.store.memberships(ofFolder: f.id)) ?? []).first(where: { $0.userID == me }) {
                guard Prompt.confirm("Leave “\(f.title)”?", message: String(localized: "You lose access to every list in it."), button: String(localized: "Leave")) else { return }
                model.perform { try await $0.removeFolderMembership(mine.id) }
            }
        default:
            break
        }
    }

    /// Delete or Leave a list (Leave the folder, for one that's yours through a shared folder),
    /// asked first: the sidebar's right-click and the list's ⋯ menu both come here.
    func deleteOrLeave(_ l: ListRecord) {
        switch leaving(l) {
        case .delete?:
            guard Prompt.confirm("Delete “\(l.title)”?", message: String(localized: "Its to-dos are deleted for everyone on the list."), button: String(localized: "Delete")) else { return }
            model.perform { try await $0.deleteList(l.id) }
        case .leaveList(let id)?:
            guard Prompt.confirm("Leave “\(l.title)”?", message: String(localized: "You can only come back if someone invites you again."), button: String(localized: "Leave")) else { return }
            model.perform { try await $0.removeMembership(id) }
        case .leaveFolder(let id, let folderID)?:
            let folder = ((try? model.store.sidebar()) ?? []).compactMap { if case .sharedFolder(let f, _, _) = $0, f.id == folderID { f.title } else { nil } }.first ?? ""
            guard Prompt.confirm("Leave the folder “\(folder)”?", message: String(localized: "“\(l.title)” is yours through the shared folder, so you leave the folder and lose access to every list in it."), button: String(localized: "Leave")) else { return }
            model.perform { try await $0.removeFolderMembership(id) }
        case nil:
            break
        }
    }

    /// What this list's Delete or Leave does for me (WxCore ListLeaving: one rule on every client).
    func leaving(_ list: ListRecord) -> ListLeaving? {
        ListLeaving.choice(me: model.me, list: list, listMemberships: (try? model.store.memberships(ofList: list.id)) ?? [],
                           folderMemberships: list.sharedFolderID.flatMap { try? model.store.memberships(ofFolder: $0) } ?? [])
    }

    @objc func placeInFolder(_ sender: NSMenuItem) {
        guard let (listID, folderID) = sender.representedObject as? (String, String?) else { return }
        model.perform { try await $0.placeList(listID, inPrivateFolder: folderID) }
    }

    /// Moving a list into or out of a shared folder changes who can see it, so
    /// ask the server who gains and loses access, and confirm.
    @objc func moveToSharedFolder(_ sender: NSMenuItem) {
        guard let (listID, folderID) = sender.representedObject as? (String, String?) else { return }
        let engine = model.engine, model = model
        Task {
            do {
                guard try await confirmMove(list: listID, toSharedFolder: folderID) else { return }
                try await engine.moveList(listID, toSharedFolder: folderID)
                await model.coordinator.nudge()
            } catch {
                model.present(error)
            }
        }
    }

    /// Asks the server who'd gain and lose access if the list moved into the
    /// shared folder (nil: out of its shared folder), and asks you.
    func confirmMove(list listID: String, toSharedFolder folderID: String?) async throws -> Bool {
        let change = try await model.engine.accessChange(list: listID, toSharedFolder: folderID)
        var lines: [String] = []
        if !change.gains.isEmpty { lines.append("Gains access: " + change.gains.map(\.name).joined(separator: ", ")) }
        if !change.loses.isEmpty { lines.append("Loses access: " + change.loses.map(\.name).joined(separator: ", ")) }
        return Prompt.confirm(String(localized: "Move the list?"), message: lines.isEmpty ? "Nobody's access changes." : lines.joined(separator: "\n"), button: String(localized: "Move"))
    }

    @objc func openInNewWindow(_ sender: NSMenuItem) {
        guard let node = sender.representedObject as? SidebarNode, case .list(let list) = node.kind else { return }
        (NSApp.delegate as? AppDelegate)?.openWindow(showing: .list(list.id))
    }

    @objc func sharePrivateFolder(_ sender: NSMenuItem) {
        guard let node = sender.representedObject as? SidebarNode, case .privateFolder(let f) = node.kind else { return }
        guard Prompt.confirm("Share “\(f.title)”?", message: String(localized: "It becomes a shared folder: people you invite can open every list in it. This can't be undone."), button: String(localized: "Share")) else { return }
        let engine = model.engine, model = model
        Task {
            do {
                let result = try await engine.sharePrivateFolder(f.id)
                await model.coordinator.nudge()
                if !result.skipped.isEmpty {
                    let alert = NSAlert()
                    alert.messageText = String(localized: "Some lists stayed out")
                    alert.informativeText = "\(result.skipped.count) list(s) belong to someone else and weren't moved into the shared folder."
                    alert.runModal()
                }
                SharingWindowController.show(model: model, target: .folder(result.folder))
            } catch {
                model.present(error)
            }
        }
    }

    @objc func shareItem(_ sender: NSMenuItem) {
        guard let node = sender.representedObject as? SidebarNode else { return }
        switch node.kind {
        // A list in a shared folder shows the folder's people, with Open Folder.
        case .list(let l): SharingWindowController.show(model: model, target: .list(l))
        case .sharedFolder(let f): SharingWindowController.show(model: model, target: .folder(f))
        default: break
        }
    }

    /// A sidebar row's people icon, clicked.
    @objc func shareFromMark(_ sender: NSButton) {
        guard let node = (sender.superview as? SidebarCell)?.node else { return }
        switch node.kind {
        case .list(let l): SharingWindowController.show(model: model, target: .list(l))
        case .sharedFolder(let f): SharingWindowController.show(model: model, target: .folder(f))
        default: break
        }
    }

    @objc func shareList(_ sender: Any?) {
        guard case .list(let id) = model.selection, let list = model.list(id), !list.isInbox else { return }
        SharingWindowController.show(model: model, target: .list(list))
    }

}

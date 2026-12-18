import SwiftUI
import WxCore

// MARK: - Folders inside a shared folder, in the sidebar

/// The menu of a folder inside a shared folder, for those who can add lists to it.
struct SharedSubfolderMenu: View {
    @Environment(Session.self) var session
    let sub: SharedSubfolder
    let folder: SharedFolderRecord
    let newList: () -> Void
    let newFolder: () -> Void
    let rename: () -> Void
    let look: () -> Void
    let delete: () -> Void

    var body: some View {
        let subs = folder.subfolders
        Button("New List in Folder", systemImage: "plus", action: newList)
        if subs.fits(1, in: sub.id) { Button("New Folder in Folder", systemImage: "folder.badge.plus", action: newFolder) }
        Divider()
        Button("Rename", action: rename)
        Button("Icon and Color…", systemImage: "paintpalette", action: look)
        let parent = subs.known(sub.parentID)
        let targets = subs.targets(for: sub.id).filter { $0.id != parent }
        if parent != nil || !targets.isEmpty {
            Menu("Move Folder", systemImage: "folder") {
                if parent != nil { Button(folder.title) { session.perform { try await $0.moveSubfolder(sub.id, inside: nil) } } }
                ForEach(targets) { t in Button(subs.path(t.id)) { session.perform { try await $0.moveSubfolder(sub.id, inside: t.id) } } }
            }
        }
        Button("Delete Folder", role: .destructive, action: delete)
    }
}

/// A list of a shared folder: into one of the folders inside it, or right inside the shared folder.
struct MoveToSubfolderMenu: View {
    @Environment(Session.self) var session
    let list: ListRecord

    var body: some View {
        if let id = list.sharedFolderID, let folder = (try? session.store.fetch(SharedFolderRecord.self, id: id)) ?? nil,
           !folder.subfolders.isEmpty, (try? session.store.canFill(sharedFolder: id)) == true {
            let now = folder.subfolders.known(list.subfolderID)
            Menu("Move to Folder") {
                ForEach(folder.subfolders.inOrder().filter { $0.id != now }) { s in
                    Button(folder.subfolders.path(s.id)) { session.perform { try await $0.placeList(list.id, inSubfolder: s.id) } }
                }
                if now != nil { Button("Out of the Folder") { session.perform { try await $0.placeList(list.id, inSubfolder: nil) } } }
            }
        }
    }
}

// MARK: - Sharing a private folder

/// A private folder about to be shared, or to go into a shared folder that's there (`into`), with what goes
/// along and whose access changes, waiting for you to confirm: it can't be undone.
struct FolderShare: Identifiable {
    let id: String
    let title: String
    let message: String
    var into: String?
    var parent: String?

    @MainActor
    static func ask(_ session: Session, folder: PrivateFolderRecord, into: SharedFolderRecord? = nil, parent: String? = nil, then: @escaping @MainActor (FolderShare) -> Void) {
        let engine = session.engine
        Task {
            do {
                let change = try await engine.shareChange(privateFolder: folder.id, into: into?.id)
                then(FolderShare(id: folder.id, title: into.map { String(localized: "Move “\(folder.title)” into “\($0.title)”?") } ?? String(localized: "Share “\(folder.title)”?"),
                                 message: message(change, into: into != nil), into: into?.id, parent: parent))
            } catch {
                session.showToast(Session.describe(error))
            }
        }
    }

    static func message(_ c: SyncEngine.ShareChange, into: Bool) -> String {
        var lines = [into ? String(localized: "Everyone in the shared folder can open every list in it. This can't be undone.")
                          : String(localized: "It becomes a shared folder: people you invite can open every list in it. This can't be undone.")]
        if !c.folders.isEmpty { lines.append(String(localized: "Folders inside that go along: \(c.folders.joined(separator: ", "))")) }
        if !c.lists.isEmpty { lines.append(String(localized: "Lists that go along: \(c.lists.joined(separator: ", "))")) }
        if !c.skipped.isEmpty { lines.append(String(localized: "Lists that stay out because they belong to someone else: \(c.skipped.joined(separator: ", "))")) }
        if !c.gains.isEmpty { lines.append(String(localized: "Gains access: ") + c.gains.map(\.name).joined(separator: ", ")) }
        if !c.loses.isEmpty { lines.append(String(localized: "Loses access: ") + c.loses.map(\.name).joined(separator: ", ")) }
        return lines.joined(separator: "\n\n")
    }
}

/// Confirms a FolderShare, then shares the folder (it needs the server) and opens its members.
struct FolderSharePrompt: ViewModifier {
    @Environment(Session.self) var session
    @Binding var share: FolderShare?

    func body(content: Content) -> some View {
        content.alert(share?.title ?? "", isPresented: Binding(get: { share != nil }, set: { if !$0 { share = nil } }), presenting: share) { s in
            Button(s.into == nil ? "Share" : "Move") {
                session.perform { engine in
                    let (folder, _) = try await engine.sharePrivateFolder(s.id, into: s.into, inside: s.parent)
                    if s.into == nil { await MainActor.run { session.sharing = .folder(folder.id) } }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { s in
            Text(s.message)
        }
    }
}

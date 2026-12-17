import SwiftUI
import WxCore

// MARK: - Moving a list into or out of a shared folder

/// A list moving into a shared folder (or out of one: `folderID` nil), with
/// who gains and loses access, waiting for you to confirm.
struct SharedFolderMove: Identifiable {
    let listID: String
    let folderID: String?
    let message: String
    /// Dragged in the sidebar: where it lands (the folder, and its spot there).
    var drop: (SyncEngine.SidebarHome, SyncEngine.Placement)?
    var id: String { "\(listID)>\(folderID ?? "")" }

    /// Asks the server who'd gain and lose access, then hands back the move to confirm.
    static func ask(_ session: Session, listID: String, folderID: String?, drop: (SyncEngine.SidebarHome, SyncEngine.Placement)? = nil, then: @escaping @MainActor (SharedFolderMove) -> Void) {
        let engine = session.engine
        Task {
            do {
                let change = try await engine.accessChange(list: listID, toSharedFolder: folderID)
                var lines: [String] = []
                if !change.gains.isEmpty { lines.append(String(localized: "Gains access: ") + change.gains.map(\.name).joined(separator: ", ")) }
                if !change.loses.isEmpty { lines.append(String(localized: "Loses access: ") + change.loses.map(\.name).joined(separator: ", ")) }
                then(SharedFolderMove(listID: listID, folderID: folderID, message: lines.isEmpty ? String(localized: "Nobody's access changes.") : lines.joined(separator: "\n"), drop: drop))
            } catch {
                session.showToast(Session.describe(error))
            }
        }
    }
}

/// A list's "Move to Shared Folder" menu (owners of the list, or of its shared
/// folder): each shared folder it isn't in, and out of the one it's in.
struct MoveToSharedFolderMenu: View {
    @Environment(Session.self) var session
    let list: ListRecord
    let ask: (String?) -> Void

    var body: some View {
        let me = session.me
        let ownsList = ((try? session.store.memberships(ofList: list.id)) ?? []).contains { $0.userID == me && $0.role == "owner" }
        let ownsFolder = list.sharedFolderID.map { id in ((try? session.store.memberships(ofFolder: id)) ?? []).contains { $0.userID == me && $0.role == "owner" } } ?? false
        let shared = ((try? session.store.sidebar()) ?? []).compactMap { if case .sharedFolder(let f, _, _) = $0 { f } else { nil } }
        let others = shared.filter { $0.id != list.sharedFolderID }
        if (ownsList || ownsFolder) && !list.isInbox && (!others.isEmpty || list.sharedFolderID != nil) {
            Menu("Move to Shared Folder") {
                ForEach(others, id: \.id) { f in Button(f.title) { ask(f.id) } }
                if list.sharedFolderID != nil { Button("Out of the Shared Folder") { ask(nil) } }
            }
        }
    }
}

/// Confirms a SharedFolderMove, then moves the list (it needs the server).
struct SharedFolderMovePrompt: ViewModifier {
    @Environment(Session.self) var session
    @Binding var move: SharedFolderMove?

    func body(content: Content) -> some View {
        content.alert("Move the list?", isPresented: Binding(get: { move != nil }, set: { if !$0 { move = nil } }), presenting: move) { m in
            Button("Move") {
                let listID = m.listID, folderID = m.folderID
                if let (home, placement) = m.drop {
                    session.perform { try await $0.dropList(listID, in: home, placement) }
                } else {
                    session.perform { try await $0.moveList(listID, toSharedFolder: folderID) }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { m in
            Text(m.message)
        }
    }
}

// MARK: - An invitation to a shared folder

/// A shared folder you're invited to, opened from the sidebar like a list you're
/// invited to: who asked and as what, with Accept and Decline. Either goes back
/// to the lists, where the folder (and its lists) then shows, or doesn't.
struct FolderInvitationView: View {
    @Environment(Session.self) var session
    let membershipID: String

    var body: some View {
        let _ = session.version
        let swatch = session.swatch
        let m = ((try? session.store.myFolderMemberships()) ?? []).first { $0.id == membershipID }
        let title = m.flatMap { ((try? session.store.fetch(SharedFolderRecord.self, id: $0.sharedFolderID)) ?? nil)?.title } ?? String(localized: "A shared folder")
        VStack(spacing: 10) {
            if let m, !m.isAccepted {
                Text("\(session.userName(m.invitedByID)) invited you to this shared folder.")
                    .font(.title3.weight(.semibold)).foregroundStyle(swatch.fgPrimary).multilineTextAlignment(.center)
                Text("You'd see every list in it, as \(m.role).").foregroundStyle(swatch.fgSecondary).multilineTextAlignment(.center)
                HStack(spacing: 12) {
                    Button("Decline") {
                        let id = m.id
                        session.path = []
                        session.perform { try await $0.removeFolderMembership(id) }
                    }
                    .buttonStyle(.bordered)
                    Button("Accept") {
                        let id = m.id
                        session.path = []
                        session.perform { try await $0.acceptFolderInvite(membershipID: id) }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.top, 8)
                if let prompt = session.invitationPrompt(folderMembership: m) {
                    Button(prompt.menuTitle) { session.report(prompt) }
                        .font(.footnote.weight(.medium)).foregroundStyle(swatch.fgSecondary)
                        .buttonStyle(.plain).padding(.top, 4)
                        .accessibilityIdentifier("report-invitation")
                }
            } else {
                Text("This invitation has been answered.").foregroundStyle(swatch.fgSecondary)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(swatch.bgBase)
        .navigationTitle(title)
        .accessibilityIdentifier("folderInvitationNotice")
    }
}

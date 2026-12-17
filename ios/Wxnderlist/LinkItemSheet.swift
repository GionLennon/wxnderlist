import SwiftUI
import WxCore

/// + ▸ Link an Item: a search over the items this to-do can link to (to-dos,
/// pages, links and files), newest first until something's typed, then best
/// match first, each with its list. Tapping one links it and closes the sheet.
/// When the to-do's list is yours alone (your Inbox, or no one else in it and
/// not in a shared folder) it searches every list you can open, this list's
/// items first. In a shared list it searches the list; "Other lists" below the
/// results takes in the rest, and says what the list's other people will see.
/// What's offered is `Store.linkCandidates` (WxCore), the same as the Mac's.
struct LinkItemSheet: View {
    @Environment(Session.self) var session
    @Environment(\.dismiss) var dismiss
    let taskID: String
    /// What's typed in the search field (only while the sheet shows).
    @State private var query = ""
    /// "Other lists" was tapped (only while the sheet shows).
    @State private var otherLists = false
    @FocusState private var focused: Bool

    var body: some View {
        let _ = session.version
        let swatch = session.swatch
        let found = session.linkCandidates(for: taskID, matching: query, otherLists: otherLists)
        NavigationStack {
            List {
                ForEach(found.items, id: \.item.id) { pair in
                    Button { link(pair.item.id) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: TaskRow.kindSymbol(pair.item.kind)).foregroundStyle(swatch.buttons).frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(pair.item.title.isEmpty ? String(localized: "Untitled") : pair.item.title).foregroundStyle(swatch.fgPrimary).lineLimit(2)
                                Text(session.list(pair.item.listID)?.displayName ?? "").font(.caption).foregroundStyle(swatch.fgSecondary)
                            }
                        }
                    }
                    .listRowBackground(swatch.bgRaised)
                    .accessibilityIdentifier("link-item-\(pair.item.title)")
                }
                if found.items.isEmpty {
                    Text(query.trimmingCharacters(in: .whitespaces).isEmpty
                         ? (found.everywhere ? "Nothing else to link" : "Nothing else in this list to link")
                         : "No matching items")
                        .foregroundStyle(swatch.fgSecondary)
                        .listRowBackground(swatch.bgRaised)
                }
                if !found.isPrivate {
                    Section {
                        if !found.everywhere {
                            Button { otherLists = true } label: {
                                Label("Other lists", systemImage: "tray.2").foregroundStyle(swatch.buttons)
                            }
                            .listRowBackground(swatch.bgRaised)
                            .accessibilityIdentifier("link-other-lists")
                        }
                    } footer: {
                        Text(LinkCandidates.otherListsNote).foregroundStyle(swatch.fgSecondary)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: found.everywhere ? "Search your lists" : "Search this list")
            .searchFocused($focused)
            .onSubmit(of: .search) { if let first = found.items.first { link(first.item.id) } }
            .navigationTitle("Link an Item")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onAppear { focused = true }
        }
    }

    func link(_ otherID: String) {
        let id = taskID
        session.perform { _ = try await $0.linkItems(id, otherID) }
        dismiss()
    }
}

extension Session {
    /// What a to-do can be linked to (WxCore's `Store.linkCandidates`): its list's
    /// open items, then other lists' when its list is yours alone or `otherLists`.
    func linkCandidates(for taskID: String, matching query: String, otherLists: Bool = false) -> LinkCandidates {
        (try? store.linkCandidates(for: taskID, matching: query, otherLists: otherLists))
            ?? LinkCandidates(items: [], isPrivate: false, everywhere: false)
    }
}

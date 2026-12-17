import SwiftUI
import WxCore

/// History for a to-do or a list: who did what and when, drawn as the activity
/// is (`ActivityView` given the entries: days, events, cards, Show N more), with
/// a way back from a change's menu (press and hold).
struct HistoryView: View {
    enum Subject { case task(String), list(String) }

    @Environment(Session.self) var session
    let subject: Subject
    @State private var entries: [HistoryEntry] = []
    @State private var message: String?
    @State private var confirmList: HistoryEntry?

    var isList: Bool { if case .list = subject { true } else { false } }

    var body: some View {
        ActivityView(history: .init(entries: entries, isList: isList, restore: restore, restoreList: { confirmList = $0 }))
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let message {
                    Text(message).font(.footnote).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity).padding(.vertical, 10)
                        .background(.bar)
                }
            }
            .navigationTitle("History")
            .task { await load() }
            .refreshable { await load() }
            .overlay { if entries.isEmpty, message == nil { ProgressView() } }
            .confirmationDialog("Restore the list to this moment?", isPresented: Binding(get: { confirmList != nil }, set: { if !$0 { confirmList = nil } }), titleVisibility: .visible) {
                Button("Restore") { if let e = confirmList { restoreList(e) } }
            } message: {
                Text("To-dos added since then are deleted, deleted ones come back, and changes are undone.")
            }
    }

    func load() async {
        do {
            switch subject {
            case .task(let id): entries = try await session.engine.history(task: id)
            case .list(let id): entries = try await session.engine.history(list: id)
            }
            message = entries.isEmpty ? String(localized: "Nothing yet.") : String(localized: "Press and hold a change to go back to it.")
        } catch {
            message = String(localized: "History needs a connection to the server.")
        }
    }

    func restore(_ e: HistoryEntry) {
        Task {
            do { try await session.engine.restore(e) } catch { message = String(localized: "Couldn't restore that (it may have changed meanwhile).") }
            await load()
        }
    }

    func restoreList(_ e: HistoryEntry) {
        guard case .list(let id) = subject else { return }
        Task {
            do { try await session.engine.restoreList(id, to: e.at) } catch { message = String(localized: "Some things couldn't be restored; try again.") }
            await load()
        }
    }
}

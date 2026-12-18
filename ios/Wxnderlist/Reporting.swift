import SwiftUI
import WxCore

/// Report or Block (docs/features.md, Report and block): one sheet, opened from an invitation,
/// a person in the sharing sheet, or someone else's comment. What it says and does is
/// WxCore's `ReportPrompt` (the web's words). Session state (`Session.reporting`) presents it.
/// Where the Report or Block sheet comes from: the app, or a sheet already up (Activity,
/// Share), which has to present it itself.
enum ReportHost: Equatable { case root, activity, sharing }

extension Session {
    /// Opens the Report or Block sheet (nil: nothing to report, e.g. yourself).
    func report(_ prompt: ReportPrompt?, from host: ReportHost = .root) {
        if let prompt { reporting = prompt; reportingHost = host }
    }

    /// After blocking: an invitation from them is declined, so an open one closes.
    func leaveInvitation(_ target: ReportTarget) {
        switch target {
        case .listInvitation(let id):
            if let m = ((try? store.myMemberships()) ?? []).first(where: { $0.id == id }), path.contains(.list(m.listID)) { path = [] }
        case .folderInvitation(let id):
            if path.contains(.folderInvitation(id)) { path = [] }
        default:
            break
        }
    }

    /// The prompt for an unanswered invitation (a list's or a folder's membership).
    func invitationPrompt(listMembership m: MembershipRecord) -> ReportPrompt? { ReportPrompt.listInvitation(m, store: store, me: me) }
    func invitationPrompt(folderMembership m: FolderMembershipRecord) -> ReportPrompt? { ReportPrompt.folderInvitation(m, store: store, me: me) }
}

struct ReportSheet: View {
    @Environment(Session.self) var session
    @Environment(\.dismiss) var dismiss
    let prompt: ReportPrompt
    @State private var note = ""
    @State private var alsoBlock: Bool
    @State private var busy = false
    @State private var confirmBlock = false
    /// After sending: the thanks (and whether they're blocked now), or why it didn't go.
    @State private var done: (title: String, text: String?)?

    init(prompt: ReportPrompt) {
        self.prompt = prompt
        _alsoBlock = State(initialValue: prompt.alsoBlockByDefault)
    }

    var offline: Bool { if case .offline = session.syncIndicator { true } else { false } }

    var body: some View {
        NavigationStack {
            Form {
                if let done {
                    Section {
                        Text(done.title).accessibilityIdentifier("report-done")
                        if let text = done.text { Text(text).foregroundStyle(.secondary) }
                    }
                } else if offline {
                    Section { Text(ReportPrompt.needsConnection).accessibilityIdentifier("report-done") }
                } else {
                    Section {
                        Text(prompt.intro)
                        TextField(ReportPrompt.notePlaceholder, text: $note, axis: .vertical)
                            .lineLimit(3...6)
                            .accessibilityIdentifier("report-note")
                    } footer: {
                        Text(prompt.privacy)
                    }
                    Section {
                        if prompt.blocked {
                            Text(prompt.blockedAlready).foregroundStyle(.secondary)
                        } else {
                            Toggle(prompt.alsoBlockTitle, isOn: $alsoBlock).accessibilityIdentifier("report-also-block")
                        }
                    }
                    Section {
                        Button(ReportPrompt.reportButton) { send(blockOnly: false) }
                            .disabled(busy)
                            .accessibilityIdentifier("report-send")
                        if !prompt.blocked {
                            Button(ReportPrompt.blockButton, role: .destructive) { confirmBlock = true }
                                .disabled(busy)
                                .accessibilityIdentifier("report-block-only")
                        }
                    }
                }
            }
            .navigationTitle(prompt.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if done != nil || offline {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                } else {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                }
            }
            .confirmationDialog(prompt.blockQuestion, isPresented: $confirmBlock, titleVisibility: .visible) {
                Button(ReportPrompt.blockConfirm, role: .destructive) { send(blockOnly: true) }
            } message: {
                Text(ReportPrompt.blockExplanation)
            }
        }
    }

    func send(blockOnly: Bool) {
        busy = true
        let prompt = prompt, note = note, alsoBlock = alsoBlock
        Task {
            done = await session.sendReport(prompt, note: note, alsoBlock: alsoBlock, blockOnly: blockOnly)
            busy = false
        }
    }
}

extension Session {
    /// Sends a report (or with `blockOnly`, just the block): what the sheet ends with, the thanks or why not.
    /// After blocking, an open invitation from them closes (it's declined).
    func sendReport(_ prompt: ReportPrompt, note: String, alsoBlock: Bool, blockOnly: Bool) async -> (title: String, text: String?) {
        let outcome: (title: String, text: String?)
        do {
            let blocked = try await prompt.send(engine, note: note, alsoBlock: alsoBlock, blockOnly: blockOnly)
            if blocked { leaveInvitation(prompt.target) }
            await coordinator.nudge()
            outcome = blockOnly ? (prompt.blockedDone, nil) : (ReportPrompt.thanks, prompt.blockedNote(blocked))
        } catch {
            outcome = (ReportPrompt.failure(error), nil)
        }
        reportOutcome = outcome.title
        return outcome
    }
}

extension View {
    /// Presents the Report or Block sheet when it was opened from `host`.
    func reportSheet(_ session: Session, host: ReportHost) -> some View {
        sheet(isPresented: Binding(get: { session.reporting != nil && session.reportingHost == host }, set: { if !$0 { session.reporting = nil } })) {
            if let prompt = session.reporting { ReportSheet(prompt: prompt).environment(session) }
        }
    }
}

/// Settings ▸ Account ▸ Blocked People: who you've blocked (name and email), each with Unblock.
struct BlockedPeopleView: View {
    @Environment(Session.self) var session

    var body: some View {
        let _ = session.version
        let rows = BlockedPeople.rows(session.store)
        Form {
            Section {
                if rows.isEmpty {
                    Text(BlockedPeople.empty).foregroundStyle(.secondary)
                }
                ForEach(rows) { row in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.name)
                            if let email = row.email { Text(email).font(.footnote).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        Button(BlockedPeople.unblock) { session.unblock(row.id) }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("unblock-\(row.name)")
                    }
                }
            } footer: {
                Text(BlockedPeople.explanation)
            }
        }
        .navigationTitle(BlockedPeople.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension Session {
    /// Unblock (online only: offline it says it needs a connection).
    func unblock(_ blockID: String) {
        guard let block = ((try? store.blocks()) ?? []).first(where: { $0.id == blockID }) else { return }
        let engine = engine
        Task {
            do { try await engine.unblock(block) } catch { showToast(ReportPrompt.failure(error)) }
        }
    }
}

import CoreTransferable
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import WxCore

// MARK: - Settings ▸ Import

/// Lists from another app, or a Wxnderlist backup (the Mac's File ▸ Import…
/// and the web's Settings ▸ Import): pick where it's from, then the file(s).
/// The server reads them; the lists arrive with the sync that follows.
struct ImportSection: View {
    @Environment(Session.self) var session
    @State private var sourceID = "todoist"
    @State private var choosing = false
    @State private var importing = false
    /// What the last import brought in, or why it didn't work.
    @State private var result: String?

    var source: ImportSource { ImportSource.all.first { $0.id == sourceID } ?? ImportSource.all[0] }

    var body: some View {
        Section {
            Picker("From", selection: $sourceID) {
                ForEach(ImportSource.all) { s in Text(s.title).tag(s.id) }
            }
            if importing {
                HStack(spacing: 8) {
                    ProgressView()
                    Text(sourceID == "wxnderlist" ? "Restoring the backup…" : "Importing…").foregroundStyle(.secondary)
                }
            } else {
                Button(source.multiple ? "Choose Files…" : "Choose File…") { choosing = true }
            }
            if let result { Text(result) }
        } header: {
            Heading("Import")
        } footer: {
            Text(ImportSource.explanation)
        }
        .fileImporter(isPresented: $choosing,
                      allowedContentTypes: source.fileExtensions.compactMap { UTType(filenameExtension: $0) },
                      allowsMultipleSelection: source.multiple) { picked in
            switch picked {
            case .success(let urls) where !urls.isEmpty: Task { await run(source, urls) }
            case .success: break
            case .failure(let error): result = String(localized: "That import didn't work: \(Session.describe(error))")
            }
        }
    }

    func run(_ source: ImportSource, _ urls: [URL]) async {
        guard let server = URL(string: session.account.server) else { return }
        importing = true
        result = nil
        defer { importing = false }
        // Files from the picker are outside the app: read them only while allowed.
        let opened = urls.map { $0.startAccessingSecurityScopedResource() }
        defer { for (url, ok) in zip(urls, opened) where ok { url.stopAccessingSecurityScopedResource() } }
        do {
            result = try await session.engine.importFiles(source, urls, server: server, token: session.account.token).summary
        } catch {
            result = String(localized: "That import didn't work: \(Session.describe(error))")
        }
    }
}

// MARK: - Settings ▸ Download a Backup

/// Everything you can see, files included, as a .wxbackup file (the Mac's and
/// the web's Download a Backup). Restore it on any server with Import.
struct BackupSection: View {
    @Environment(Session.self) var session
    @State private var file: BackupFile?
    @State private var downloading = false
    @State private var saving = false

    var body: some View {
        Section {
            Button(downloading ? "Downloading…" : "Download a Backup…") { Task { await download() } }
                .disabled(downloading)
        } footer: {
            Text("A backup has everything, files included. Restore it on any Wxnderlist server (another one, or your own) with Import ▸ Wxnderlist backup.")
        }
        .fileExporter(isPresented: $saving, item: file, contentTypes: [BackupFile.contentType], defaultFilename: file?.url.lastPathComponent) { outcome in
            if case .failure(let error) = outcome { session.showToast(String(localized: "Couldn't save the backup: \(Session.describe(error))")) }
            done()
        } onCancellation: {
            done()
        }
    }

    func download() async {
        guard let server = URL(string: session.account.server) else { return }
        downloading = true
        defer { downloading = false }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(Backup.fileName())
        do {
            let saved = try await Backup.download(server: server, token: session.account.token, to: url)
            if let warning = saved.warning { session.showToast(warning) }
            file = BackupFile(url: url)
            saving = true
        } catch {
            session.showToast(String(localized: "Couldn't download a backup: \(Session.describe(error))"))
        }
    }

    /// The downloaded copy goes once it's saved (or not).
    func done() {
        if let url = file?.url { try? FileManager.default.removeItem(at: url) }
        file = nil
    }
}

/// A downloaded backup on disk (it can be gigabytes, so never in memory).
nonisolated struct BackupFile: Transferable, Sendable {
    let url: URL
    static let contentType = UTType(filenameExtension: Backup.fileExtension, conformingTo: .zip) ?? .zip

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: contentType) { (file: BackupFile) in SentTransferredFile(file.url) }
            .suggestedFileName { $0.url.lastPathComponent }  // without one, saving it crashes the app
    }
}

// MARK: - Settings ▸ Agents

/// Settings ▸ Agents while the Settings sheet is open (`AgentsPaneSession`): a token shown once, the
/// confirmations in place, the disclosures and the errors. `Session` holds it while Settings is up and
/// starts a new one when the sheet closes. No alerts or dialogs. The views and the launch automation
/// (ios-check) act through the same methods.
@Observable @MainActor
final class AgentsPaneModel {
    var session = AgentsPaneSession()
    /// The agent acted on last (automation acts on it).
    var lastAgentID: String?

    /// Add ▸ An agent ▸ Make Agent: one with this name, in these shared folders; its Setup prompt open.
    @discardableResult
    func make(_ name: String, folders: [String] = [], _ app: Session) async -> Agent? {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { session.failed(.add, String(localized: "Give the agent a name.")); return nil }
        do {
            let agent = try await app.engine.createAgent(name: name, assistant: nil).agent
            for folder in folders { try await app.engine.inviteAgent(agent.id, toFolder: folder) }
            await app.coordinator.nudge()
            session.made(agent.id)
            lastAgentID = agent.id
            return agent
        } catch {
            session.failed(.add, String(localized: "Couldn't make it: \(Session.describe(error))"))
            return nil
        }
    }

    func folder(_ agent: Agent, _ folderID: String, on: Bool, _ app: Session) async {
        do {
            if on { try await app.engine.inviteAgent(agent.id, toFolder: folderID) } else { try await app.engine.removeAgent(agent.id, fromFolder: folderID) }
            await app.coordinator.nudge()
            session.succeeded(.folder, agent.id)
        } catch { session.failed(.folder, String(localized: "Couldn't change that: \(Session.describe(error))"), agent.id) }
    }

    func newToken(_ agent: Agent, _ app: Session) async {
        lastAgentID = agent.id
        do {
            session.madeToken(try await app.engine.agentToken(agent.id).token, agent.id)
            session.set(.setup, agent.id, open: true)
        } catch { session.failed(.token, String(localized: "Couldn't make a token: \(Session.describe(error))"), agent.id) }
    }

    func signOut(_ agent: Agent, _ signInID: String, _ app: Session) async {
        do {
            try await app.engine.signOutAgent(agent.id, signIn: signInID)
            session.succeeded(.signIn, agent.id)
        } catch { session.failed(.signIn, String(localized: "Couldn't revoke it: \(Session.describe(error))"), agent.id) }
    }

    /// An app acting as you (or as an agent: `owner` is then the agent's id), disconnected.
    func disconnect(_ connectionID: String, owner: String, _ app: Session) async -> Bool {
        do {
            try await app.engine.disconnectMCP(connectionID)
            session.cancel(owner)
            return true
        } catch {
            session.failed(owner == connectionID ? .app : .signIn, String(localized: "Couldn't disconnect it: \(Session.describe(error))"), owner)
            return false
        }
    }

    func readOnly(_ appID: String, _ app: Session) async {
        do { try await app.engine.removeMCPPermission(.write, from: appID); session.succeeded(.app, appID) }
        catch { session.failed(.app, String(localized: "Couldn't change it: \(Session.describe(error))"), appID) }
    }

    func copyPrompt(_ text: String, _ said: String, _ agentID: String) {
        UIPasteboard.general.string = text
        session.copied(said, agentID)
    }

    /// True when it's gone.
    func delete(_ agent: Agent, _ app: Session) async -> Bool {
        do {
            try await app.engine.deleteAgent(agent.id)
            session.removed(agent.id)
            return true
        } catch {
            session.failed(.delete, String(localized: "Couldn't delete it: \(Session.describe(error))"), agent.id)
            return false
        }
    }
}

/// An app's initial in a circle, or an agent's face: its hexagon in its colour, eyes still (as on the Mac and the web).
struct AgentIcon: View {
    @Environment(Session.self) var session
    let agent: Bool
    let name: String
    var size: CGFloat = 30
    var color: AgentColor = .violet

    var body: some View {
        if agent {
            AgentFaceView(color: color, status: nil, size: size, dark: session.swatch.dark)
        } else {
            Text(String(name.prefix(1)).uppercased()).font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(.secondary)
                .frame(width: size, height: size).background(Color.secondary.opacity(0.15), in: Circle())
        }
    }
}

/// Settings ▸ Agents, as on the Mac and the web: Acting as you (apps signed in as you), Agents (yours),
/// then Add Agent.
struct AgentsView: View {
    @Environment(Session.self) var session
    @Environment(AgentsPaneModel.self) var pane
    @State private var agents: [Agent]?
    @State private var connections: MCPConnections?
    /// The agent just made, to open its page.
    @State private var made: Agent?
    @State private var error: String?

    var body: some View {
        let d = AgentsDirectory(agents: agents, connections: connections)
        List {
            Section(AgentsDirectory.actingAsYou) {
                if d.apps.isEmpty { Text(AgentsDirectory.noApps).foregroundStyle(.secondary) }
                ForEach(d.apps) { app in
                    NavigationLink { AgentAppView(appID: app.id) } label: { row(agent: false, app.name, AgentsDirectory.used(app.lastUsedAt)) }
                }
            }
            Section(AgentsDirectory.agentsTitle) {
                if d.agents.isEmpty { Text(AgentsDirectory.noAgents).foregroundStyle(.secondary) }
                ForEach(d.agents) { a in
                    NavigationLink { AgentView(agentID: a.id) } label: { row(agent: true, a.name, AgentsDirectory.whereLine(a), color: a.color) }
                }
                NavigationLink { AddAgentView(made: $made) } label: { Label(AgentsDirectory.add, systemImage: "plus") }
                    .accessibilityIdentifier("add-agent")
            }
            if let error { Text(error).foregroundStyle(.red) }
        }
        .navigationTitle("Agents")
        // Server data: refetched on each change while shown.
        .task(id: session.version) { await load() }
        // `wx` signed in, an app connected: the server says so.
        .onReceive(NotificationCenter.default.publisher(for: .wxAccountChanged).receive(on: RunLoop.main)) { _ in Task { await load() } }
        .refreshable { await load() }
        .navigationDestination(isPresented: Binding(get: { made != nil }, set: { if !$0 { made = nil } })) {
            if let made { AgentView(agentID: made.id) }
        }
    }

    func row(agent: Bool, _ name: String, _ line: String, color: AgentColor = .violet) -> some View {
        HStack(spacing: 10) {
            AgentIcon(agent: agent, name: name, color: color)
            VStack(alignment: .leading, spacing: 1) {
                Text(name)
                Text(line).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }

    func load() async {
        do {
            agents = try await session.engine.agents(server: session.account.server)
            connections = try? await session.engine.mcpConnections()
            error = nil
        } catch { self.error = String(localized: "Needs a connection to the server.") }
    }
}

/// Add an agent: Acts as you (the address and where to add it) or An agent (a name and its folders).
struct AddAgentView: View {
    @Environment(Session.self) var session
    @Environment(AgentsPaneModel.self) var pane
    @Environment(\.dismiss) var dismiss
    @Binding var made: Agent?
    @State private var name = ""
    @State private var ticked: Set<String> = []
    @State private var address: String?

    var body: some View {
        let kind = pane.session.addKind
        Form {
            Section {
                ForEach(AddAgentKind.allCases, id: \.self) { k in
                    Button { pane.session.pick(k) } label: {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(k.title).font(.headline).foregroundStyle(.primary)
                                Text(k.detail).font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if kind == k { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
                        }
                    }
                    .accessibilityIdentifier("add-\(k.rawValue)")
                }
            }
            if kind == .actsAsYou {
                Section {
                    Text(AddAgentKind.actsAsYouSteps).font(.footnote)
                    if let address {
                        Text(address).font(.footnote.monospaced()).textSelection(.enabled)
                        Button { UIPasteboard.general.string = address; session.showToast("Copied the address") } label: { Label("Copy Address", systemImage: "doc.on.doc") }
                    }
                    ForEach(AddAgentKind.vendors, id: \.url) { v in
                        if let url = URL(string: v.url) {
                            VStack(alignment: .leading, spacing: 2) {
                                Link(v.title, destination: url)
                                Text(v.hint).font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            if kind == .agent {
                Section {
                    TextField("Name (like Claude)", text: $name).accessibilityIdentifier("new-agent-name")
                    ForEach(folders, id: \.id) { f in
                        Toggle(f.title, isOn: Binding(get: { ticked.contains(f.id) }, set: { if $0 { ticked.insert(f.id) } else { ticked.remove(f.id) } }))
                    }
                    if let failed = pane.session.error(.add) { Text(failed).font(.footnote).foregroundStyle(.red).accessibilityIdentifier("agent-add-error") }
                    Button("Make Agent") {
                        Task {
                            if let agent = await pane.make(name, folders: Array(ticked), session) { dismiss(); made = agent }
                        }
                    }
                    .bold()
                }
            }
        }
        .navigationTitle("Add an agent")
        .task { address = try? await session.engine.mcpConnections().url }
    }

    var folders: [(id: String, title: String)] { (try? session.store.foldersForAgents(me: session.me)) ?? [] }
}

/// An app acting as you: when it was used, Read only or Read and write, and Disconnect.
struct AgentAppView: View {
    @Environment(Session.self) var session
    @Environment(AgentsPaneModel.self) var pane
    @Environment(\.dismiss) var dismiss
    let appID: String
    @State private var app: MCPConnections.App?

    var body: some View {
        Form {
            if let app {
                Section {
                    HStack(spacing: 12) {
                        AgentIcon(agent: false, name: app.name, size: 44)
                        VStack(alignment: .leading) {
                            Text(app.name).font(.headline)
                            Text(AgentsDirectory.used(app.lastUsedAt)).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    if app.canWrite {
                        Picker("Access", selection: Binding(get: { true }, set: { write in if !write { Task { await pane.readOnly(app.id, session); await load() } } })) {
                            Text("Read only").tag(false)
                            Text("Read and write").tag(true)
                        }
                        .pickerStyle(.segmented).labelsHidden()
                    } else {
                        Text("Read only")
                        Text("To let it write, connect it again from the app.").font(.footnote).foregroundStyle(.secondary)
                    }
                    if let failed = pane.session.error(.app, app.id) { Text(failed).font(.footnote).foregroundStyle(.red) }
                }
                Section {
                    if pane.session.confirming(app.id) == .disconnect {
                        Text("Disconnect \(app.name)? It stops working until you connect it again.").font(.footnote)
                        Button("Disconnect", role: .destructive) { Task { if await pane.disconnect(app.id, owner: app.id, session) { dismiss() } } }
                        Button("Cancel") { pane.session.cancel(app.id) }
                    } else {
                        Button("Disconnect", role: .destructive) { pane.session.ask(.disconnect, app.id) }
                    }
                }
            }
        }
        .navigationTitle(app?.name ?? "")
        .task(id: session.version) { await load() }
    }

    func load() async { app = AgentsDirectory(agents: nil, connections: try? await session.engine.mcpConnections()).app(appID) }
}

/// One agent: its name, whose work it takes, its shared folders, what's connected as it, its Setup
/// prompt (a token if it can't sign in), and Delete…. All in the page; no alerts or dialogs.
struct AgentView: View {
    @Environment(Session.self) var session
    @Environment(AgentsPaneModel.self) var pane
    @Environment(\.dismiss) var dismiss
    let agentID: String
    @State private var agent: Agent?
    @State private var connections: MCPConnections?
    @State private var name = ""
    @State private var loadError: String?

    var body: some View {
        let shown = pane.session.shown(agentID)
        let confirming = pane.session.confirming(agentID)
        Form {
            if let agent {
                Section {
                    HStack(spacing: 12) {
                        AgentIcon(agent: true, name: agent.name, size: 48, color: agent.color)
                        VStack(alignment: .leading, spacing: 2) {
                            TextField("Name", text: $name).font(.title2.bold()).onSubmit { rename(agent) }.submitLabel(.done)
                            Picker("Takes work from", selection: Binding(get: { agent.pickupFrom }, set: { setPickup(agent, $0) })) {
                                Text("Takes work from you").tag(Agent.PickupFrom.owner)
                                Text("Takes work from anyone in its lists").tag(Agent.PickupFrom.anyone)
                            }
                            .pickerStyle(.menu).labelsHidden().font(.footnote)
                        }
                    }
                    failure(.name)
                    failure(.pickup)
                }
                // Its colour: everyone sharing a list with it sees its hexagon in it. The chosen one has eyes.
                Section("Colour") {
                    HStack(spacing: 4) {
                        ForEach(AgentColor.allCases, id: \.self) { color in
                            let chosen = color == agent.color
                            Button { setColor(agent, color) } label: {
                                AgentFaceView(color: color, status: nil, size: 30, dark: session.swatch.dark, showsEyes: chosen)
                                    .padding(4)
                                    .background(chosen ? Color.secondary.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(color.name)
                            .accessibilityAddTraits(chosen ? [.isSelected] : [])
                            .accessibilityIdentifier("agent-color-\(color.rawValue)")
                            .frame(maxWidth: .infinity)
                        }
                    }
                    failure(.color)
                }
                Section {
                    let fs = (try? session.store.foldersForAgents(me: session.me)) ?? []
                    if fs.isEmpty { Text(AgentsDirectory.nowhere).foregroundStyle(.secondary) }
                    ForEach(fs, id: \.id) { f in
                        Toggle(f.title, isOn: Binding(get: { AgentsDirectory.worksIn(agent, folder: f.id) },
                                                      set: { on in Task { await pane.folder(agent, f.id, on: on, session); await load() } }))
                    }
                    let lists = AgentsDirectory.lists(agent)
                    if !lists.isEmpty { Text("Also on \(lists.joined(separator: ", ")).").font(.footnote).foregroundStyle(.secondary) }
                    failure(.folder)
                } header: { Heading("Folders") }
                Section {
                    let apps = AgentsDirectory(agents: nil, connections: connections).connections(signedInAs: agent.id)
                    if agent.signIns.isEmpty && apps.isEmpty { Text("Nothing yet.").foregroundStyle(.secondary) }
                    ForEach(agent.signIns) { s in
                        HStack {
                            Text(s.name)
                            Text(AgentsDirectory.used(s.lastUsedAt)).font(.footnote).foregroundStyle(.secondary)
                            Spacer()
                            Button("Revoke", role: .destructive) { Task { await pane.signOut(agent, s.id, session); await load() } }.buttonStyle(.borderless)
                        }
                    }
                    ForEach(apps) { c in
                        HStack {
                            Text(c.name)
                            Text(AgentsDirectory.used(c.lastUsedAt)).font(.footnote).foregroundStyle(.secondary)
                            Spacer()
                            Button("Disconnect", role: .destructive) { Task { _ = await pane.disconnect(c.id, owner: agent.id, session); await load() } }.buttonStyle(.borderless)
                        }
                    }
                    failure(.signIn)
                } header: { Heading("Connected") }
                Section {
                    // A row that opens and closes it, its contents below while open: drawn from the session, like
                    // everything here. A new agent's page starts with it open (`AgentsPaneSession.made`).
                    let setupOpen = pane.session.isOpen(.setup, agentID)
                    Button { pane.session.set(.setup, agentID, open: !setupOpen) } label: {
                        HStack {
                            Text(AddAgentKind.setupPrompt).foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                                .rotationEffect(.degrees(setupOpen ? 90 : 0))
                        }
                        // The whole row takes the tap, the space between its words and arrow too.
                        .contentShape(Rectangle())
                    }
                    .accessibilityLabel(AddAgentKind.setupPrompt)
                    .accessibilityValue(setupOpen ? "open" : "closed")
                    if setupOpen {
                        Text(AddAgentKind.setupNote).font(.footnote).foregroundStyle(.secondary)
                        if let prompt = agent.codePrompt {
                            Text(prompt).font(.caption.monospaced()).textSelection(.enabled).lineLimit(8).accessibilityIdentifier("agent-watch-prompt")
                            Button { pane.copyPrompt(prompt, "Copied the prompt.", agentID) } label: { Label("Copy Prompt", systemImage: "doc.on.doc") }
                                .accessibilityIdentifier("agent-copy-watch-prompt")
                        }
                        if let token = shown.token {
                            Text(token).font(.footnote.monospaced()).textSelection(.enabled).accessibilityIdentifier("agent-token")
                            Button { UIPasteboard.general.string = token; session.showToast("Copied the token") } label: { Label("Copy", systemImage: "doc.on.doc") }
                            Text("Shown only now: it goes when you close Settings. Anyone with it can act as \(agent.name).").font(.footnote).foregroundStyle(.secondary)
                        } else {
                            Button("It can't sign in? Make a token instead") { Task { await pane.newToken(agent, session) } }
                                .font(.footnote).accessibilityIdentifier("agent-new-token")
                        }
                        failure(.token)
                    }
                    if let copied = shown.copied { Text(copied).font(.footnote).foregroundStyle(.secondary) }
                }
                Section {
                    if confirming == .delete {
                        Text("Delete \(agent.name)? It leaves every list it's on, and everything signed in as it stops working. Its comments stay.").font(.footnote)
                        Button("Delete", role: .destructive) { Task { if await pane.delete(agent, session) { dismiss() } } }
                        Button("Cancel") { pane.session.cancel(agentID) }
                    } else {
                        Button("Delete…", role: .destructive) { pane.session.ask(.delete, agentID) }
                    }
                    failure(.delete)
                }
            }
            if let loadError { Text(loadError).foregroundStyle(.red) }
        }
        .navigationTitle(agent?.name ?? String(localized: "Agent"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: session.version) { await load() }
        // `wx` signed in, an app connected: the server says so.
        .onReceive(NotificationCenter.default.publisher(for: .wxAccountChanged).receive(on: RunLoop.main)) { _ in Task { await load() } }
    }

    /// The control's error, in words under it.
    @ViewBuilder func failure(_ control: AgentsPaneSession.Control) -> some View {
        if let message = pane.session.error(control, agentID) { Text(message).font(.footnote).foregroundStyle(.red) }
    }

    func load() async {
        do {
            let fetched = try await session.engine.agents(server: session.account.server).first { $0.id == agentID }
            if agent?.name != fetched?.name { name = fetched?.name ?? "" }
            agent = fetched
            connections = try? await session.engine.mcpConnections()
            loadError = nil
        } catch { loadError = String(localized: "Needs a connection to the server.") }
    }

    func rename(_ agent: Agent) {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, n != agent.name else { name = agent.name; return }
        Task {
            do { try await session.engine.renameAgent(agent, to: n); await session.coordinator.nudge(); pane.session.succeeded(.name, agentID) }
            catch { pane.session.failed(.name, String(localized: "Couldn't rename it: \(Session.describe(error))"), agentID); name = agent.name }
            await load()
        }
    }

    func setColor(_ agent: Agent, _ color: AgentColor) {
        Task {
            do { try await session.engine.setAgentColor(agent.id, color); await session.coordinator.nudge(); pane.session.succeeded(.color, agentID) }
            catch { pane.session.failed(.color, String(localized: "Couldn't change it: \(Session.describe(error))"), agentID) }
            await load()
        }
    }

    func setPickup(_ agent: Agent, _ from: Agent.PickupFrom) {
        Task {
            do { try await session.engine.setAgentPickup(agent.id, from: from); pane.session.succeeded(.pickup, agentID) }
            catch { pane.session.failed(.pickup, String(localized: "Couldn't change it: \(Session.describe(error))"), agentID) }
            await load()
        }
    }
}

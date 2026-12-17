import CoreTransferable
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import WxCore

// MARK: - Settings ▸ Profile: your name

/// Your display name, as co-members see it. Like the to-do title: only a
/// change from where editing began is written, and a rename that arrives
/// (from another device) while the field is untouched replaces what's shown.
struct ProfileNameField: View {
    @Environment(Session.self) var session
    @State private var name = ""
    @State private var base = ""
    @FocusState private var focused: Bool

    var stored: String {
        _ = session.version
        return ((try? session.store.fetch(UserRecord.self, id: session.me)) ?? nil)?.name ?? ""
    }

    var body: some View {
        let stored = stored
        LabeledContent("Name") {
            TextField("Your name", text: $name)
                .multilineTextAlignment(.trailing)
                .textContentType(.name)
                .submitLabel(.done)
                .focused($focused)
                .onSubmit(save)
        }
        .onAppear { name = stored; base = stored }
        .onChange(of: stored) { _, new in
            // Untouched field: show the new name. Edited: keep the edit (it's written on leaving).
            if name == base { name = new }
            base = new
        }
        .onChange(of: focused) { _, now in if !now { save() } }
        .onDisappear(perform: save)
    }

    func save() {
        let new = name.trimmingCharacters(in: .whitespacesAndNewlines)
        // Emptied: the name stays what it was.
        guard !new.isEmpty else { name = base; return }
        guard name != base, new != base else { return }
        base = new
        session.perform({ try await $0.rename(to: new) }, then: {
            // A failed write redraws from state (the stored name), not the text that failed.
            let now = stored
            if now != new { name = now; base = now }
        })
    }
}

// MARK: - Settings ▸ Export

/// Everything you can see, from the server, as a JSON file you save or send
/// (the Mac's File ▸ Export).
struct ExportSection: View {
    @Environment(Session.self) var session
    @State private var file: ExportFile?
    @State private var exporting = false
    @State private var saving = false

    var body: some View {
        Section {
            Button(exporting ? "Exporting…" : "Export…") { Task { await export() } }
                .disabled(exporting)
        } footer: {
            Text("Everything you can see, as a JSON file. Save it to Files or send it anywhere.")
        }
        .fileExporter(isPresented: $saving, item: file, contentTypes: [.json], defaultFilename: "Wxnderlist Export.json") { result in
            if case .failure(let error) = result { session.showToast(String(localized: "Couldn't save the export: \(Session.describe(error))")) }
            file = nil
        } onCancellation: {
            file = nil
        }
    }

    func export() async {
        exporting = true
        defer { exporting = false }
        do {
            let json = try await session.engine.export()
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            file = ExportFile(data: try encoder.encode(json))
            saving = true
        } catch {
            session.showToast(String(localized: "Couldn't export: \(Session.describe(error))"))
        }
    }
}

/// The export's bytes, as a JSON file.
nonisolated struct ExportFile: Transferable, Sendable {
    let data: Data

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { (file: ExportFile) in file.data }
    }
}

// MARK: - A server put back from a backup

extension Session {
    /// Asked on each try to connect until there's an answer, so not while something else is over
    /// the app (the question couldn't show): the next try asks.
    func askAboutRestore(_ restored: String) {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        guard restoredServer == nil, restoredExport == nil, windows.allSatisfy({ $0.rootViewController?.presentedViewController == nil }),
              (try? RestoredServer.asks(store, restored: restored)) == true else { return }
        restoredServer = restored
    }
}

/// Export what this device has, sign out, or keep going (WxCore's RestoredServer). Exporting asks again after.
struct RestoredServerPrompt: ViewModifier {
    @Environment(AppState.self) var app
    let session: Session
    /// The restore being asked about while its export is saved.
    @State private var exporting: String?

    func body(content: Content) -> some View {
        content
            .alert(RestoredServer.title, isPresented: Binding(get: { session.restoredServer != nil }, set: { if !$0 { session.restoredServer = nil } }),
                   presenting: session.restoredServer) { restored in
                Button(RestoredServer.exportButton) {
                    do {
                        let url = FileManager.default.temporaryDirectory.appendingPathComponent(RestoredServer.fileName)
                        try session.store.export(to: url)
                        session.restoredExport = DatabaseFile(url: url)
                        exporting = restored
                    } catch { session.showToast(String(localized: "Couldn't export: \(Session.describe(error))")) }
                }
                Button(RestoredServer.signOutButton, role: .destructive) { Task { await app.signOut() } }
                Button(RestoredServer.keepGoingButton, role: .cancel) {
                    Task {
                        do { try await session.coordinator.keepGoing(afterRestore: restored) } catch { session.showToast(Session.describe(error)) }
                    }
                }
            } message: { _ in
                Text(RestoredServer.message)
            }
            .fileExporter(isPresented: Binding(get: { session.restoredExport != nil }, set: { if !$0 { session.restoredExport = nil } }),
                          item: session.restoredExport, contentTypes: [DatabaseFile.contentType], defaultFilename: RestoredServer.fileName) { result in
                if case .failure(let error) = result { session.showToast(String(localized: "Couldn't save the export: \(Session.describe(error))")) }
                askAgain()
            } onCancellation: {
                askAgain()
            }
    }

    func askAgain() {
        if let url = session.restoredExport?.url { try? FileManager.default.removeItem(at: url) }
        session.restoredExport = nil
        session.restoredServer = exporting
        exporting = nil
    }
}

/// A copy of this device's store, on disk.
nonisolated struct DatabaseFile: Transferable, Sendable {
    let url: URL

    static let contentType = UTType(filenameExtension: "sqlite", conformingTo: .database) ?? .database

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: contentType) { (file: DatabaseFile) in SentTransferredFile(file.url) }
            .suggestedFileName { $0.url.lastPathComponent }  // without one, saving it crashes the app
    }
}

// MARK: - Settings ▸ Mail to Wxnderlist

/// Mail to Wxnderlist: there's no address to send to yet,
/// so nothing to set up here.
struct MailInSection: View {
    var body: some View {
        Section {
            Text("Coming soon").foregroundStyle(.secondary)
        } header: {
            Heading("Mail to Wxnderlist")
        } footer: {
            Text("Send an email to make a to-do.")
        }
    }
}

/// The account's `language` setting (system, en or de) as the app's language. iOS reads
/// `AppleLanguages` when the app starts, so a change needs a new start: choosing a language in
/// Settings ends the app a moment later (the choice is saved first), and opening it again shows
/// the new language. The widget and the share sheet are other processes: they keep the device's language.
enum AppLanguage {
    static func apply(_ choice: String) {
        let defaults = UserDefaults.standard
        if ["en", "de"].contains(choice) {
            if defaults.stringArray(forKey: "AppleLanguages") != [choice] { defaults.set([choice], forKey: "AppleLanguages") }
        } else if let domain = Bundle.main.bundleIdentifier, defaults.persistentDomain(forName: domain)?["AppleLanguages"] != nil {
            defaults.removeObject(forKey: "AppleLanguages")
        }
    }

    /// Ends the app after the change is written to the store. Nothing else is open that needs saving:
    /// the store writes as it goes. Opening the app again starts it in the new language.
    static func restart() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { exit(0) }
    }
}

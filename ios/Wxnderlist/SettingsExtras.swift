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
            if case .failure(let error) = result { session.showToast("Couldn't save the export: \(Session.describe(error))") }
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
            session.showToast("Couldn't export: \(Session.describe(error))")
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

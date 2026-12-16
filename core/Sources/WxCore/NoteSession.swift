import Foundation
import GRDB

/// Live co-editing of one open note.
///
/// Joins `note:<id>`, sends your edits as Automerge changes the moment you
/// make them, and merges other people's changes into the local copy as they
/// arrive. Your edits are also saved the normal way (pending, then a
/// revisioned PUT), so the saved note never depends on this live layer.
public actor NoteSession {
    public let noteID: String
    let engine: SyncEngine
    let transport: SocketTransport
    var receiveTask: _Concurrency.Task<Void, Never>?
    var onChange: (@Sendable (String) -> Void)?

    public init(engine: SyncEngine, transport: SocketTransport, noteID: String) {
        self.engine = engine
        self.transport = transport
        self.noteID = noteID
    }

    /// Joins the note's topic. `onChange` gets the note's text after each remote edit.
    public func open(onChange: (@Sendable (String) -> Void)? = nil) async throws {
        self.onChange = onChange
        let topic = "note:\(noteID)"
        let messages = await transport.subscribe(topic)
        try await transport.join(topic)
        receiveTask = _Concurrency.Task { [weak self] in
            for await message in messages where message.event == "changes" {
                await self?.receive(message.payload)
            }
        }
    }

    public func close() {
        receiveTask?.cancel()
        receiveTask = nil
    }

    /// Replaces the note's text: saved locally (and pushed on the next sync),
    /// and sent right away to everyone else with the note open.
    public func setText(_ text: String) async throws {
        let changes = try await engine.setNoteTextLive(noteID, text)
        _ = try await transport.push("note:\(noteID)", event: "changes", payload: engine.livePayload(changes))
    }

    func receive(_ payload: JSONValue) async {
        guard let changes = engine.liveChanges(payload),
              let text = try? await engine.mergeLiveNoteChanges(noteID, changes) else { return }
        onChange?(text)
    }
}

extension SyncEngine {
    /// Merges changes relayed from another open copy into the local note.
    /// Doesn't touch revision or pending state: like wet paint, the walk
    /// confirms it once someone saves. Returns the merged text.
    public func mergeLiveNoteChanges(_ noteID: String, _ changes: Data) throws -> String {
        try store.write { db in
            guard var note = try NoteRecord.fetchOne(db, key: noteID) else { throw EngineError.notFound(noteID) }
            let doc = try NoteDocument(bytes: note.body)
            try doc.apply(changes: changes)
            doc.apply(to: &note)
            try note.update(db)
            return doc.text
        }
    }
}

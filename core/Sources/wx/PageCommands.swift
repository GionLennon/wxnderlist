import ArgumentParser
import Foundation
import WxCore

/// `wx page`: a to-do's page, the one document whose blocks hold its writing
/// and place its subtasks, files and links. See docs/architecture.md
/// (### page) and fixtures/pages.json for the blocks and edits.
struct PageCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "page", abstract: "Show or write a to-do's page (its writing, with its subtasks, files and links in place).",
        subcommands: [ShowPage.self, WritePage.self, ReplacePage.self, EditPage.self, RemovePage.self],
        defaultSubcommand: ShowPage.self)

    struct ShowPage: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "show", abstract: "Print the page as it draws (--raw: its blocks as JSON).")
        @OptionGroup var common: Common
        @Argument var task: String
        @Flag(help: "Print the blocks as stored, as JSON (one per line).") var raw = false
        func run() async throws {
            try await withSession(common) { s in
                try await s.sync(common)
                let task = try s.task(task)
                if raw {
                    let encoder = JSONEncoder()
                    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
                    for block in try s.store.page(forTask: task.id)?.blocks ?? [] { print(String(decoding: try encoder.encode(block), as: UTF8.self)) }
                    return
                }
                print(Self.render(try s.store.drawPage(taskID: task.id)))
            }
        }

        /// The page as text: the writing as it is (styles as Markdown), subtasks
        /// as checkboxes, files and links on a line each.
        /// Children no block places come after a rule, as the detail page draws them.
        static func render(_ drawn: [PageDrawn]) -> String {
            var out: [String] = []
            var ruled = false
            for item in drawn {
                if !item.placed, !ruled, !out.isEmpty {
                    out.append("---")
                    ruled = true
                }
                switch item {
                case .text(let b): out.append(PageText.plainText([b], PageChildren()))
                case .divider: out.append("———")
                case .child(.subtask(let r), _): out.append((r.completed ? "[x] " : "[ ] ") + r.title)
                case .child(.file(let r), _): out.append("File: \(r.name)")
                case .child(.link(let r), _): out.append("Link: \(r.label) <\(r.url)>")
                case .end: break
                }
            }
            return out.joined(separator: "\n")
        }
    }

    struct WritePage: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "write",
            abstract: "Write Markdown at the end of the page (from the arguments, --text, or stdin). Your changes merge with anyone else's.",
            discussion: """
                The text is Markdown, one item per line, with real line breaks (not \\n typed as two \
                characters). From a shell, pipe it in or use a heredoc:

                  wx page write <id> <<'EOF'
                  ## Plan
                  - [ ] First step
                  EOF

                "# " a heading, "## " a subheading; **bold**, *italic*, `code`; "- ", "* ", \
                "1. " lists; "> " a quote; "[ ] title" (or "- [ ] ", "[x] ") a subtask; an \
                address alone on its line a link; "---" a divider; ``` fences kept as written. \
                [text](url) becomes "text (url)".
                """)
        @OptionGroup var common: Common
        @Argument var task: String
        @Argument(help: "The text. Leave out to read it from stdin.") var words: [String] = []
        @Option(parsing: .unconditional, help: "The text, even if it starts with a dash.") var text: String?
        @Flag(help: "Write \\n typed as two characters as it is (otherwise text with no line breaks but a \\n is refused).") var asIs = false
        func run() async throws {
            let new = text ?? (words.isEmpty ? readStdin() : words.joined(separator: " "))
            if !asIs, PageText.typedNewlines(new) {
                throw CLIError("""
                    The text has \\n typed as two characters and no line breaks, so it would be one line. \
                    Write real line breaks: pipe the text in, or use a heredoc (wx page write <id> <<'EOF' … EOF). \
                    To write the \\n as it is, add --as-is.
                    """)
            }
            try await withSession(common) { s in
                try await s.sync(common)
                let task = try s.task(task)
                let writing = try s.store.endOfPageWriting(taskID: task.id, text: new)
                let links = try await s.engine.makeRows(writing, taskID: task.id)
                for link in links { await s.engine.describeFromPage(link) }
                try await apply(s, common, task.id, writing.edits)
                guard let page = try s.store.page(forTask: task.id) else { return print("Nothing to write.") }
                print("Saved page \(short(page.id))")
            }
        }
    }

    struct ReplacePage: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "replace",
            abstract: "Replace words on the page: --old must be in its writing exactly once (inside one block; it may span lines). An empty --new deletes them. Your change merges with anyone else's.")
        @OptionGroup var common: Common
        @Argument var task: String
        @Option(parsing: .unconditional, help: "The words to find, exactly as written (without the Markdown page show adds).") var old: String
        @Option(parsing: .unconditional, help: "What goes in their place (empty: delete them).") var new: String
        func run() async throws {
            try await withSession(common) { s in
                try await s.sync(common)
                let task = try s.task(task)
                let edits: [PageEdit]
                do { edits = try PageText.replacing(old, with: new, in: try s.store.page(forTask: task.id)?.blocks ?? []) } catch let error as PageReplaceError { throw CLIError(error.description) }
                try await apply(s, common, task.id, edits)
                guard let page = try s.store.page(forTask: task.id) else { return print("Nothing to write.") }
                if common.json { return printJSON(.object(["page": .string(page.id), "text": .string(page.plainText)])) }
                print("Saved page \(short(page.id))")
            }
        }
    }

    struct EditPage: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "edit",
            abstract: "Apply edits to the page: a JSON array of ops as in fixtures/pages.json (from --ops or stdin), e.g. [{\"op\":\"move\",\"block\":\"…\",\"after\":null}].")
        @OptionGroup var common: Common
        @Argument var task: String
        @Option(parsing: .unconditional, help: "The ops as JSON. Leave out to read them from stdin.") var ops: String?
        func run() async throws {
            let json = ops ?? readStdin()
            let edits = try JSONDecoder().decode([PageEdit].self, from: Data(json.utf8))
            try await withSession(common) { s in
                try await s.sync(common)
                let task = try s.task(task)
                try await apply(s, common, task.id, edits)
                guard let page = try s.store.page(forTask: task.id) else { return print("Nothing to write.") }
                print("Saved page \(short(page.id))")
            }
        }
    }

    struct RemovePage: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "rm", abstract: "Delete the page. Its subtasks, files and links stay.")
        @OptionGroup var common: Common
        @Argument var task: String
        func run() async throws {
            try await withSession(common) { s in
                try await s.sync(common)
                guard let page = try s.store.page(forTask: try s.task(task).id) else { throw CLIError("That to-do has no page.") }
                try await s.engine.deletePage(page.id)
                try await s.sync(common)
            }
        }
    }
}

/// Edits the page: sent live to anyone with it open (when it's on the server), and saved normally.
private func apply(_ s: Session, _ common: Common, _ taskID: String, _ edits: [PageEdit]) async throws {
    if let page = try s.store.page(forTask: taskID), page.revision > 0, !s.profile.offline {
        let session = PageSession(engine: s.engine, transport: s.transport, pageID: page.id)
        try? await session.open()
        try await session.edit(edits)
        await session.close()
    } else {
        try await s.engine.editPage(taskID: taskID, edits)
    }
    try await s.sync(common)
}

private func readStdin() -> String {
    var text = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
    if text.hasSuffix("\n") { text.removeLast() }
    return text
}

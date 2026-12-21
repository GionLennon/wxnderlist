import SwiftUI
import UIKit
import UniformTypeIdentifiers
import WxCore

/// The detail page on iPhone (how every item opens, whatever its kind): the item's page as
/// blocks (docs/architecture.md, ### page, "Writing on the page"). Writing is
/// a field per text block; subtasks, files, links and dividers are rows
/// in place, then the children no block places, then (when the page doesn't
/// end with writing) a field to write at the end.
///
/// Everything drawn comes from the store, or, while I'm editing, from my
/// draft of the page (`PageEditing`): my edits on the page as it was when
/// editing began, saved from there (`SyncEngine.editPage(taskID:from:_:)`), so
/// an edit made elsewhere meanwhile stays. When my edits are written the page
/// draws from the store again. Opening a to-do never writes anything.
///
/// Each block is an object: swipe it (a subtask: Complete; all: Delete),
/// long-press it for its actions. Backspace at the start of the writing right
/// after a block selects it (a ring); Backspace again deletes it.
struct PageView: View, Equatable {
    @CurrentSession var session
    @Environment(\.openURL) var openURL
    let taskID: String
    /// Children drawn above the page instead (a file item's own file), by lowercase id.
    var hiding: Set<String> = []
    /// The / menu's Link, Photo and File: the detail's own (+ menu) pickers.
    var addLink: () -> Void = {}
    var addPhoto: () -> Void = {}
    var addFile: () -> Void = {}
    /// + ▸ Subtask: each new value starts an untitled subtask at the page's end, the caret in its title.
    var subtaskRequest = 0
    /// Each new value puts the caret at the end of the page's writing (a tap below the page).
    var writeRequest = 0
    /// My editing: the draft, the selected block, where the keyboard goes.
    @State private var editing = PageEditing()
    /// A link being renamed (its alert).
    @State private var renaming: LinkRecord?
    @State private var newTitle = ""
    /// A link whose address is being edited (its alert).
    @State private var editingAddress: LinkRecord?
    @State private var newAddress = ""
    /// A block being dragged (from a long press that moves), and where it would land.
    @State private var dragging: String?
    @State private var dropAt: PageDropAt?

    static let placeholder = String(localized: "Write something here")

    /// The same page when what it's given is (not the + menu's closures): the detail drawing
    /// again (a bubble showing, the keyboard) doesn't draw a long page again. What it reads
    /// from the store and its editing still redraw it.
    nonisolated static func == (a: PageView, b: PageView) -> Bool {
        a.taskID == b.taskID && a.hiding == b.hiding && a.subtaskRequest == b.subtaskRequest && a.writeRequest == b.writeRequest
    }

    var body: some View {
        let _ = session.version
        let _ = session.pagesVersion
        #if DEBUG
        let _ = Draws.count("page")
        #endif
        let swatch = session.swatch
        let stored = (try? session.store.page(forTask: taskID)) ?? nil
        let children = ((try? session.store.pageChildren(forTask: taskID)) ?? PageChildren()).hiding(hiding)
            .adding(drafts: editing.pending, taskID: taskID, listID: "")
        let blocks = editing.draft ?? stored?.blocks ?? []
        let drawn = PageText.draw(blocks, children)
        let empty = PageText.showsHint(drawn)
        let items = PageRow.make(drawn, born: editing.born, bornRow: editing.bornRow)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(PageLine.make(items)) { line in
                if let height = line.tileHeight {
                    // Pictures, files and web links: one alone full width, more two to a row.
                    HStack(alignment: .top, spacing: D.tileGap) {
                        ForEach(line.rows) { item in draggable(item, blocks: blocks, swatch: swatch) { row(item, empty: empty, tileHeight: height, swatch: swatch) } }
                    }
                    .padding(.top, line.firstOfGrid ? 8 : line.rows.count == 1 ? D.wideTileAbove : D.tileGap)
                    .padding(.bottom, line.lastOfGrid ? 8 : 0)
                } else if let item = line.rows.first {
                    draggable(item, blocks: blocks, swatch: swatch) { row(item, empty: empty, tileHeight: nil, swatch: swatch) }
                }
            }
        }
        .onAppear { editing.attach(taskID: taskID, session: session, hiding: hiding) }
        .onDisappear { editing.close() }
        .onChange(of: subtaskRequest) { editing.subtaskAtEnd() }
        .onChange(of: writeRequest) {
            // The last block's writing when the page ends with writing, else the end's field.
            let last = items.last
            editing.selected = nil
            editing.focus = PageFocus(id: last.flatMap { if case .text(let b) = $0.drawn { b.id } else { nil } } ?? PageEditing.endID, caret: .max)
        }
        .alert("Rename Link", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Title", text: $newTitle)
            Button("Save") {
                guard let id = renaming?.id else { return }
                let title = newTitle
                session.perform { try await $0.renameLink(id, title: title) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Edit Address", isPresented: Binding(get: { editingAddress != nil }, set: { if !$0 { editingAddress = nil } })) {
            TextField("Address", text: $newAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
            Button("Save") {
                guard let link = editingAddress, newAddress != link.url else { return }
                let id = link.id, url = newAddress
                session.perform { engine in
                    try await engine.editLinkAddress(id, url: url)
                    await engine.describeFromPage(id)
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    /// A row that can be picked up and dropped on (BlockDrag).
    func draggable(_ item: PageRow, blocks: [PageBlock], swatch: Swatch, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 0) { content() }
            .modifier(BlockDrag(row: item, blocks: blocks, dragging: $dragging, dropAt: $dropAt, swatch: swatch) { id, before in
                editing.moveBlock(id, before: before)
            })
    }

    @ViewBuilder func row(_ item: PageRow, empty: Bool, tileHeight: CGFloat?, swatch: Swatch) -> some View {
        switch item.drawn {
        case .text, .end:
            // One view for both: the first letter typed at the end makes a text block, drawn
            // by the same field (PageRow.make gives it the end's id), so the keyboard stays up.
            writing(item, empty: empty, swatch: swatch)
            if case .text(let block) = item.drawn, let slash = editing.slash, slash.block == block.id {
                slashMenu(slash, swatch: swatch)
            }
        case .divider(let blockID):
            PageSwipeRow(trailing: deleteAction { editing.deleteBlock(blockID) }) {
                // The colour system's pageRule (clear on every theme), as thick as on every client; 12 above and below.
                Rectangle().fill(swatch.pageRule).frame(height: D.dividerWeight)
                    .frame(maxWidth: .infinity, minHeight: D.dividerWeight + 2 * D.dividerMargin)
                    .contentShape(Rectangle())
            }
            .modifier(Ring(on: editing.selected == blockID, swatch: swatch))
            .contextMenu { LazyMenu {
                moveButtons(blockID)
                Button(role: .destructive) { editing.deleteBlock(blockID) } label: { Label("Delete", icon: "trash") }
            } }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("page-divider")
            .accessibilityValue(editing.selected == blockID ? "selected" : "")
        case .child(let child, let blockID):
            childRow(child, blockID: blockID, tileHeight: tileHeight, swatch: swatch,
                     group: D.subtaskPadding(subtaskAbove: item.previous?.isSubtask == true, subtaskBelow: item.next?.isSubtask == true))
                .padding(.vertical, !child.isSubtask && tileHeight == nil ? 8 : 0)
        }
    }

    // MARK: - Writing

    /// A text block's field, or the end's: the same view, whichever it draws.
    func writing(_ item: PageRow, empty: Bool, swatch: Swatch) -> some View {
        let block: PageBlock? = if case .text(let b) = item.drawn { b } else { nil }
        let name = block == nil ? "page-end" : "page-text"
        let field = block.map { textBlock($0, previous: item.previous, placeholder: empty && item.isLastWriting ? Self.placeholder : nil, swatch: swatch) }
            ?? endField(placeholder: empty ? Self.placeholder : nil, swatch: swatch)
        return field
            .measured(name)
            .padding(.leading, D.paragraphInset)
            .padding(.trailing, 2)
            .accessibilityIdentifier(name)
            .padding(.top, block?.style == .heading ? D.headingAbove : block?.style == .subheading ? D.subheadingAbove : 0)
    }

    func textBlock(_ block: PageBlock, previous: PageDrawn?, placeholder: String?, swatch: Swatch) -> PageField {
        let id = block.id
        var events = PageFieldEvents()
        events.change = { text, caret in editing.typed(id, text, caret: caret) }
        events.shouldChange = { text, range, replacement in editing.shouldChange(id, text, range, replacement) }
        events.backspace = { text, caret in editing.key(.backspace, in: id, text: text, caret: caret) }
        events.begin = { editing.active = id }
        events.end = { editing.ended(id) }
        events.block = { item, caret in chose(editing.applyBlock(item, in: id, caret: caret)) }
        events.paste = { pasteboard, text, caret in pasteFiles(pasteboard, in: id, text: text, caret: caret) }
        return PageField(id: id, attributed: PageStyle.attributed(block, swatch: swatch), format: PageStyle.formatKey(block, swatch: swatch),
                         style: block.style, placeholder: placeholder, swatch: swatch, editing: editing, events: events)
    }

    /// Where writing goes when the page doesn't end with writing (an empty page, or one ending with a block).
    func endField(placeholder: String?, swatch: Swatch) -> PageField {
        var events = PageFieldEvents()
        // Once the first key made a block, this field is that block's until the page draws it so
        // (keys typed fast get there first): what's typed, and Return, are the block's.
        events.change = { text, caret in
            if let born = editing.bornHere { editing.typed(born, text, caret: caret) } else { editing.writeAtEnd(text) }
        }
        events.shouldChange = { text, range, replacement in
            // Once it's a block's, its keys are the block's; before, Backspace is all the page takes,
            // and Return with a block selected.
            guard let born = editing.bornHere else {
                return editing.selected == nil || replacement != "\n" || editing.shouldChange(PageEditing.endID, text, range, replacement)
            }
            return editing.shouldChange(born, text, range, replacement)
        }
        events.backspace = { text, caret in editing.key(.backspace, in: editing.bornHere ?? PageEditing.endID, text: text, caret: caret) }
        events.begin = { editing.active = PageEditing.endID }
        events.end = { editing.ended(PageEditing.endID) }
        events.block = { item, caret in chose(editing.applyBlock(item, in: PageEditing.endID, caret: caret)) }
        events.paste = { pasteboard, text, caret in pasteFiles(pasteboard, in: editing.bornHere ?? PageEditing.endID, text: text, caret: caret) }
        return PageField(id: PageEditing.endID, attributed: NSAttributedString(string: "", attributes: PageStyle.base(nil, swatch: swatch)), format: "",
                         style: nil, placeholder: placeholder, swatch: swatch, editing: editing, events: events)
    }

    /// The / menu: what the line can become, filtered by what's typed after the /.
    func slashMenu(_ slash: PageSlash, swatch: Swatch) -> some View {
        let items = PageSlash.items(matching: slash.query)
        return VStack(alignment: .leading, spacing: 0) {
            if items.isEmpty {
                Text("No matches").foregroundStyle(swatch.fgSecondary).padding(10)
            }
            ForEach(items, id: \.self) { item in
                Button {
                    choose(item)
                } label: {
                    Label(item.title, icon: item.symbol)
                        .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                        .padding(.horizontal, 12)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(swatch.fgPrimary)
                .accessibilityIdentifier("slash:" + item.title)
            }
        }
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(swatch.bgBase))
        .padding(.leading, D.paragraphInset)
    }

    func choose(_ item: PageSlash.Item) { chose(editing.chooseSlash(item)) }

    /// A paste that's a picture or files (PagePaste): put on the page at the caret; false for
    /// text, which is typed as usual.
    func pasteFiles(_ pasteboard: UIPasteboard, in id: String, text: String, caret: Int) -> Bool {
        switch PagePaste.decide(hasImage: pasteboard.hasImages, urls: pasteboard.urls ?? [], text: pasteboard.string) {
        case .picture:
            guard let data = pasteboard.image?.uprightPNG, let url = AttachButtons.keep(data, name: "Pasted Image.png") else { return false }
            editing.putFiles([url], in: id, text: text, caret: caret)
            return true
        case .files(let urls):
            let copies = urls.compactMap { url -> URL? in
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let copy = AttachButtons.uploadFolder().appendingPathComponent(url.lastPathComponent)
                return (try? FileManager.default.copyItem(at: url, to: copy)) != nil ? copy : nil
            }
            guard !copies.isEmpty else { return false }
            editing.putFiles(copies, in: id, text: text, caret: caret)
            return true
        case .text, .nothing:
            return false
        }
    }

    /// After "/", the bar or the selection menu: Link, Photo and File open their pickers.
    func chose(_ item: PageSlash.Item) {
        switch item {
        case .link: addLink()
        case .photo: addPhoto()
        case .file: addFile()
        default: break
        }
    }

    // MARK: - Blocks

    /// Write Above, Move Up and Move Down in a block's menu (or hold a block and drag it:
    /// the menu opens, and moving turns it into a drag). Not for a row no
    /// block places yet, nor past the top or the bottom. In a LazyMenu: whether a block can move
    /// is worked out from the whole page, so not for each block each time the page draws.
    @ViewBuilder func moveButtons(_ blockID: String?, child: PageChild? = nil) -> some View {
        Button { editing.writeAbove(blockID, child: child) } label: { Label("Write Above", icon: "text.insert") }
        if let blockID {
            if editing.canStep(blockID, up: true) {
                Button { editing.stepBlock(blockID, up: true) } label: { Label("Move Up", icon: "arrow.up") }
            }
            if editing.canStep(blockID, up: false) {
                Button { editing.stepBlock(blockID, up: false) } label: { Label("Move Down", icon: "arrow.down") }
            }
        }
    }

    func deleteAction(_ run: @escaping () -> Void) -> PageSwipeAction {
        .init(title: String(localized: "Delete"), symbol: "trash", tint: .red, run: run)
    }

    /// Deletes a child: its block and its row (or just the row, when no block places it).
    func delete(_ child: PageChild, blockID: String?) {
        if let blockID { editing.deleteBlock(blockID) } else { editing.deleteRow(child) }
    }

    /// `group`: a subtask's padding above and below, from the subtasks beside it (`PhoneDetail.subtaskPadding`).
    @ViewBuilder func childRow(_ child: PageChild, blockID: String?, tileHeight: CGFloat?, swatch: Swatch,
                               group: (top: Double, bottom: Double) = (D.paragraphPadding, D.paragraphPadding)) -> some View {
        let selected = blockID != nil && editing.selected == blockID
        let delete = deleteAction { self.delete(child, blockID: blockID) }
        Group {
            switch child {
            case .subtask(let s):
                let complete = PageSwipeAction(title: s.completed ? String(localized: "Reopen") : String(localized: "Complete"),
                                                            symbol: s.completed ? "arrow.uturn.backward" : "checkmark", tint: .green) {
                    session.toggleSubtask(s.id, completed: !s.completed)
                }
                PageSwipeRow(leading: complete, trailing: delete) {
                    subtaskRow(s, blockID: blockID, swatch: swatch, padding: group)
                }
                .contextMenu { LazyMenu {
                    Button { session.toggleSubtask(s.id, completed: !s.completed) } label: {
                        s.completed ? Label("Reopen", icon: "arrow.uturn.backward") : Label("Complete", icon: "checkmark")
                    }
                    Button { editing.focus = PageFocus(id: blockID ?? "child:" + child.key, caret: (editing.titles[s.id.lowercased()] ?? s.title).utf16.count) } label: {
                        Label("Rename", icon: "pencil")
                    }
                    Button { session.perform { _ = try await $0.promoteSubtask(s.id) } } label: { Label("Make a To-Do", icon: "arrow.up.left") }
                    moveButtons(blockID, child: child)
                    Button(role: .destructive) { self.delete(child, blockID: blockID) } label: { Label("Delete", icon: "trash") }
                } }
            case .file(let f):
                PageSwipeRow(trailing: delete) {
                    FileTile(file: f, height: tileHeight ?? D.tileWide)
                }
                .contextMenu { LazyMenu {
                    moveButtons(blockID, child: child)
                    Button(role: .destructive) { self.delete(child, blockID: blockID) } label: { Label("Delete", icon: "trash") }
                } }
            case .link(let link):
                PageSwipeRow(trailing: delete) {
                    if link.isWeb {
                        // A web page: its preview as a tile, its name under it.
                        LinkTile(address: link.url, name: link.label, height: tileHeight ?? D.tileWide)
                    } else {
                        AddressRow(link: link, swatch: swatch)
                    }
                }
                .contextMenu { LazyMenu {
                    Button { if let url = URL(string: link.url) { openURL(url) } } label: { Label("Open", icon: "safari") }
                    Button { UIPasteboard.general.string = link.url } label: { Label("Copy Address", icon: "doc.on.doc") }
                    Button { newAddress = link.url; editingAddress = link } label: { Label("Edit Address", icon: "link") }
                    Button { newTitle = link.title ?? ""; renaming = link } label: { Label("Rename", icon: "pencil") }
                    moveButtons(blockID, child: child)
                    Button(role: .destructive) { self.delete(child, blockID: blockID) } label: { Label("Delete", icon: "trash") }
                } }
            }
        }
        .modifier(Ring(on: selected, swatch: swatch))
        // One element holding the row's own (its id and whether it's selected are the block's).
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("page-block:" + Self.name(child))
        .accessibilityValue(selected ? "selected" : "")
    }

    /// What a child is called (for automation and VoiceOver).
    static func name(_ child: PageChild) -> String {
        switch child {
        case .subtask(let s): s.title
        case .file(let f): f.name
        case .link(let l): l.label
        }
    }

    /// A subtask: its box (a tap completes it) and its title, edited in place.
    /// Return at the end of the title goes on to the next one; Backspace at
    /// its start makes it a line of writing again.
    func subtaskRow(_ s: SubtaskRecord, blockID: String?, swatch: Swatch, padding: (top: Double, bottom: Double)) -> some View {
        let ref = s.id.lowercased()
        let fieldID = blockID ?? "child:subtask:" + ref
        var events = PageFieldEvents()
        events.change = { text, _ in editing.titles[ref] = text }
        events.begin = { editing.active = fieldID }
        events.end = {
            editing.ended(fieldID)
            editing.commitTitle(s.id)
            if let blockID { editing.leftSubtask(blockID, s.id) }
        }
        if let blockID {
            events.shouldChange = { text, range, replacement in editing.shouldChange(blockID, text, range, replacement) }
            events.backspace = { text, caret in editing.key(.backspace, in: blockID, text: text, caret: caret) }
        } else {
            // One no block places yet (added in another app, by an agent or `wx`): Return
            // goes by the same rules, once the page places it.
            events.shouldChange = { text, range, replacement in
                guard replacement == "\n", range.length == 0 else { return true }
                return !editing.returnInUnplaced(s.id, text: text, caret: range.location)
            }
        }
        let title = editing.titles[ref] ?? s.title
        // Set like a list item (no background, a list's spacing): one line of writing with
        // its padding (the field's own: 2 inside a group of subtasks, 5 at its edges), the box on its first line.
        let line = PageStyle.lineHeight(nil) + padding.top + padding.bottom
        return HStack(alignment: .top, spacing: D.subtaskTextInset - D.subtaskBoxInset - D.subtaskBox) {
            Button {
                // An untitled one isn't made yet: nothing to tick.
                guard !editing.pending.contains(ref) else { return }
                session.toggleSubtask(s.id, completed: !s.completed)
            } label: {
                ThemeCheckbox(checked: s.completed, swatch: swatch, side: D.subtaskBox, start: session.actionStart(.check(s.id)))
                    .touchArea(width: D.subtaskBox, height: D.subtaskBox)
            }
            .buttonStyle(.plain)
            .measured("subtask-box")
            // Centred on the title's letters: a line's extra room (its line spacing) is under them,
            // so the middle of the whole line would be too low.
            .padding(.top, padding.top + (PageStyle.font(nil, design: swatch.appearance.font.systemDesign).lineHeight - D.subtaskBox) / 2)
            .accessibilityLabel("Toggle \(s.title)")
            .accessibilityValue(s.completed ? "checked" : "unchecked")
            PageField(id: fieldID, attributed: PageStyle.subtask(title, done: s.completed, swatch: swatch), format: s.completed ? "done" : "",
                      style: nil, placeholder: nil, swatch: swatch, editing: editing, events: events, padding: (CGFloat(padding.top), CGFloat(padding.bottom)))
                .accessibilityIdentifier("subtask-title")
        }
        .padding(.leading, D.subtaskBoxInset)
        .padding(.trailing, D.rowMarkInset)
        .frame(maxWidth: .infinity, minHeight: line, alignment: .leading)
        .contentShape(Rectangle())
        .measured("subtask")
    }
}

/// One thing the page draws, with the one drawn before it (Backspace at the
/// start of writing acts on that).
struct PageRow: Identifiable {
    let id: String
    let drawn: PageDrawn
    let previous: PageDrawn?
    /// The one drawn after it.
    var next: PageDrawn? = nil
    let isLastWriting: Bool

    /// The block it draws (nil: the end, or a child no block places).
    var blockID: String? {
        switch drawn {
        case .text(let b): b.id
        case .divider(let b): b
        case .child(_, let b): b
        case .end: nil
        }
    }

    /// Blocks you can pick up: subtasks, files, links and dividers (writing is for selecting words).
    var canDrag: Bool {
        switch drawn {
        case .divider: true
        case .child(_, let b): b != nil
        default: false
        }
    }

    /// The end's row, named after the page's last writing (which may still be drawn as the end's
    /// row it was begun in), not after what's between them: placing a file there keeps the field.
    static func endID(_ drawn: [PageDrawn]) -> String {
        for case .text(let b) in drawn.reversed() { return "end:" + b.id }
        return "end"
    }

    /// `born`: a text block begun in the end's field (the row `bornRow`): drawn as that row while
    /// it's edited, so it stays the same field (and keeps the keyboard).
    static func make(_ drawn: [PageDrawn], born: String? = nil, bornRow: String = "end") -> [PageRow] {
        let lastWriting = drawn.lastIndex { if case .text = $0 { true } else { $0 == .end } }
        return drawn.enumerated().map { i, d in
            let id: String
            switch d {
            case .text(let b): id = b.id == born ? bornRow : "text:" + b.id
            case .divider(let b): id = "divider:" + b
            case .child(let c, let b): id = b.map { "block:" + $0 } ?? "child:" + c.key
            case .end: id = endID(drawn)
            }
            return PageRow(id: id, drawn: d, previous: i > 0 ? drawn[i - 1] : nil, next: i + 1 < drawn.count ? drawn[i + 1] : nil, isLastWriting: i == lastWriting)
        }
    }
}

/// What the page draws on one line: a row, or a line of the attachments'
/// grid (pictures, files and web links next to each other: one alone, or two).
struct PageLine: Identifiable {
    let rows: [PageRow]
    /// A line of tiles: their height (nil: an ordinary row).
    var tileHeight: CGFloat? = nil
    var firstOfGrid = false
    var lastOfGrid = false
    var id: String { rows.map(\.id).joined(separator: "+") }

    static func isTile(_ row: PageRow) -> Bool {
        guard case .child(let child, _) = row.drawn else { return false }
        switch child {
        case .file: return true
        case .link(let link): return link.isWeb
        case .subtask: return false
        }
    }

    static func make(_ rows: [PageRow]) -> [PageLine] {
        var lines: [PageLine] = []
        var run: [PageRow] = []
        func flush() {
            let grid = AttachmentGrid.rows(run.count)
            for (i, r) in grid.enumerated() {
                lines.append(PageLine(rows: r.items.map { run[$0] }, tileHeight: D.tileHeight(r), firstOfGrid: i == 0, lastOfGrid: i == grid.count - 1))
            }
            run = []
        }
        for row in rows {
            if isTile(row) { run.append(row) } else { flush(); lines.append(PageLine(rows: [row])) }
        }
        flush()
        return lines
    }
}

extension PageChild {
    var isSubtask: Bool { if case .subtask = self { return true } else { return false } }
}

extension PageDrawn {
    var isSubtask: Bool { if case .child(let c, _) = self { return c.isSubtask } else { return false } }
}

/// Where a dragged block would land: on this row's top half or bottom half.
struct PageDropAt: Equatable {
    let rowID: String
    let below: Bool
}

/// Dragging blocks on the page: a block you can pick up starts a drag when a
/// long press moves (its menu opens first, as anywhere in iOS); every row
/// takes the drop, before itself on its top half and after itself on its
/// bottom half (the end, and rows no block places: at the end). A line shows
/// where it would land. Where it goes is WxCore's (`PageText.dropTarget`).
struct BlockDrag: ViewModifier {
    let row: PageRow
    let blocks: [PageBlock]
    @Binding var dragging: String?
    @Binding var dropAt: PageDropAt?
    let swatch: Swatch
    let move: (String, String?) -> Void
    @State private var height: CGFloat = 0
    /// What a dragged block is, to UIKit: its own type, not text, or the
    /// writing's text views would take the drop and type its id.
    static let blockType = UTType(exportedAs: "app.wxnderlist.page-block", conformingTo: .data)

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .overlay(alignment: dropAt?.below == true ? .bottom : .top) {
                if dropAt?.rowID == row.id {
                    Capsule().fill(swatch.link).frame(height: 3)
                        .padding(.leading, D.paragraphInset - 4)
                        .offset(y: dropAt?.below == true ? 3 : -3)
                        .allowsHitTesting(false)
                }
            }
            .modifier(Pickup(row: row, dragging: $dragging))
            .onDrop(of: [Self.blockType], delegate: Drop(row: row, blocks: blocks, height: height, dragging: $dragging, dropAt: $dropAt, move: move))
    }

    struct Pickup: ViewModifier {
        let row: PageRow
        @Binding var dragging: String?

        func body(content: Content) -> some View {
            // SwiftUI's draggable, not onDrag: with onDrag the long-press menu never
            // finishes animating (the app never idles while it's open).
            if row.canDrag, let id = row.blockID {
                content.draggable(pickUp(id))
            } else {
                content
            }
        }

        /// Called when the drag begins (draggable's payload is made then).
        func pickUp(_ id: String) -> PageBlockItem {
            dragging = id
            return PageBlockItem(id: id)
        }
    }

    struct Drop: DropDelegate {
        let row: PageRow
        let blocks: [PageBlock]
        let height: CGFloat
        @Binding var dragging: String?
        @Binding var dropAt: PageDropAt?
        let move: (String, String?) -> Void

        func below(_ info: DropInfo) -> Bool { row.blockID != nil && info.location.y > height / 2 }

        func validateDrop(info: DropInfo) -> Bool { dragging != nil }

        func dropUpdated(info: DropInfo) -> DropProposal? {
            guard dragging != nil else { return DropProposal(operation: .forbidden) }
            let at = PageDropAt(rowID: row.id, below: below(info))
            if dropAt != at { dropAt = at }
            return DropProposal(operation: .move)
        }

        func dropExited(info: DropInfo) {
            if dropAt?.rowID == row.id { dropAt = nil }
        }

        func performDrop(info: DropInfo) -> Bool {
            defer { dragging = nil; dropAt = nil }
            guard let id = dragging else { return false }
            let before = row.blockID.map { PageText.dropTarget(on: $0, below: below(info), in: blocks) } ?? nil
            move(id, before)
            return true
        }
    }
}

/// A page block being dragged, in its own type (BlockDrag.blockType).
struct PageBlockItem: Codable, Transferable {
    let id: String
    static var transferRepresentation: some TransferRepresentation { CodableRepresentation(contentType: BlockDrag.blockType) }
}

/// A selected block's ring.
struct Ring: ViewModifier {
    let on: Bool
    let swatch: Swatch

    func body(content: Content) -> some View {
        content.overlay {
            RoundedRectangle(cornerRadius: D.rowRadius + 1, style: .continuous)
                .stroke(swatch.buttons, lineWidth: 2)
                .padding(-2)
                .opacity(on ? 1 : 0)
                .allowsHitTesting(false)
        }
    }
}

/// A row that swipes: left for its trailing action (Delete), right for its
/// leading one (a subtask's Complete). A long swipe does it at once; a short
/// one shows its button.
struct PageSwipeAction {
    let title: String
    let symbol: String
    let tint: Color
    let run: () -> Void
}

struct PageSwipeRow<Content: View>: View {
    typealias Action = PageSwipeAction

    var leading: Action? = nil
    let trailing: Action
    @ViewBuilder let content: Content
    /// Where the row is while it's swiped (gesture state, not the page's).
    @State private var offset: CGFloat = 0
    @State private var settled: CGFloat = 0
    /// Where the finger was when the swipe began (after the 16 the gesture waits for), so the row
    /// moves from where it is instead of jumping 16.
    @State private var start: CGFloat?
    static var button: CGFloat { 88 }

    /// As the system's swipe actions: the row slides aside and the action fills the room it leaves,
    /// growing with the finger (its icon centred in it), never under the row's box and words.
    var body: some View {
        ZStack {
            if offset < 0 {
                HStack(spacing: 0) { Spacer(minLength: 0); button(trailing, width: -offset) }
            } else if offset > 0, let leading {
                HStack(spacing: 0) { button(leading, width: offset); Spacer(minLength: 0) }
            }
            content
                .offset(x: offset)
        }
        .clipped()
        .simultaneousGesture(
            DragGesture(minimumDistance: 16)
                .onChanged { value in
                    guard start != nil || abs(value.translation.width) > abs(value.translation.height) else { return }
                    let from = start ?? value.translation.width
                    start = from
                    let x = settled + value.translation.width - from
                    offset = leading == nil ? min(0, x) : x
                }
                .onEnded { value in
                    let x = settled + value.translation.width - (start ?? value.translation.width)
                    start = nil
                    if x < -200 { run(trailing) } else if x > 200, let leading { run(leading) } else if x < -40 {
                        withAnimation(.snappy) { offset = -Self.button; settled = offset }
                    } else if x > 40, leading != nil {
                        withAnimation(.snappy) { offset = Self.button; settled = offset }
                    } else {
                        close()
                    }
                }
        )
    }

    /// The action in the room the row left (`width`), 8 from the row, its icon in the middle.
    func button(_ action: Action, width: CGFloat) -> some View {
        Button { run(action) } label: {
            Label(action.title, icon: action.symbol)
                .labelStyle(.iconOnly)
                .font(.title3)
                .foregroundStyle(.white)
                .frame(width: max(0, width - 8))
                .frame(maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(action.tint))
                .clipped()
        }
        .buttonStyle(.plain)
        .frame(width: max(0, width - 8))
        .padding(offset < 0 ? .leading : .trailing, min(8, width))
        .accessibilityLabel(action.title)
    }

    func run(_ action: Action) {
        close()
        action.run()
    }

    func close() {
        withAnimation(.snappy) { offset = 0; settled = 0 }
    }
}

// MARK: - The / menu

struct PageSlash: Equatable {
    /// The text block, where its "/" line starts (UTF-16), and what's typed after the /.
    let block: String
    let start: Int
    let query: String

    enum Item: CaseIterable, Hashable {
        case subtask, link, photo, file, heading, subheading, bullet, number, quote, divider

        var title: String {
            switch self {
            case .subtask: String(localized: "Subtask")
            case .link: String(localized: "Link")
            case .photo: String(localized: "Photo")
            case .file: String(localized: "File")
            case .heading: String(localized: "Heading")
            case .subheading: String(localized: "Subheading")
            case .bullet: String(localized: "Bulleted List")
            case .number: String(localized: "Numbered List")
            case .quote: String(localized: "Quote")
            case .divider: String(localized: "Divider")
            }
        }

        var symbol: String {
            switch self {
            case .subtask: "checkmark.square"
            case .link: "link"
            case .photo: "photo"
            case .file: "doc"
            case .heading: "textformat.size.larger"
            case .subheading: "textformat.size"
            case .bullet: "list.bullet"
            case .number: "list.number"
            case .quote: "text.quote"
            case .divider: "minus"
            }
        }

        var style: PageBlock.Style? {
            switch self {
            case .heading: .heading
            case .subheading: .subheading
            case .bullet: .bullet
            case .number: .number
            case .quote: .quote
            default: nil
            }
        }
    }

    /// What the keyboard's bar and the selection menu offer for the line the caret is in (not the
    /// divider: it takes the place of the line's words).
    static let barItems: [Item] = [.subtask, .heading, .subheading, .bullet, .number, .quote, .link, .photo, .file]

    static func items(matching query: String) -> [Item] {
        let q = query.lowercased()
        return Item.allCases.filter { q.isEmpty || $0.title.lowercased().contains(q) }
    }
}

// MARK: - Editing

struct PageFocus: Equatable {
    /// The field: a block's id, `PageEditing.endID`, or "child:…" for a row no block places.
    let id: String
    /// Where the caret goes (UTF-16).
    let caret: Int
}

/// My editing of a page: what's shown while I edit, and how it's written.
///
/// - The first change takes the page as stored as its base, and my draft
///   starts from it. Each change edits the draft; it's written after a pause
///   in typing, at once when a block is made or goes, and when a field is left.
/// - A save writes the edits from the base to the draft
///   (`PageText.edits(from:to:)`) from the base, so only what I changed is
///   written; the next goes on from what that one wrote. One at a time.
/// - Once everything is written (and nothing new typed), the draft goes and
///   the page draws from the store again (with whatever came from elsewhere).
@MainActor @Observable
final class PageEditing {
    static let endID = "end"

    /// What the page shows while I edit (nil: the stored page). Reading it observes `redraws`,
    /// not each letter: a letter typed in a line with words already shows in its field, so the
    /// page doesn't draw again for it (on a long page that would lag after every key). The next change
    /// that draws differently, or the save, draws it all.
    var draft: [PageBlock]? {
        get { _ = redraws; return blocks }
        set { blocks = newValue; redraws &+= 1 }
    }
    @ObservationIgnored private var blocks: [PageBlock]?
    /// Counts the draft's changes the page must draw.
    private var redraws = 0
    /// A selected block (its ring): Backspace deletes it, any other key leaves it.
    var selected: String?
    /// A field that takes the keyboard, and where its caret goes (taken when the field draws).
    var focus: PageFocus?
    /// The field being typed in.
    var active: String?
    /// A text block begun by typing in the end's field, while that field is still being typed in.
    var born: String?
    /// The end's row it was begun in (PageRow.endID).
    private(set) var bornRow = "end"
    /// The / menu, when a line is "/…".
    var slash: PageSlash?
    /// Subtask titles being typed (by lowercase id), written when the field is left.
    var titles: [String: String] = [:]
    /// Subtasks typed on the page without a title yet (lowercase ids): their blocks draw a box
    /// and a title field at once; their rows are made when they get a title.
    var pending: Set<String> = []

    @ObservationIgnored private var taskID = ""
    @ObservationIgnored private weak var session: Session?
    @ObservationIgnored private var base: PageBase?
    @ObservationIgnored private var dirty = false
    @ObservationIgnored private var pause: Task<Void, Never>?
    @ObservationIgnored private var chain: Task<Void, Never>?
    @ObservationIgnored private var saves = 0
    @ObservationIgnored private var live: PageSession?
    @ObservationIgnored private var livePageID: String?

    /// Children drawn above the page instead (a file item's own file), by lowercase id.
    @ObservationIgnored private var hidden: Set<String> = []

    func attach(taskID: String, session: Session, hiding: Set<String> = []) {
        self.taskID = taskID
        self.session = session
        self.hidden = hiding
        openLive()
    }

    /// Leaving the page: what was typed is written, then the live page closes.
    func close() {
        flush()
        let live = live, chain = chain
        self.live = nil
        livePageID = nil
        Task { await chain?.value; await live?.close() }
    }

    private func openLive() {
        guard live == nil, let session, let page = try? session.store.page(forTask: taskID) else { return }
        let s = PageSession(engine: session.engine, transport: session.coordinator.transport, pageID: page.id)
        live = s
        livePageID = page.id
        // Edits from others merge into the stored page (and draw from there).
        Task { try? await s.open() }
    }

    // MARK: Changing the draft

    private var children: PageChildren { ((try? session?.store.pageChildren(forTask: taskID)) ?? PageChildren()).hiding(hidden) }

    private func begin() {
        guard blocks == nil else { return }
        let page = (try? session?.store.page(forTask: taskID)) ?? nil
        base = page.map { PageBase(pageID: $0.id, body: $0.body) }
        // The stored page, as drawn: nothing to draw again.
        blocks = base?.blocks ?? []
    }

    func block(_ id: String) -> PageBlock? { draft?.first { $0.id == id } }
    private func index(_ id: String) -> Int? { draft?.firstIndex { $0.id == id } }

    /// Edits the draft; `now`: written at once (else after a pause). `quiet`: only its field
    /// shows the change (the page isn't drawn again for it).
    private func edit(_ edits: [PageEdit], now: Bool, quiet: Bool = false) {
        begin()
        let next = PageText.applying(edits, to: blocks ?? [])
        if quiet { blocks = next } else { draft = next }
        dirty = true
        if now { flush() } else { scheduleSave() }
    }

    private func scheduleSave() {
        pause?.cancel()
        pause = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }

    /// Writes my edits since the base now (one save at a time, in order).
    func flush() {
        pause?.cancel()
        pause = nil
        guard dirty, let draft else { return }
        dirty = false
        let snapshot = draft, taskID = taskID
        enqueue { [weak self] engine in
            guard let self else { return }
            // From what the save before this one wrote (read once it has finished, not when
            // this one was queued: two saves from one base would write the same typing twice).
            let from = self.base
            let edits = PageText.edits(from: from?.blocks ?? [], to: snapshot)
            guard !edits.isEmpty else { return }
            let live = from != nil && self.livePageID == from?.pageID ? self.live : nil
            let next: PageBase?
            if let live {
                // A failed push is fine: the edit is stored and the next sync sends it.
                next = try await live.edit(from: from, edits)
            } else {
                next = try await engine.editPage(taskID: taskID, from: from, edits)
            }
            // Where the next save starts from: what this one wrote.
            self.base = next
            if from == nil { self.openLive() }
        }
    }

    /// Runs `work` after the saves before it, then nudges a sync.
    private func enqueue(_ work: @escaping @MainActor (SyncEngine) async throws -> Void) {
        guard let session else { return }
        let previous = chain
        let engine = session.engine, coordinator = session.coordinator
        saves += 1
        chain = Task { [weak self] in
            await previous?.value
            do {
                try await work(engine)
                await coordinator.nudge()
            } catch {
                session.showToast(Session.describe(error))
                // A failed write redraws from state.
                self?.dirty = false
                self?.draft = nil
            }
            self?.saves -= 1
            self?.settle()
        }
    }

    /// Everything written and nothing new: the page draws from the store again.
    private func settle() {
        guard saves == 0, !dirty, pause == nil else { return }
        // The store has what the draft shows: it's the same drawing (and the save's own change has it drawn).
        let stored = (try? session?.store.page(forTask: taskID)) ?? nil
        if blocks == stored?.blocks { blocks = nil } else { draft = nil }
        base = nil
    }

    /// A field was left: what was typed there is written.
    func ended(_ id: String) {
        if active == id { active = nil }
        if born == id { born = nil }
        if slash?.block == id { slash = nil }
        flush()
        // Letters didn't redraw the page: the field left draws as it now is (an address typed is a link)
        // without waiting for the save.
        if let blocks { draft = blocks }
    }

    // MARK: Typing

    /// What a text block's field holds now.
    func typed(_ id: String, _ text: String, caret: Int) {
        if selected != nil { selected = nil }
        begin()
        // Words before and after: the field shows it all (empty or not draws differently: the placeholder).
        let had = blocks?.first { $0.id == id }.map { !($0.text ?? "").isEmpty } ?? false
        edit([.setText(block: id, text: text)], now: false, quiet: had && !text.isEmpty && slash?.block != id)
        let line = Line(text, at: caret)
        if caret == line.end, line.text.hasPrefix("/"), line.text.dropFirst().allSatisfy({ $0.isLetter || $0.isNumber || $0 == " " }) {
            slash = PageSlash(block: id, start: line.start, query: String(line.text.dropFirst()))
        } else if slash?.block == id {
            slash = nil
        }
    }

    /// The line gets a style: as the whole block, or as a block of its own.
    private func styleLine(_ block: PageBlock, _ text: String, _ line: Line, _ style: PageBlock.Style, content: String, caret: Int = 0) {
        let caret = min(max(0, caret), (content as NSString).length)
        begin()
        if line.above(text) == nil, line.below(text) == nil {
            edit([.setText(block: block.id, text: content), .setStyle(block: block.id, style: style)], now: true)
            focus = PageFocus(id: block.id, caret: caret)
        } else {
            let mine = PageBlock.text(content, style: style)
            let (edits, _) = replacingLine(block, text, line, with: [mine], below: nil)
            edit(edits, now: true)
            focus = PageFocus(id: mine.id, caret: caret)
        }
    }

    /// The edits that put `middle` in place of a line of a text block: the
    /// writing above stays the block's; the writing below (or `below`) goes in
    /// a text block after (nil: none when there's no writing below). Returns
    /// the edits and the id of the block below.
    private func replacingLine(_ block: PageBlock, _ text: String, _ line: Line, with middle: [PageBlock], below: String?) -> ([PageEdit], String?) {
        let above = line.above(text)
        let rest = below ?? line.below(text)
        var edits: [PageEdit] = []
        if let above {
            edits.append(.setText(block: block.id, text: above))
            var after = block.id
            for m in middle { edits.append(.insert(after: after, block: m)); after = m.id }
            guard let rest else { return (edits, nil) }
            let next = PageBlock.text(rest, style: block.style?.isList == true ? block.style : nil)
            edits.append(.insert(after: after, block: next))
            return (edits, next.id)
        }
        // The line is the block's first: the blocks go before it, and it keeps what's below.
        let i = index(block.id) ?? 0
        var after = i > 0 ? draft?[i - 1].id : nil
        for m in middle { edits.append(.insert(after: after, block: m)); after = m.id }
        edits.append(.setText(block: block.id, text: rest ?? ""))
        return (edits, block.id)
    }

    // MARK: Keys (PageKeys: the rules, shared with the Mac)

    /// The shortcut just made, with the page as lines and the caret it left: Backspace
    /// undoes it while nothing else has happened since.
    @ObservationIgnored private var lastShortcut: (undo: PageKeys.Undo, lines: [PageKeys.Line], caret: PageKeys.Caret)?

    /// A key about to go into a field (its block's id): false if the page took it.
    func shouldChange(_ id: String, _ text: String, _ range: NSRange, _ replacement: String) -> Bool {
        // A real key leaves a selected block (UIKit also asks about changes that change nothing).
        // Return makes a line above it (PageKeys).
        if selected != nil, range.length == 0, replacement == "\n" { return !key(.return, in: id, text: text, caret: range.location) }
        if range.length > 0 || !replacement.isEmpty { selected = nil }
        guard range.length == 0, !replacement.isEmpty else { return true }
        if replacement == "\n" {
            // The / menu open: Return picks its first item.
            if let slash, slash.block == id {
                if let first = PageSlash.items(matching: slash.query).first { _ = chooseSlash(first) }
                return false
            }
            return !key(.return, in: id, text: text, caret: range.location)
        }
        if [" ", "-", "*", "`"].contains(replacement) { return !key(.type(replacement), in: id, text: text, caret: range.location) }
        // A paste: an address alone a link, lines of Markdown blocks (PageKeys); else typed as it is.
        if replacement.count > 1 { return !key(.paste(replacement), in: id, text: text, caret: range.location) }
        lastShortcut = nil
        return true
    }

    /// A key by the rules in a field: a text block's, a subtask's title (its block's id) or the
    /// end's (`endID`), with what the field holds and the caret. True: the page took it.
    func key(_ key: PageKeys.Key, in id: String, text: String, caret: Int) -> Bool {
        var blocks = draft ?? ((try? session?.store.page(forTask: taskID)) ?? nil)?.blocks ?? []
        var titles = self.titles
        if let i = blocks.firstIndex(where: { $0.id == id }) {
            if blocks[i].isText, (blocks[i].text ?? "") != text {
                blocks = PageText.applying([.setText(block: id, text: text)], to: blocks)
            } else if blocks[i].kind == .subtask, let ref = blocks[i].ref {
                titles[ref.lowercased()] = text
            }
        }
        let children = self.children.adding(drafts: pending, taskID: taskID, listID: "")
        // At the end, what's drawn just above it counts, placed or not.
        if id == Self.endID { blocks += unplaced(in: blocks) }
        var lines = PageKeys.lines(blocks, children, titles: titles)
        let old = lines
        let at: PageKeys.Caret
        if id == Self.endID {
            // The end's field: an empty line after the page.
            lines.append(.text("", block: Self.endID))
            at = PageKeys.Caret(line: lines.count - 1, offset: 0)
        } else if let i = lines.firstIndex(where: { $0.block == id }), lines[i].kind == .subtask {
            at = PageKeys.Caret(line: i, offset: caret)
        } else if let c = PageKeys.caret(block: id, offset: caret, in: lines) {
            at = c
        } else {
            return false
        }
        var state = PageKeys.State(lines: lines, caret: at, selected: selected)
        if let last = lastShortcut, last.lines == lines, last.caret == at { state.shortcut = last.undo }
        lastShortcut = nil
        guard case .changed(let change) = PageKeys.press(key, state) else {
            selected = nil
            return false
        }
        var new = change.state
        var caretAtEnd = false
        if let last = new.lines.last, last.block == Self.endID {
            // The end's own line is still there: it isn't the page's.
            caretAtEnd = new.caret.line == new.lines.count - 1
            new.lines.removeLast()
        }
        begin()
        if blocks != draft { edit(PageText.edits(from: draft ?? [], to: blocks), now: false) }
        let base = draft ?? []
        let after = PageKeys.blocks(new.lines, keeping: base, drawn: Set(old.map(\.block)))
        edit(PageText.edits(from: base, to: after), now: false)
        // The rows: those whose lines went are deleted, new subtasks made (untitled ones once they
        // have a title), titles changed are written when their field is left.
        for (kind, ref) in PageKeys.removedRows(from: old, to: new.lines) {
            let r = ref.lowercased()
            self.titles[r] = nil
            if kind == .subtask, pending.remove(r) != nil { continue }
            enqueue { engine in
                switch kind {
                case .subtask: try await engine.deleteSubtask(ref)
                case .file: try await engine.deleteFile(ref)
                case .link: try await engine.deleteLink(ref)
                case .note, .text, .divider: break
                }
            }
        }
        let before = Dictionary(old.compactMap { l in l.kind == .subtask ? l.ref.map { ($0.lowercased(), l) } : nil }) { a, _ in a }
        for line in new.lines where line.kind == .subtask {
            guard let ref = line.ref else { continue }
            let r = ref.lowercased()
            let title = line.text.trimmingCharacters(in: .whitespaces)
            guard let was = before[r] else {
                if title.isEmpty { pending.insert(r) } else { makeSubtask(ref, title: title, completed: line.done) }
                continue
            }
            if pending.contains(r) {
                if !title.isEmpty { pending.remove(r); self.titles[r] = nil; makeSubtask(ref, title: title, completed: line.done) }
                continue
            }
            if line.text != was.text { self.titles[r] = line.text }
            if line.done != was.done { enqueue { try await $0.setSubtask(ref, completed: line.done) } }
        }
        for (ref, url) in change.links {
            let taskID = taskID
            enqueue { engine in
                let made = try await engine.addLink(to: taskID, url: url, id: ref)
                Task { await engine.describeFromPage(made.id) }
            }
        }
        flush()
        selected = new.selected
        if let undo = new.shortcut { lastShortcut = (undo, new.lines, PageKeys.clamped(new.caret, new.lines)) }
        // The caret: in a line of writing or a subtask's title (none on a block selected).
        var target: PageFocus?
        if caretAtEnd {
            target = PageFocus(id: Self.endID, caret: 0)
        } else if new.caret.line < new.lines.count {
            let line = new.lines[new.caret.line]
            if line.kind == .subtask {
                target = PageFocus(id: line.block, caret: new.caret.offset)
            } else if line.isWriting, let (block, offset) = PageKeys.offset(of: new.caret, in: new.lines) {
                target = PageFocus(id: block, caret: offset)
            }
        }
        if let target {
            // A field not drawn yet takes the keyboard when it is: held till then, so it stays up.
            if target.id != id { KeyboardHandoff.hold() }
            focus = target
        }
        return true
    }

    /// Files pasted in a field: attached (from copies of their own, which go once WxCore has
    /// them), and put on the page at the caret.
    func putFiles(_ urls: [URL], in id: String, text: String, caret: Int) {
        let files = urls.map { (id: UUIDv7.generate(), url: $0) }
        let taskID = taskID
        for file in files {
            let type = UTType(filenameExtension: file.url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            enqueue { engine in
                defer { try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent()) }
                _ = try await engine.attachFile(to: taskID, path: file.url.path, contentType: type, id: file.id)
            }
        }
        _ = key(.files(files.map(\.id)), in: id, text: text, caret: caret)
    }

    /// Blocks for the children no block places, in the order they're drawn.
    private func unplaced(in blocks: [PageBlock]) -> [PageBlock] {
        let placed = Set(blocks.compactMap { b in b.ref.map { "\(b.kind.rawValue):\($0.lowercased())" } })
        return children.ordered.filter { !placed.contains($0.key) }.map { PageBlock.child($0.kind, ref: $0.id) }
    }

    /// Return in the title of a subtask no block places yet: the children get their
    /// blocks (as typing at the end does), then Return goes by the rules in its block
    /// (the next subtask, the caret in its title). True: the page took it.
    func returnInUnplaced(_ subtaskID: String, text: String, caret: Int) -> Bool {
        selected = nil
        begin()
        let missing = unplaced(in: draft ?? [])
        if !missing.isEmpty { edit([.append(missing)], now: false) }
        let ref = subtaskID.lowercased()
        guard let block = (draft ?? []).first(where: { $0.kind == .subtask && $0.ref?.lowercased() == ref }) else { return false }
        return key(.return, in: block.id, text: text, caret: caret)
    }

    /// Write Above, in a block's menu: an empty line above it, the caret there (as Return does
    /// with it selected). `child`: the row, when no block places it yet.
    func writeAbove(_ blockID: String?, child: PageChild? = nil) {
        begin()
        if blockID == nil { edit([.append(unplaced(in: draft ?? []))], now: false) }
        let base = draft ?? []
        guard let id = blockID ?? base.first(where: { $0.kind == child?.kind && $0.ref?.lowercased() == child?.id.lowercased() })?.id else { return }
        let lines = PageKeys.lines(base, children.adding(drafts: pending, taskID: taskID, listID: ""), titles: titles)
        let new = PageKeys.lineAbove(id, PageKeys.State(lines: lines, caret: PageKeys.Caret(line: 0, offset: 0)))
        edit(PageText.edits(from: base, to: PageKeys.blocks(new.lines, keeping: base, drawn: Set(lines.map(\.block)))), now: true)
        selected = nil
        if let (block, offset) = PageKeys.offset(of: new.caret, in: new.lines) { focus = PageFocus(id: block, caret: offset) }
    }

    /// Typing at the end: the children no block places get theirs (they're
    /// drawn above the end), then the writing in a text block.
    func writeAtEnd(_ text: String, style: PageBlock.Style? = nil) {
        guard !text.isEmpty || style != nil else { return }
        selected = nil
        begin()
        var new = unplaced(in: draft ?? [])
        let mine = PageBlock.text(text, style: style)
        let row = PageRow.endID(PageText.draw(draft ?? [], children))
        new.append(mine)
        edit([.append(new)], now: false)
        if active == Self.endID {
            // The end's field goes on as this block's (the same text view: the keyboard stays).
            born = mine.id
            bornRow = row
            active = mine.id
        }
        // Typed in the end's field, the caret is there already: a focus would put it back where this
        // key left it once the block is drawn, after keys typed since.
        if born != mine.id { focus = PageFocus(id: mine.id, caret: text.utf16.count) }
        // The first key is typing like any other (a "/" begins the / menu).
        if born == mine.id, !text.isEmpty { typed(mine.id, text, caret: text.utf16.count) }
    }

    /// The block the end's field began, while the field is still writing it.
    var bornHere: String? { born.flatMap { active == $0 ? $0 : nil } }

    // MARK: Subtasks

    /// Makes the subtask row for a block just put in (before the page is written).
    private func makeSubtask(_ ref: String, title: String, completed: Bool, placement: SyncEngine.Placement? = nil) {
        let taskID = taskID
        let placement = placement ?? self.placement(of: ref)
        enqueue { engine in
            _ = try await engine.addSubtask(to: taskID, title: title, completed: completed, placement: placement, id: ref)
        }
    }

    /// Where a new subtask goes among the subtasks, by the page's order.
    private func placement(of ref: String) -> SyncEngine.Placement {
        PageText.subtaskPlacements(refs: (draft ?? []).filter { $0.kind == .subtask }.compactMap(\.ref),
                                   known: Set(children.subtasks.map(\.id)), making: [ref])[ref] ?? .bottom
    }

    /// Writes a subtask's typed title (if it changed and isn't empty).
    func commitTitle(_ subtaskID: String) {
        let ref = subtaskID.lowercased()
        guard let typed = titles[ref] else { return }
        titles[ref] = nil
        let title = typed.trimmingCharacters(in: .whitespaces)
        if pending.contains(ref) {
            // Typed on the page without a title: its row is made now it has one.
            guard !title.isEmpty else { return }
            pending.remove(ref)
            makeSubtask(subtaskID, title: title, completed: false)
            flush()
            return
        }
        let stored = children.subtasks.first { $0.id.lowercased() == ref }?.title
        guard !title.isEmpty, title != stored else { return }
        enqueue { try await $0.renameSubtask(subtaskID, title: title) }
    }

    /// A subtask's field was left: one still untitled goes (it was never made),
    /// and the writing around it joins again.
    func leftSubtask(_ blockID: String, _ subtaskID: String) {
        let ref = subtaskID.lowercased()
        guard pending.contains(ref) else { return }
        pending.remove(ref)
        titles[ref] = nil
        guard index(blockID) != nil else { return }
        begin()
        edit([.remove(block: blockID)], now: true)
    }

    /// A subtask block in place of `line` (in `block`'s `text`), untitled, the
    /// caret in its title: "[] " on an empty line, / ▸ Subtask. It draws its box
    /// at once; its row is made when it gets a title (`commitTitle`).
    func startSubtask(_ block: PageBlock, _ text: String, _ line: Line) {
        let sub = PageBlock.child(.subtask, ref: UUIDv7.generate())
        begin()
        let (edits, _) = replacingLine(block, text, line, with: [sub], below: nil)
        pending.insert(sub.ref!.lowercased())
        edit(edits, now: false)
        focus = PageFocus(id: sub.id, caret: 0)
    }

    /// + ▸ Subtask, or Subtask from the end's field: an untitled subtask at the page's end.
    func subtaskAtEnd() {
        selected = nil
        begin()
        var new = unplaced(in: draft ?? [])
        let sub = PageBlock.child(.subtask, ref: UUIDv7.generate())
        new.append(sub)
        pending.insert(sub.ref!.lowercased())
        edit([.append(new)], now: false)
        focus = PageFocus(id: sub.id, caret: 0)
    }

    // MARK: Deleting

    /// Moves a block to before another (nil: to the end). It keeps its id, so
    /// the page writes a move: someone else's words typed into it stay in it.
    func moveBlock(_ id: String, before target: String?) {
        begin()
        guard let move = PageText.move(id, before: target, in: draft ?? []) else { return }
        selected = nil
        edit([move], now: true)
    }

    /// Move Up and Move Down: one step, past the next block that shows.
    func stepBlock(_ id: String, up: Bool) {
        begin()
        guard let move = PageText.step(id, up: up, in: draft ?? []) else { return }
        selected = nil
        edit([move], now: true)
    }

    /// Whether Move Up (or Move Down) would move it: not at the top (bottom).
    func canStep(_ id: String, up: Bool) -> Bool {
        PageText.step(id, up: up, in: draft ?? ((try? session?.store.page(forTask: taskID)) ?? nil)?.blocks ?? []) != nil
    }

    /// Deletes a block: it goes from the page (the writing either side
    /// joins), and a subtask's, file's or link's row goes too.
    func deleteBlock(_ blockID: String) {
        selected = nil
        begin()
        guard let block = block(blockID) else { return }
        edit([.remove(block: blockID)], now: true)
        guard let ref = block.ref else { return }
        let kind = block.kind
        if kind == .subtask, pending.remove(ref.lowercased()) != nil { return }
        enqueue { engine in
            switch kind {
            case .subtask: try await engine.deleteSubtask(ref)
            case .file: try await engine.deleteFile(ref)
            case .link: try await engine.deleteLink(ref)
            case .note, .text, .divider: break
            }
        }
    }

    /// Deletes a row no block places.
    func deleteRow(_ child: PageChild) {
        let (taskID, kind, id) = (taskID, child.kind, child.id)
        enqueue { try await $0.deletePageChild(taskID: taskID, kind: kind, id: id) }
    }

    /// The selected block, deleted (Backspace while it's selected).
    func deleteSelected() -> Bool {
        guard let selected else { return false }
        deleteBlock(selected)
        return true
    }

    // MARK: The / menu

    /// Picks from the / menu: the "/…" goes, and the line becomes what was
    /// picked. Link, Photo and File are the detail's to show.
    func chooseSlash(_ item: PageSlash.Item) -> PageSlash.Item {
        guard let slash, block(slash.block) ?? storedBlock(slash.block) != nil else { return item }
        self.slash = nil
        return apply(item, in: slash.block, at: slash.start, removing: 1 + slash.query.utf16.count)
    }

    /// A block kind chosen from the keyboard's bar or the selection menu, for the line the caret is
    /// in. A line with words: Subtask makes it a subtask at once (its words the title), a style
    /// styles it. An empty line, or the end's field: as "/" would (an untitled subtask, an
    /// empty heading…). Link, Photo and File are the page's to open (as from "/").
    func applyBlock(_ item: PageSlash.Item, in id: String, caret: Int) -> PageSlash.Item {
        selected = nil
        if id == Self.endID {
            switch item {
            case .subtask: subtaskAtEnd()
            case .heading, .subheading, .bullet, .number, .quote: writeAtEnd("", style: item.style)
            default: break
            }
            return item
        }
        guard let block = block(id) ?? storedBlock(id) else { return item }
        let text = block.text ?? ""
        let line = Line(text, at: min(max(0, caret), (text as NSString).length))
        if item == .subtask, !PageText.isBlank(line.text) {
            let sub = PageBlock.child(.subtask, ref: UUIDv7.generate())
            begin()
            let (edits, _) = replacingLine(block, text, line, with: [sub], below: nil)
            edit(edits, now: false)
            makeSubtask(sub.ref!, title: line.text.trimmingCharacters(in: .whitespaces), completed: false)
            focus = PageFocus(id: sub.id, caret: 0)
            flush()
            return item
        }
        return apply(item, in: id, at: line.start, removing: 0, caret: caret - line.start)
    }

    /// What "/", the bar and the selection menu share: at `start` in the block, `removing` what was
    /// typed there (the "/…"), the line becomes the item.
    /// `caret`: where the caret goes in the line once styled (the bar keeps it where it was).
    private func apply(_ item: PageSlash.Item, in id: String, at start: Int, removing: Int, caret: Int = 0) -> PageSlash.Item {
        guard let block = block(id) ?? storedBlock(id) else { return item }
        let text = block.text ?? ""
        let ns = text as NSString
        let start = min(start, ns.length)
        let length = min(removing, ns.length - start)
        let cleared = ns.replacingCharacters(in: NSRange(location: start, length: max(0, length)), with: "")
        let line = Line(cleared, at: start)
        switch item {
        case .subtask:
            // The line becomes the subtask at once (as "[] " does), the caret in its title.
            edit([.setText(block: block.id, text: cleared)], now: false)
            startSubtask(self.block(block.id) ?? block, cleared, line)
        case .heading, .subheading, .bullet, .number, .quote:
            edit([.setText(block: block.id, text: cleared)], now: false)
            styleLine(self.block(block.id) ?? block, cleared, line, item.style!, content: line.text, caret: caret)
        case .divider:
            edit([.setText(block: block.id, text: cleared)], now: false)
            let (edits, belowID) = replacingLine(self.block(block.id) ?? block, cleared, line, with: [.divider()], below: line.below(cleared) ?? "")
            edit(edits, now: true)
            focus = PageFocus(id: belowID ?? block.id, caret: 0)
        case .link, .photo, .file:
            edit([.setText(block: block.id, text: cleared)], now: true)
            focus = PageFocus(id: block.id, caret: start)
        }
        return item
    }

    private func storedBlock(_ id: String) -> PageBlock? {
        ((try? session?.store.page(forTask: taskID)) ?? nil)?.blocks.first { $0.id == id }
    }

    /// Unicode scalars in the first `utf16` code units of `s` (marks count scalars).
    static func scalars(_ s: String, upTo utf16: Int) -> Int {
        let i = String.Index(utf16Offset: max(0, min(utf16, s.utf16.count)), in: s)
        return s.unicodeScalars[..<i].count
    }
}

extension UIImage {
    /// As PNG, the right way up: PNG data drops which way a photo is turned, so it's drawn upright first.
    var uprightPNG: Data? {
        guard imageOrientation != .up else { return pngData() }
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        return UIGraphicsImageRenderer(size: size, format: format).pngData { _ in draw(in: CGRect(origin: .zero, size: size)) }
    }
}

/// A line of a text block, in UTF-16 offsets (`end` before its newline).
struct Line {
    let start: Int
    let end: Int
    let text: String

    init(_ s: String, at caret: Int) {
        let ns = s as NSString
        let range = ns.lineRange(for: NSRange(location: min(caret, ns.length), length: 0))
        var end = NSMaxRange(range)
        if end > range.location, ns.character(at: end - 1) == 10 { end -= 1 }
        start = range.location
        self.end = end
        text = ns.substring(with: NSRange(location: start, length: end - start))
    }

    /// The lines before it (nil: none).
    func above(_ s: String) -> String? { start > 0 ? (s as NSString).substring(to: start - 1) : nil }
    /// The lines after it (nil: none).
    func below(_ s: String) -> String? { end < (s as NSString).length ? (s as NSString).substring(from: end + 1) : nil }
}

// MARK: - How writing looks

enum PageStyle {
    /// Size, line height and weight for a block's style (the design's: 14 / 21, a heading 17 / 22 bold, a subheading 15 / 20 bold).
    static func metrics(_ style: PageBlock.Style?) -> (size: Double, line: Double, weight: UIFont.Weight) {
        switch style {
        case .heading: (D.heading, D.headingLine, .bold)
        case .subheading: (D.subheading, D.subheadingLine, .bold)
        default: (D.pageText, D.pageLine, .regular)
        }
    }

    /// The writing's font, in the theme's (rounded, serif, mono or the system's): UIKit's
    /// system font alone isn't the theme's.
    static func font(_ style: PageBlock.Style?, design: UIFontDescriptor.SystemDesign = .default) -> UIFont {
        let m = metrics(style)
        return UIFont.systemFont(ofSize: DetailFont.scaled(m.size), weight: m.weight).designed(design)
    }

    /// The distance from line to line.
    static func lineHeight(_ style: PageBlock.Style?) -> CGFloat { DetailFont.scaled(metrics(style).line) }

    static func base(_ style: PageBlock.Style?, swatch: Swatch) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        if style?.isList == true {
            // Lists: 29 in (a quote 12, beside its bar); items 2 apart.
            let indent = style == .quote ? D.quoteIndent : D.listIndent
            paragraph.firstLineHeadIndent = indent
            paragraph.headIndent = indent
            paragraph.paragraphSpacing = style == .quote ? 0 : 4
        } else {
            // Paragraphs written in one field (Return), as far apart as blocks are.
            paragraph.paragraphSpacing = D.paragraphGap
        }
        let f = font(style, design: swatch.appearance.font.systemDesign)
        paragraph.lineSpacing = max(0, lineHeight(style) - f.lineHeight)
        return [.font: f, .foregroundColor: UIColor(style == .quote ? swatch.fgSecondary : swatch.fgPrimary), .paragraphStyle: paragraph]
    }

    /// A text block drawn: its style, and its marks (bold, italic, code, underline).
    static func attributed(_ block: PageBlock, swatch: Swatch) -> NSAttributedString {
        let text = block.text ?? ""
        let out = NSMutableAttributedString(string: text, attributes: base(block.style, swatch: swatch))
        for mark in block.allMarks {
            guard let range = utf16Range(text, mark.start, mark.end) else { continue }
            out.enumerateAttribute(.font, in: range) { value, sub, _ in
                let design = swatch.appearance.font.systemDesign
                let f = (value as? UIFont) ?? font(block.style, design: design)
                switch mark.name {
                // Bold is 650 in the design: semibold on writing, bold on a heading (already bold).
                case .bold: out.addAttribute(.font, value: f.fontDescriptor.symbolicTraits.contains(.traitBold) ? f : UIFont.systemFont(ofSize: f.pointSize, weight: .semibold).designed(design), range: sub)
                case .italic: out.addAttribute(.font, value: f.adding(.traitItalic), range: sub)
                case .code:
                    out.addAttribute(.font, value: UIFont.monospacedSystemFont(ofSize: DetailFont.scaled(D.codeSize), weight: .regular), range: sub)
                    out.addAttribute(.backgroundColor, value: UIColor(swatch.fillBase), range: sub)
                case .underline:
                    out.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: sub)
                }
            }
        }
        // Addresses written in the text: the theme's colour, underlined, and a tap opens them.
        for link in TextLinks.find(in: text) {
            out.addAttributes([.foregroundColor: UIColor(swatch.link), .underlineStyle: NSUnderlineStyle.single.rawValue,
                               PageTextView.linkKey: link.url], range: link.range)
        }
        return out
    }

    /// What the field's look depends on besides its text (when it changes, the field is redrawn):
    /// its addresses too, so one typed (letters don't redraw the page) is a link at the next redraw.
    static func formatKey(_ block: PageBlock, swatch: Swatch) -> String {
        "\(swatch.appearance.font)/" + (block.style?.rawValue ?? "") + block.allMarks.map { "|\($0.name.rawValue):\($0.start)-\($0.end)" }.joined()
            + TextLinks.find(in: block.text ?? "").map { "|link:\($0.range.location)-\($0.range.length)" }.joined()
    }

    static func subtask(_ title: String, done: Bool, swatch: Swatch) -> NSAttributedString {
        var attrs = base(nil, swatch: swatch)
        if done {
            attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
            attrs[.foregroundColor] = UIColor(swatch.fgSecondary)
        }
        return NSAttributedString(string: title, attributes: attrs)
    }

    /// Unicode-scalar offsets in `s` as a UTF-16 range.
    static func utf16Range(_ s: String, _ start: Int, _ end: Int) -> NSRange? {
        let scalars = s.unicodeScalars
        guard start >= 0, end > start, end <= scalars.count else { return nil }
        let a = scalars.index(scalars.startIndex, offsetBy: start), b = scalars.index(scalars.startIndex, offsetBy: end)
        return NSRange(a..<b, in: s)
    }
}

extension UIFont {
    var bold: UIFont { adding(.traitBold) }

    /// The same font in another design (rounded, serif, mono), its size and weight kept.
    func designed(_ design: UIFontDescriptor.SystemDesign) -> UIFont {
        guard design != .default, let d = fontDescriptor.withDesign(design) else { return self }
        return UIFont(descriptor: d, size: pointSize)
    }

    func adding(_ trait: UIFontDescriptor.SymbolicTraits) -> UIFont {
        guard let d = fontDescriptor.withSymbolicTraits(fontDescriptor.symbolicTraits.union(trait)) else { return self }
        return UIFont(descriptor: d, size: pointSize)
    }
}

// MARK: - The field

/// What a page field tells its page.
struct PageFieldEvents {
    /// The text now, and the caret (UTF-16).
    var change: (String, Int) -> Void = { _, _ in }
    /// A key or paste about to change the text (the text before, the range, what's typed): false if the page took it.
    var shouldChange: (String, NSRange, String) -> Bool = { _, _, _ in true }
    /// Backspace with nothing selected (the text, the caret): true if the page took it.
    var backspace: (String, Int) -> Bool = { _, _ in false }
    var begin: () -> Void = {}
    var end: () -> Void = {}
    /// A block kind chosen from the keyboard's bar or the selection menu, with the caret (UTF-16).
    var block: (PageSlash.Item, Int) -> Void = { _, _ in }
    /// A picture or files pasted: true if the page took them (they go in as files).
    var paste: (UIPasteboard, String, Int) -> Bool = { _, _, _ in false }
}

/// A field of the page: a text view that grows with its text (no scrolling of
/// its own). It shows `attributed` unless what it holds is the same text and
/// look (so typing isn't disturbed); it takes the keyboard when the page's
/// `focus` names it.
struct PageField: UIViewRepresentable {
    /// Writing's padding above and below (the design's paragraphs: 4).
    static let inset: CGFloat = D.paragraphPadding
    let id: String
    let attributed: NSAttributedString
    /// The look besides the text (style, marks).
    let format: String
    let style: PageBlock.Style?
    let placeholder: String?
    let swatch: Swatch
    let editing: PageEditing
    var events: PageFieldEvents
    /// Above and below the words (writing's 5; a subtask in a group less).
    var padding: (top: CGFloat, bottom: CGFloat) = (PageField.inset, PageField.inset)

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> PageTextView {
        let view = PageTextView(usingTextLayoutManager: false)
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = UIEdgeInsets(top: padding.top, left: 0, bottom: padding.bottom, right: 0)
        view.textContainer.lineFragmentPadding = 0
        view.adjustsFontForContentSizeCategory = true
        view.smartQuotesType = .no
        view.smartDashesType = .no
        view.delegate = context.coordinator
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.attributedText = attributed
        context.coordinator.format = format
        return view
    }

    func updateUIView(_ view: PageTextView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        let inset = UIEdgeInsets(top: padding.top, left: 0, bottom: padding.bottom, right: 0)
        if view.textContainerInset != inset {
            view.textContainerInset = inset
            view.invalidateIntrinsicContentSize()
        }
        view.tintColor = UIColor(swatch.link)
        view.style = style
        view.markerColor = UIColor(style == .quote ? swatch.fillBase : swatch.fgSecondary)
        view.placeholder = placeholder
        view.placeholderColor = UIColor(swatch.fgTertiary)
        view.onBackspace = { [weak coordinator] view in coordinator?.backspace(view) ?? false }
        view.onPaste = { [weak coordinator, weak view] pasteboard in
            guard let coordinator, let view else { return false }
            let selection = view.selectedRange
            guard coordinator.parent.events.paste(pasteboard, view.text, selection.location + selection.length) else { return false }
            coordinator.showPage(view)
            return true
        }
        view.onBlock = { [weak coordinator, weak view] item, caret in
            coordinator?.parent.events.block(item, caret)
            if let view { coordinator?.showPage(view) }
        }
        view.accessibilityLabel = style.flatMap { s in PageSlash.Item.allCases.first { $0.style == s }?.title }
        if view.markedTextRange == nil, view.text != attributed.string || coordinator.format != format {
            let selection = view.selectedRange
            view.attributedText = attributed
            coordinator.format = format
            if view.isFirstResponder {
                view.selectedRange = NSRange(location: min(selection.location, attributed.length), length: 0)
            }
            view.invalidateIntrinsicContentSize()
        }
        view.typingAttributes = PageStyle.base(style, swatch: swatch)
        view.setNeedsDisplay()
        if let focus = editing.focus, focus.id == id {
            DispatchQueue.main.async {
                // Only once: a focus already used (keys typed since) must not move the caret back.
                guard editing.focus == focus else { return }
                if !view.isFirstResponder { view.becomeFirstResponder() }
                view.selectedRange = NSRange(location: min(focus.caret, view.attributedText.length), length: 0)
                editing.focus = nil
                // Keys typed while the keyboard was held for this field go in now, as typed here.
                KeyboardHandoff.deliver(to: view)
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView view: PageTextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 320
        let fitted = view.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: max(fitted.height, PageStyle.lineHeight(style) + padding.top + padding.bottom))
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: PageField
        var format = ""

        init(_ parent: PageField) { self.parent = parent }

        func textViewDidBeginEditing(_ view: UITextView) { parent.events.begin() }

        func textViewDidChange(_ view: UITextView) {
            parent.events.change(view.text, view.selectedRange.location)
            view.invalidateIntrinsicContentSize()
            view.setNeedsDisplay()
        }

        func textViewDidEndEditing(_ view: UITextView) { parent.events.end() }

        func textView(_ view: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            let allowed = parent.events.shouldChange(view.text, range, text)
            if !allowed { showPage(view) }
            return allowed
        }

        /// After the page changed this field's block itself (Return, the bar, the menu): the field
        /// shows what the page holds now, before the page redraws, so keys typed meanwhile go
        /// where the page put the caret (not into the old words).
        func showPage(_ view: UITextView) {
            let editing = parent.editing
            guard let id = parent.id == PageEditing.endID ? editing.bornHere : parent.id,
                  let block = editing.block(id) else { return }
            let key = PageStyle.formatKey(block, swatch: parent.swatch)
            guard view.text != (block.text ?? "") || format != key else { return }
            view.attributedText = PageStyle.attributed(block, swatch: parent.swatch)
            view.typingAttributes = PageStyle.base(block.style, swatch: parent.swatch)
            (view as? PageTextView)?.style = block.style
            format = key
            if let focus = editing.focus, focus.id == id {
                view.selectedRange = NSRange(location: min(focus.caret, view.attributedText.length), length: 0)
                editing.focus = nil
            }
            view.invalidateIntrinsicContentSize()
        }

        /// The selection's menu: Cut, Copy and the rest, then what the line can become.
        func textView(_ view: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
            let blocks = PageSlash.barItems.filter { ![.link, .photo, .file].contains($0) }.map { item in
                UIAction(title: item.title, image: UIImage.icon(item.symbol)) { [weak self, weak view] _ in
                    self?.parent.events.block(item, range.location)
                    if let view { self?.showPage(view) }
                }
            }
            return UIMenu(children: suggestedActions + [UIMenu(options: .displayInline, children: blocks)])
        }

        /// Backspace: the page's rules first (PageKeys), then a selected block is deleted.
        func backspace(_ view: UITextView) -> Bool {
            if view.selectedRange.length == 0, parent.events.backspace(view.text, view.selectedRange.location) {
                showPage(view)
                return true
            }
            return parent.editing.deleteSelected()
        }
    }
}

/// The page's text view: Backspace goes to the page first, and a list's
/// bullets or numbers, a quote's bar and the placeholder are drawn beside the text.
final class PageTextView: UITextView, UIGestureRecognizerDelegate {
    /// An address written in the text (TextLinks): its URL.
    static let linkKey = NSAttributedString.Key("wxLink")
    var onBackspace: ((UITextView) -> Bool)?
    /// A block kind chosen from the bar above the keyboard, with the caret.
    var onBlock: ((PageSlash.Item, Int) -> Void)?
    /// A paste: true if the page took it as a picture or files (else it's typed).
    var onPaste: ((UIPasteboard) -> Bool)?

    override func paste(_ sender: Any?) {
        if onPaste?(Session.pasteboard) == true { return }
        super.paste(sender)
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        // A picture alone (no text) can still be pasted: it goes in as a file.
        if action == #selector(paste(_:)), Session.pasteboard.hasImages || Session.pasteboard.hasURLs { return true }
        return super.canPerformAction(action, withSender: sender)
    }

    /// Above the keyboard, as Notes' bar: a glass capsule of what the line can become (a subtask,
    /// a heading, a list…) and a link, photo or file, one tap each (without typing "/"),
    /// scrolling inside the capsule; beside it the × that puts the keyboard away. Both are the
    /// bottom bars' 48 and sit where the list's add field does (D.navSideAboveKeyboard in, D.navAboveKeyboard up).
    private lazy var blockBar: UIView = {
        let side = D.navSideAboveKeyboard, gap = D.navGap, control = D.navControl, below = D.navAboveKeyboard
        let bar = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: control + 2 * below))
        bar.backgroundColor = .clear
        let capsule = UIVisualEffectView(effect: UIGlassEffect())
        capsule.translatesAutoresizingMaskIntoConstraints = false
        capsule.cornerConfiguration = .capsule()
        capsule.accessibilityIdentifier = "page-bar"
        let scroll = UIScrollView()
        scroll.showsHorizontalScrollIndicator = false
        // Clipped to the capsule's shape: the glass doesn't clip what's in it, so icons scrolled
        // to its ends would show past its round ends.
        scroll.layer.cornerRadius = control / 2
        scroll.clipsToBounds = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        let stack = UIStackView()
        stack.axis = .horizontal
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false
        for item in PageSlash.barItems {
            var config = UIButton.Configuration.plain()
            config.image = UIImage.icon(item.symbol)
            config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)
            config.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8)
            let button = UIButton(configuration: config, primaryAction: UIAction { [weak self] _ in
                guard let self else { return }
                self.onBlock?(item, self.selectedRange.location)
            })
            button.tintColor = tintColor
            button.accessibilityLabel = item.title
            button.accessibilityIdentifier = "bar:" + item.title
            button.widthAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            stack.addArrangedSubview(button)
        }
        scroll.addSubview(stack)
        capsule.contentView.addSubview(scroll)
        bar.addSubview(capsule)
        // The ×: a 48 glass circle.
        let close = UIVisualEffectView(effect: UIGlassEffect(style: .regular))
        (close.effect as? UIGlassEffect)?.isInteractive = true
        close.translatesAutoresizingMaskIntoConstraints = false
        close.cornerConfiguration = .capsule()
        var x = UIButton.Configuration.plain()
        x.image = UIImage.icon("xmark")
        x.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 19, weight: .semibold)
        let stop = UIButton(configuration: x, primaryAction: UIAction { [weak self] _ in _ = self?.resignFirstResponder() })
        stop.tintColor = tintColor
        stop.accessibilityLabel = "Stop writing"
        stop.accessibilityIdentifier = "page-stop-writing"
        stop.translatesAutoresizingMaskIntoConstraints = false
        close.contentView.addSubview(stop)
        bar.addSubview(close)
        NSLayoutConstraint.activate([
            capsule.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: side),
            capsule.trailingAnchor.constraint(equalTo: close.leadingAnchor, constant: -gap),
            capsule.bottomAnchor.constraint(equalTo: bar.bottomAnchor, constant: -below),
            capsule.heightAnchor.constraint(equalToConstant: control),
            close.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -side),
            close.bottomAnchor.constraint(equalTo: capsule.bottomAnchor),
            close.widthAnchor.constraint(equalToConstant: control),
            close.heightAnchor.constraint(equalToConstant: control),
            stop.leadingAnchor.constraint(equalTo: close.contentView.leadingAnchor),
            stop.trailingAnchor.constraint(equalTo: close.contentView.trailingAnchor),
            stop.topAnchor.constraint(equalTo: close.contentView.topAnchor),
            stop.bottomAnchor.constraint(equalTo: close.contentView.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: capsule.contentView.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: capsule.contentView.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: capsule.contentView.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: capsule.contentView.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -8),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            stack.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
        ])
        blockButtons = stack.arrangedSubviews + [stop]
        return bar
    }()

    /// The bar's buttons, tinted with the text view.
    private var blockButtons: [UIView] = []

    override var inputAccessoryView: UIView? {
        get {
            // In the page's colour (the caret's), as the other bars' controls.
            let bar = blockBar
            tintBar()
            return bar
        }
        set {}
    }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        _ = blockBar
        tintBar()
    }

    /// The bar's buttons in the page's colour (on glass, a button's own tint isn't enough: its
    /// configuration's colour is set too).
    private func tintBar() {
        for case let button as UIButton in blockButtons {
            button.tintColor = tintColor
            button.configuration?.baseForegroundColor = tintColor
        }
    }

    /// A tap on a link while not writing here opens it (instead of starting to write);
    /// writing, a tap places the caret as usual.
    private lazy var linkTap: UITapGestureRecognizer = {
        let tap = UITapGestureRecognizer(target: self, action: #selector(openLink(_:)))
        tap.delegate = self
        return tap
    }()

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil, !(gestureRecognizers ?? []).contains(linkTap) { addGestureRecognizer(linkTap) }
    }

    /// The link at this point of the view, if a character of one is there.
    func link(at point: CGPoint) -> URL? {
        guard textStorage.length > 0 else { return nil }
        let inContainer = CGPoint(x: point.x - textContainerInset.left, y: point.y - textContainerInset.top)
        let glyph = layoutManager.glyphIndex(for: inContainer, in: textContainer)
        guard layoutManager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: textContainer).contains(inContainer) else { return nil }
        let index = layoutManager.characterIndexForGlyph(at: glyph)
        return index < textStorage.length ? textStorage.attribute(Self.linkKey, at: index, effectiveRange: nil) as? URL : nil
    }

    override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard recognizer === linkTap else { return super.gestureRecognizerShouldBegin(recognizer) }
        return !isFirstResponder && link(at: recognizer.location(in: self)) != nil
    }

    // The text view's own taps (which start writing) wait to see if this was a link.
    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        recognizer === linkTap && other.view === self
    }

    @objc private func openLink(_ tap: UITapGestureRecognizer) {
        guard let url = link(at: tap.location(in: self)) else { return }
        UIApplication.shared.open(url)
    }
    var style: PageBlock.Style?
    var markerColor: UIColor = .secondaryLabel
    var placeholder: String?
    var placeholderColor: UIColor = .secondaryLabel

    override func deleteBackward() {
        if onBackspace?(self) == true { return }
        super.deleteBackward()
    }

    /// The caret as tall as the words, as in Notes: TextKit gives it the whole line, with the
    /// space between lines and paragraphs under the words, which hangs far below them.
    override func caretRect(for position: UITextPosition) -> CGRect {
        var rect = super.caretRect(for: position)
        let offset = self.offset(from: beginningOfDocument, to: position)
        let font = (offset > 0 && offset <= textStorage.length ? textStorage.attribute(.font, at: offset - 1, effectiveRange: nil) as? UIFont : nil)
            ?? typingAttributes[.font] as? UIFont ?? self.font
        if let font { rect.size.height = min(rect.height, ceil(font.lineHeight)) }
        return rect
    }

    override func draw(_ rect: CGRect) {
        super.draw(rect)
        let ns = text as NSString
        if ns.length == 0, let placeholder {
            let attrs: [NSAttributedString.Key: Any] = [.font: font ?? UIFont.preferredFont(forTextStyle: .body), .foregroundColor: placeholderColor]
            (placeholder as NSString).draw(in: bounds.inset(by: textContainerInset), withAttributes: attrs)
        }
        guard let style, style.isList else { return }
        if style == .quote {
            // A 3-wide bar in c.muted, the text 12 in.
            markerColor.setFill()
            UIBezierPath(roundedRect: CGRect(x: 0, y: textContainerInset.top, width: D.quoteBar, height: bounds.height - textContainerInset.top - textContainerInset.bottom), cornerRadius: D.quoteBar / 2).fill()
            return
        }
        let markerFont = font ?? PageStyle.font(nil)
        let attrs: [NSAttributedString.Key: Any] = [.font: markerFont, .foregroundColor: markerColor]
        var number = 1
        var location = 0
        repeat {
            let line = ns.lineRange(for: NSRange(location: location, length: 0))
            let glyph = layoutManager.glyphIndexForCharacter(at: min(location, max(0, ns.length - 1)))
            var frame = ns.length == 0 ? CGRect(x: 0, y: 0, width: 0, height: markerFont.lineHeight) : layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            if location >= ns.length, ns.length > 0 { frame = layoutManager.extraLineFragmentRect }
            let marker = style == .bullet ? "•" : "\(number)."
            (marker as NSString).draw(at: CGPoint(x: 8, y: frame.minY + textContainerInset.top), withAttributes: attrs)
            number += 1
            // The empty line after a final newline is drawn once, then that's all.
            if location >= ns.length { break }
            location = NSMaxRange(line)
        } while location < ns.length || (location == ns.length && ns.character(at: ns.length - 1) == 10)
    }
}

/// Keeps the keyboard up while the page moves it from one field to another that isn't drawn
/// yet (Return in a subtask starts the next one): an unseen field holds it, with the same bar
/// above it, until the new field takes it (or, if none does, it lets go a moment later).
@MainActor enum KeyboardHandoff {
    final class Holder: UITextView {
        var bar: UIView?
        override var inputAccessoryView: UIView? { get { bar } set { bar = newValue } }
    }
    static let holder: Holder = {
        let view = Holder(frame: CGRect(x: -100, y: -100, width: 1, height: 1))
        view.alpha = 0
        view.isAccessibilityElement = false
        return view
    }()

    static func hold() {
        guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first,
              let current = firstResponder(in: window) as? UITextView, current !== holder else { return }
        holder.bar = current.inputAccessoryView
        holder.keyboardType = current.keyboardType
        holder.keyboardAppearance = current.keyboardAppearance
        holder.autocapitalizationType = current.autocapitalizationType
        holder.autocorrectionType = current.autocorrectionType
        holder.returnKeyType = current.returnKeyType
        if holder.window !== window { window.addSubview(holder) }
        holder.text = ""
        holder.becomeFirstResponder()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            if holder.isFirstResponder { holder.resignFirstResponder() }
            if !holder.isFirstResponder { holder.bar = nil }
        }
    }

    /// What was typed into the holder meanwhile, typed into the field that took the keyboard.
    static func deliver(to view: UITextView) {
        let typed = holder.text ?? ""
        holder.text = ""
        guard !typed.isEmpty, view.isFirstResponder else { return }
        for ch in typed { view.insertText(String(ch)) }
    }

    static func firstResponder(in view: UIView) -> UIView? {
        if view.isFirstResponder { return view }
        for sub in view.subviews { if let found = firstResponder(in: sub) { return found } }
        return nil
    }
}

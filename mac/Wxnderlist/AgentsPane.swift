import AppKit
import WxCore

/// Settings ▸ Agents, the same page as on the web and the iPhone (docs/your-claude.md): down the
/// left "Acting as you" (apps signed in as you) then "Agents" (yours), then Add Agent; beside it
/// the one chosen. Drawn from `Agents` (the server's answer), this window's `AgentsPaneSession`
/// (what's chosen, shown once, confirmations in place, errors) and `AgentsDirectory`'s rules.
/// No alerts or sheets: everything happens in the pane.
@MainActor
final class AgentsPaneController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    static let size = NSSize(width: 760, height: 520)
    static let sidebarWidth: CGFloat = 200
    static let detailWidth: CGFloat = 470

    /// A row down the left: a heading, a line when a group is empty, an app or agent
    /// (its name and a line under it), and Add Agent last.
    enum SidebarRow: Equatable {
        case header(String), note(String), item(AgentsItem, String, String), add
    }

    let model: AppModel
    var session = AgentsPaneSession()
    private(set) var rows: [SidebarRow] = []
    let table = NSTableView()
    let detail = NSStackView()
    private let detailScroll = NSScrollView()
    /// Drawing selects the chosen row: that isn't a choice.
    private var drawing = false
    /// What the detail was last drawn from: redrawn only when it changes (a name being typed stays).
    private var drawnKey: String?
    /// The detail's controls the checks read (bin/mac-check), by what they are.
    private(set) var parts: [String: NSView] = [:]
    let nameField = NSTextField(string: "")

    init(model: AppModel) {
        self.model = model
        super.init(nibName: nil, bundle: nil)
        title = String(localized: "Agents")
    }

    required init?(coder: NSCoder) { fatalError() }

    var work: Agents? { Agents.shared }
    var directory: AgentsDirectory { AgentsDirectory(agents: work?.agents, connections: work?.connections) }
    var showing: AgentsItem { directory.showing(session.chosen) }
    var chosenAgent: Agent? { if case .agent(let id) = showing { directory.agent(id) } else { nil } }
    var chosenApp: MCPConnections.App? { if case .app(let id) = showing { directory.app(id) } else { nil } }
    var folders: [(id: String, title: String)] { (try? model.store.foldersForAgents(me: model.me)) ?? [] }

    override func loadView() {
        let root = NSView(frame: NSRect(origin: .zero, size: Self.size))
        let column = NSTableColumn(identifier: .init("name"))
        table.addTableColumn(column)
        table.headerView = nil
        table.style = .inset
        table.rowHeight = 24
        table.backgroundColor = .clear
        table.dataSource = self
        table.delegate = self
        table.allowsEmptySelection = true
        table.setAccessibilityLabel(String(localized: "Agents and apps"))
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.translatesAutoresizingMaskIntoConstraints = false

        detail.orientation = .vertical
        detail.alignment = .leading
        detail.spacing = 12
        detail.edgeInsets = NSEdgeInsets(top: 20, left: 24, bottom: 24, right: 24)
        detail.translatesAutoresizingMaskIntoConstraints = false
        let flipped = FlippedView()
        flipped.translatesAutoresizingMaskIntoConstraints = false
        flipped.addSubview(detail)
        detailScroll.documentView = flipped
        detailScroll.hasVerticalScroller = true
        detailScroll.drawsBackground = false
        detailScroll.translatesAutoresizingMaskIntoConstraints = false

        let divider = NSBox()
        divider.boxType = .separator
        divider.translatesAutoresizingMaskIntoConstraints = false
        for v in [scroll, divider, detailScroll] as [NSView] { root.addSubview(v) }
        NSLayoutConstraint.activate([
            // Its size comes from inside (as the other panes' does): the list's height and the detail's width.
            scroll.heightAnchor.constraint(equalToConstant: Self.size.height - 24),
            scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -12),
            detailScroll.widthAnchor.constraint(equalToConstant: Self.size.width - Self.sidebarWidth - 25),
            scroll.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            scroll.widthAnchor.constraint(equalToConstant: Self.sidebarWidth),
            divider.topAnchor.constraint(equalTo: root.topAnchor),
            divider.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            divider.leadingAnchor.constraint(equalTo: scroll.trailingAnchor, constant: 12),
            detailScroll.topAnchor.constraint(equalTo: root.topAnchor),
            detailScroll.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            detailScroll.leadingAnchor.constraint(equalTo: divider.trailingAnchor),
            detailScroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            flipped.leadingAnchor.constraint(equalTo: detailScroll.contentView.leadingAnchor),
            flipped.trailingAnchor.constraint(equalTo: detailScroll.contentView.trailingAnchor),
            flipped.topAnchor.constraint(equalTo: detailScroll.contentView.topAnchor),
            detail.topAnchor.constraint(equalTo: flipped.topAnchor),
            detail.leadingAnchor.constraint(equalTo: flipped.leadingAnchor),
            detail.trailingAnchor.constraint(equalTo: flipped.trailingAnchor),
            detail.bottomAnchor.constraint(equalTo: flipped.bottomAnchor),
        ])
        // The agent's name, drawn as its title; click it to rename.
        nameField.target = self
        nameField.action = #selector(renamed(_:))
        nameField.font = .systemFont(ofSize: 22, weight: .bold)
        nameField.isBordered = false
        nameField.drawsBackground = false
        nameField.focusRingType = .none
        nameField.setAccessibilityLabel(String(localized: "Agent name"))
        nameField.widthAnchor.constraint(equalToConstant: 320).isActive = true
        view = root
        preferredContentSize = Self.size
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        reload()
    }

    // MARK: Drawing

    func reload() {
        guard isViewLoaded else { return }
        let directory = self.directory
        let showing = directory.showing(session.chosen)
        drawSidebar(directory, showing)
        drawDetail(directory, showing)
    }

    private func drawSidebar(_ d: AgentsDirectory, _ showing: AgentsItem) {
        drawing = true
        defer { drawing = false }
        func t(_ s: String) -> String { String(localized: String.LocalizationValue(s)) }
        var next: [SidebarRow] = [.header(t(AgentsDirectory.actingAsYou))]
        next += d.apps.isEmpty ? [.note(t(AgentsDirectory.noApps))] : d.apps.map { .item(.app($0.id), $0.name, AgentsDirectory.used($0.lastUsedAt)) }
        next.append(.header(t(AgentsDirectory.agentsTitle)))
        next += d.agents.isEmpty ? [.note(t(AgentsDirectory.noAgents))] : d.agents.map { .item(.agent($0.id), $0.name, AgentsDirectory.whereLine($0)) }
        next.append(.add)
        if next != rows {
            rows = next
            table.reloadData()
        }
        let row = rows.firstIndex {
            switch $0 {
            case .item(let item, _, _): item == showing
            case .add: showing == .add
            default: false
            }
        }
        if table.selectedRow != row ?? -1 {
            if let row { table.selectRowIndexes([row], byExtendingSelection: false) } else { table.deselectAll(nil) }
        }
    }

    /// The detail, made again from state whenever what it shows changes (not while a name is being typed).
    private func drawDetail(_ d: AgentsDirectory, _ showing: AgentsItem) {
        let key = String(describing: (showing, session, d, folders.map(\.id)))
        if key == drawnKey { return }
        if nameField.currentEditor() != nil, case .agent(let id) = showing, drawnKey?.contains(id) == true { return }
        drawnKey = key
        parts = [:]
        for v in detail.arrangedSubviews { v.removeFromSuperview() }
        switch showing {
        case .add: drawAdd()
        case .app(let id): if let app = d.app(id) { drawApp(app) }
        case .agent(let id): if let agent = d.agent(id) { drawAgent(agent, d) }
        }
    }

    private func add(_ view: NSView, _ part: String? = nil) {
        detail.addArrangedSubview(view)
        if let part { parts[part] = view }
    }

    private func heading(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: NSFont.systemFontSize + 1, weight: .semibold)
        return label
    }

    private func title(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 22, weight: .bold)
        return label
    }

    /// A button drawn as red text (Disconnect, Revoke, Delete…).
    private func destructive(_ title: String, _ action: Selector, tag: String? = nil) -> NSButton {
        let b = NSButton(title: title, target: self, action: action)
        b.isBordered = false
        b.attributedTitle = NSAttributedString(string: title, attributes: [.foregroundColor: NSColor.systemRed, .font: NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)])
        if let tag { b.identifier = .init(tag) }
        return b
    }

    /// A rounded card holding views in a column, as wide as the detail.
    private func card(_ views: [NSView]) -> NSView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
        stack.wantsLayer = true
        stack.layer?.cornerRadius = 10
        stack.layer?.borderWidth = 1
        stack.layer?.borderColor = NSColor.separatorColor.cgColor
        stack.layer?.backgroundColor = NSColor.quaternaryLabelColor.withAlphaComponent(0.05).cgColor
        stack.widthAnchor.constraint(equalToConstant: Self.detailWidth).isActive = true
        return stack
    }

    /// A line in a card: views on the left, and one on the right.
    private func spread(_ left: [NSView], _ right: NSView) -> NSStackView {
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let stack = row(left + [spacer, right])
        stack.widthAnchor.constraint(equalToConstant: Self.detailWidth - 28).isActive = true
        return stack
    }

    /// An app's initial in a circle, or an agent's face (its hexagon, eyes still: AgentAvatar).
    static func icon(_ item: AgentsItem, name: String, size: CGFloat, color: AgentColor? = nil) -> NSView {
        if case .agent(let id) = item {
            let face = NSImageView(image: AgentFaceDrawing.image(color ?? AgentColor.of(key: nil, id: id), size: size, dark: Palette.systemDark))
            face.translatesAutoresizingMaskIntoConstraints = false
            face.widthAnchor.constraint(equalToConstant: size).isActive = true
            face.heightAnchor.constraint(equalToConstant: size).isActive = true
            return face
        }
        let view = NSView()
        view.wantsLayer = true
        view.translatesAutoresizingMaskIntoConstraints = false
        view.widthAnchor.constraint(equalToConstant: size).isActive = true
        view.heightAnchor.constraint(equalToConstant: size).isActive = true
        let glyph: NSView
        switch item {
        case .agent:
            return view
        case .app, .add:
            view.layer?.cornerRadius = size / 2
            view.layer?.backgroundColor = NSColor.secondaryLabelColor.withAlphaComponent(0.15).cgColor
            let label = NSTextField(labelWithString: String(name.prefix(1)).uppercased())
            label.font = .systemFont(ofSize: size * 0.42, weight: .semibold)
            label.textColor = .secondaryLabelColor
            glyph = label
        }
        glyph.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(glyph)
        NSLayoutConstraint.activate([glyph.centerXAnchor.constraint(equalTo: view.centerXAnchor), glyph.centerYAnchor.constraint(equalTo: view.centerYAnchor)])
        return view
    }

    private func note(_ text: String, color: NSColor = .secondaryLabelColor) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        label.textColor = color
        label.preferredMaxLayoutWidth = Self.detailWidth
        label.widthAnchor.constraint(lessThanOrEqualToConstant: Self.detailWidth).isActive = true
        return label
    }

    private func error(_ control: AgentsPaneSession.Control, _ id: String = "") {
        if let message = session.error(control, id) { add(note(message, color: .systemRed), "error.\(control.rawValue)") }
    }

    private func button(_ title: String, _ action: Selector, tag: String? = nil) -> NSButton {
        let b = NSButton(title: title, target: self, action: action)
        if let tag { b.identifier = .init(tag) }
        return b
    }

    private func row(_ views: [NSView]) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .horizontal
        stack.spacing = 8
        return stack
    }

    /// Text to read and copy (a prompt, a token, the address): selectable, monospaced, wrapping.
    private func copyable(_ text: String, part: String) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        field.isSelectable = true
        field.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        field.preferredMaxLayoutWidth = Self.detailWidth
        field.widthAnchor.constraint(lessThanOrEqualToConstant: Self.detailWidth).isActive = true
        parts[part] = field
        return field
    }

    private func drawAdd() {
        add(title(String(localized: "Add an agent")))
        var cards: [NSView] = []
        for kind in AddAgentKind.allCases {
            let card = NSButton(title: "", target: self, action: #selector(kindPicked(_:)))
            card.isBordered = false
            card.identifier = .init(kind.rawValue)
            let chosen = session.addKind == kind
            card.wantsLayer = true
            card.layer?.cornerRadius = 10
            card.layer?.borderWidth = chosen ? 2 : 1
            card.layer?.borderColor = (chosen ? NSColor.controlAccentColor : NSColor.separatorColor).cgColor
            card.layer?.backgroundColor = (chosen ? NSColor.controlAccentColor.withAlphaComponent(0.08) : NSColor.clear).cgColor
            let paragraph = NSMutableParagraphStyle()
            paragraph.paragraphSpacing = 4
            paragraph.firstLineHeadIndent = 14
            paragraph.headIndent = 14
            paragraph.tailIndent = -14
            let text = NSMutableAttributedString(string: String(localized: String.LocalizationValue(kind.title)) + "\n",
                                                 attributes: [.font: NSFont.systemFont(ofSize: NSFont.systemFontSize + 1, weight: .semibold), .paragraphStyle: paragraph])
            text.append(NSAttributedString(string: String(localized: String.LocalizationValue(kind.detail)),
                                           attributes: [.font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: paragraph]))
            card.attributedTitle = text
            card.alignment = .left
            (card.cell as? NSButtonCell)?.wraps = true
            card.widthAnchor.constraint(equalToConstant: (Self.detailWidth - 12) / 2).isActive = true
            card.heightAnchor.constraint(equalToConstant: 84).isActive = true
            card.setAccessibilityLabel(String(localized: String.LocalizationValue(kind.title)))
            cards.append(card)
            parts["card.\(kind.rawValue)"] = card
        }
        let pair = row(cards)
        pair.spacing = 12
        add(pair)
        switch session.addKind {
        case .actsAsYou?:
            add(note(String(localized: String.LocalizationValue(AddAgentKind.actsAsYouSteps))))
            let address = work?.connections?.url ?? String(localized: "Needs a connection")
            let copy = button(String(localized: "Copy Address"), #selector(copyAddress))
            let line = row([copyable(address, part: "address"), NSView(), copy])
            line.widthAnchor.constraint(equalToConstant: Self.detailWidth).isActive = true
            add(line)
            for vendor in AddAgentKind.vendors {
                add(row([link(String(localized: String.LocalizationValue(vendor.title)), vendor.url), note(String(localized: String.LocalizationValue(vendor.hint)))]), "vendor.\(vendor.url)")
            }
        case .agent?:
            let name = NSTextField(string: "")
            name.placeholderString = String(localized: "Name (like Claude)")
            name.widthAnchor.constraint(equalToConstant: 280).isActive = true
            name.setAccessibilityLabel(String(localized: "The new agent's name"))
            parts["newName"] = name
            add(name)
            for f in folders {
                let box = NSButton(checkboxWithTitle: f.title, target: nil, action: nil)
                box.identifier = .init(f.id)
                add(box, "folder.\(f.id)")
            }
            error(.add)
            let make = button(String(localized: "Make Agent"), #selector(makePressed))
            make.keyEquivalent = "\r"
            add(make, "make")
        case nil:
            break
        }
    }

    private func drawApp(_ app: MCPConnections.App) {
        let who = NSStackView(views: [heading(app.name), note(AgentsDirectory.used(app.lastUsedAt))])
        who.orientation = .vertical
        who.alignment = .leading
        who.spacing = 2
        parts["appName"] = who
        let top: NSStackView
        if session.confirming(app.id) == .disconnect {
            let yes = destructive(String(localized: "Disconnect"), #selector(confirmDisconnect))
            top = spread([Self.icon(.app(app.id), name: app.name, size: 40), who], row([button(String(localized: "Cancel"), #selector(cancelConfirm)), yes]))
            parts["confirmDisconnect"] = yes
        } else {
            top = spread([Self.icon(.app(app.id), name: app.name, size: 40), who], destructive(String(localized: "Disconnect"), #selector(disconnectPressed)))
            parts["disconnect"] = top
        }
        let mode = NSSegmentedControl(labels: [String(localized: "Read only"), String(localized: "Read and write")], trackingMode: .selectOne, target: self, action: #selector(modePicked(_:)))
        mode.selectedSegment = app.canWrite ? 1 : 0
        // Writing comes back only by connecting again (the app asks for it).
        mode.setEnabled(app.canWrite, forSegment: 1)
        parts["mode"] = mode
        var views: [NSView] = [top, mode]
        if session.confirming(app.id) == .disconnect {
            views.append(note(String(localized: "Disconnect \(app.name)? It stops working until you connect it again."), color: .labelColor))
        }
        if let message = session.error(.app, app.id) { views.append(note(message, color: .systemRed)); parts["error.app"] = views.last }
        add(card(views))
    }

    private func drawAgent(_ agent: Agent, _ d: AgentsDirectory) {
        if nameField.currentEditor() == nil { nameField.stringValue = agent.name }
        let pickup = NSPopUpButton()
        for (title, value) in [(String(localized: "Takes work from you"), Agent.PickupFrom.owner), (String(localized: "Takes work from anyone in its lists"), .anyone)] {
            pickup.addItem(withTitle: title)
            pickup.lastItem?.representedObject = value.rawValue
        }
        pickup.selectItem(at: agent.pickupFrom == .anyone ? 1 : 0)
        pickup.target = self
        pickup.action = #selector(pickupPicked(_:))
        pickup.isBordered = false
        pickup.controlSize = .small
        parts["pickup"] = pickup
        let who = NSStackView(views: [nameField, pickup])
        who.orientation = .vertical
        who.alignment = .leading
        who.spacing = 0
        add(row([Self.icon(.agent(agent.id), name: agent.name, size: 52, color: agent.color), who]), "name")
        error(.name, agent.id)
        error(.pickup, agent.id)

        // Its colour: everyone sharing a list with it sees its hexagon in it. The chosen one has eyes.
        add(heading(String(localized: "Colour")))
        let swatches = AgentColor.allCases.map { color in
            let chosen = color == agent.color
            let button = NSButton(image: AgentFaceDrawing.image(color, size: 26, dark: Palette.systemDark, eyes: chosen), target: self, action: #selector(colorPicked(_:)))
            button.isBordered = false
            button.imagePosition = .imageOnly
            button.identifier = .init(color.rawValue)
            button.setButtonType(.toggle)
            button.state = chosen ? .on : .off
            button.toolTip = color.name
            button.setAccessibilityLabel(color.name)
            button.setAccessibilityRole(.radioButton)
            button.setAccessibilityValue(chosen ? 1 : 0)
            button.widthAnchor.constraint(equalToConstant: 30).isActive = true
            button.heightAnchor.constraint(equalToConstant: 30).isActive = true
            return button
        }
        let colours = row(swatches)
        colours.spacing = 6
        add(colours, "colors")
        error(.color, agent.id)

        add(heading(String(localized: "Folders")))
        let fs = folders
        if fs.isEmpty { add(note(String(localized: String.LocalizationValue(AgentsDirectory.nowhere))), "nowhere") }
        for f in fs {
            let box = NSButton(checkboxWithTitle: f.title, target: self, action: #selector(folderTicked(_:)))
            box.identifier = .init(f.id)
            box.state = AgentsDirectory.worksIn(agent, folder: f.id) ? .on : .off
            add(box, "folder.\(f.id)")
        }
        let lists = AgentsDirectory.lists(agent)
        if !lists.isEmpty { add(note(String(localized: "Also on \(lists.joined(separator: ", ")).")), "lists") }
        error(.folder, agent.id)

        add(heading(String(localized: "Connected")))
        let connections = d.connections(signedInAs: agent.id)
        if agent.signIns.isEmpty && connections.isEmpty { add(note(String(localized: "Nothing yet.")), "nothingSignedIn") }
        for s in agent.signIns {
            add(connected(s.name, AgentsDirectory.used(s.lastUsedAt), destructive(String(localized: "Revoke"), #selector(signOutPressed(_:)), tag: s.id)), "signIn.\(s.id)")
        }
        for c in connections {
            add(connected(c.name, AgentsDirectory.used(c.lastUsedAt), destructive(String(localized: "Disconnect"), #selector(disconnectAgentApp(_:)), tag: c.id)), "connection.\(c.id)")
        }
        error(.signIn, agent.id)

        // Setup prompt: the one prompt to paste into an agent; and a token for one that can't sign in.
        let setupOpen = session.isOpen(.setup, agent.id)
        add(disclosure(String(localized: String.LocalizationValue(AddAgentKind.setupPrompt)), open: setupOpen, which: .setup), "setupToggle")
        if setupOpen {
            add(note(String(localized: String.LocalizationValue(AddAgentKind.setupNote))))
            if let prompt = agent.codePrompt {
                add(copyable(prompt, part: "prompt"))
                add(button(String(localized: "Copy Prompt"), #selector(copyPrompt)), "copyPrompt")
            }
            if let token = session.shown(agent.id).token {
                add(row([copyable(token, part: "token"), button(String(localized: "Copy"), #selector(copyToken))]))
                add(note(String(localized: "Shown only now: it goes when you close Settings.")))
            } else {
                let more = NSButton(title: String(localized: "It can't sign in? Make a token instead"), target: self, action: #selector(newTokenPressed))
                more.isBordered = false
                more.attributedTitle = NSAttributedString(string: more.title, attributes: [.foregroundColor: NSColor.linkColor, .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)])
                add(more, "newToken")
            }
            error(.token, agent.id)
        }
        if let copied = session.shown(agent.id).copied { add(note(copied), "copied") }

        if session.confirming(agent.id) == .delete {
            add(note(String(localized: "Delete \(agent.name)? It leaves every list it's on, and everything signed in as it stops working. Its comments stay."), color: .labelColor), "confirmDelete")
            add(row([button(String(localized: "Cancel"), #selector(cancelConfirm)), destructive(String(localized: "Delete"), #selector(confirmDelete))]))
        } else {
            add(destructive(String(localized: "Delete…"), #selector(deletePressed)), "delete")
        }
        error(.delete, agent.id)
    }

    /// A row under Connected: its name, when it was used, and its red button.
    private func connected(_ name: String, _ used: String, _ button: NSButton) -> NSView {
        let label = NSTextField(labelWithString: name)
        label.lineBreakMode = .byTruncatingMiddle
        let line = spread([label, note(used)], button)
        let box = card([line])
        (box as? NSStackView)?.edgeInsets = NSEdgeInsets(top: 8, left: 14, bottom: 8, right: 14)
        return box
    }

    /// A disclosure: its triangle, and its title (clicking either opens or closes it).
    private func disclosure(_ title: String, open: Bool, which: AgentsPaneSession.Disclosure) -> NSView {
        let triangle = NSButton(title: "", target: self, action: #selector(disclosurePressed(_:)))
        triangle.setButtonType(.pushOnPushOff)
        triangle.bezelStyle = .disclosure
        triangle.state = open ? .on : .off
        triangle.identifier = .init(which.rawValue)
        triangle.setAccessibilityLabel(title)
        let label = NSButton(title: title, target: self, action: #selector(disclosurePressed(_:)))
        label.isBordered = false
        label.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        label.identifier = .init(which.rawValue)
        let stack = row([triangle, label])
        stack.spacing = 2
        return stack
    }

    /// A link that opens in the browser, drawn as one.
    private func link(_ title: String, _ url: String) -> NSButton {
        let b = NSButton(title: title, target: self, action: #selector(openVendor(_:)))
        b.isBordered = false
        b.identifier = .init(url)
        b.attributedTitle = NSAttributedString(string: title, attributes: [.foregroundColor: NSColor.linkColor, .font: NSFont.systemFont(ofSize: NSFont.systemFontSize)])
        return b
    }

    // MARK: The sidebar

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        switch rows[safe: row] {
        case .item?: 44
        case .add?: 32
        case .header?: 30
        default: 26
        }
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        switch rows[safe: row] {
        case .item?, .add?: true
        default: false
        }
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        // Made for the row every time (cheap, and nothing kept from another row).
        let cell = AgentsSidebarCell()
        func label(_ text: String, _ font: NSFont, _ color: NSColor) -> NSTextField {
            let l = NSTextField(labelWithString: text)
            l.font = font
            l.textColor = color
            l.lineBreakMode = .byTruncatingTail
            return l
        }
        var views: [NSView] = []
        switch rows[safe: row] {
        case .header(let text)?:
            // Written in sentence case; drawn in capitals, the header's style (VoiceOver reads the words).
            let header = label(text.localizedUppercase, .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold), .secondaryLabelColor)
            header.setAccessibilityLabel(text)
            views = [header]
        case .note(let text)?:
            views = [label(text, .systemFont(ofSize: NSFont.smallSystemFontSize), .tertiaryLabelColor)]
        case .item(let item, let name, let line)?:
            let name = label(name, .systemFont(ofSize: NSFont.systemFontSize, weight: .medium), .labelColor)
            let sub = label(line, .systemFont(ofSize: NSFont.smallSystemFontSize), .secondaryLabelColor)
            let text = NSStackView(views: [name, sub])
            text.orientation = .vertical
            text.alignment = .leading
            text.spacing = 1
            let color: AgentColor? = if case .agent(let id) = item { directory.agent(id)?.color } else { nil }
            views = [Self.icon(item, name: name.stringValue, size: 28, color: color), text]
            cell.textField = name
        case .add?:
            let plus = NSImageView(image: NSImage(systemSymbolName: "plus", accessibilityDescription: nil) ?? NSImage())
            plus.contentTintColor = .secondaryLabelColor
            let text = label(String(localized: String.LocalizationValue(AgentsDirectory.add)), .systemFont(ofSize: NSFont.systemFontSize), .labelColor)
            views = [plus, text]
            cell.textField = text
        case nil:
            break
        }
        let stack = NSStackView(views: views)
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -4),
            stack.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !drawing else { return }
        switch rows[safe: table.selectedRow] {
        case .item(let item, _, _)?: choose(item)
        case .add?: choose(.add)
        default: break
        }
    }

    // MARK: Actions (each changes the session or the server, then redraws)

    func choose(_ item: AgentsItem) {
        session.choose(item)
        reload()
    }

    /// The nth row named `name` ("Claude#2"), app or agent.
    func choose(named name: String) {
        let parts = name.split(separator: "#")
        let matches = rows.compactMap { if case .item(let item, let n, _) = $0, n == String(parts.first ?? "") { item } else { nil } }
        if let item = matches[safe: (parts.count > 1 ? Int(parts[1]) ?? 1 : 1) - 1] { choose(item) }
    }

    @objc func addPressed() { choose(.add) }

    @objc func kindPicked(_ sender: NSButton) {
        if let kind = sender.identifier.flatMap({ AddAgentKind(rawValue: $0.rawValue) }) { pick(kind) }
    }

    func pick(_ kind: AddAgentKind) {
        session.choose(.add)
        session.pick(kind)
        reload()
    }

    @objc func makePressed() {
        let name = (parts["newName"] as? NSTextField)?.stringValue ?? ""
        let chosen = parts.compactMap { key, view in key.hasPrefix("folder.") && (view as? NSButton)?.state == .on ? String(key.dropFirst(7)) : nil }
        Task { await make(name: name, folders: chosen) }
    }

    func make(name: String, folders: [String] = []) async {
        guard let work else { return }
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else {
            session.failed(.add, String(localized: "Give the agent a name."))
            return reload()
        }
        do { session.made(try await work.makeAgent(name: name, folders: folders).id) }
        catch { session.failed(.add, SettingsWindowController.describe(error)) }
        reload()
    }

    @objc func copyAddress() {
        if let url = work?.connections?.url { SettingsWindowController.shared?.copy(url) }
    }

    @objc func openVendor(_ sender: NSButton) {
        if let raw = sender.identifier?.rawValue, let url = URL(string: raw) { NSWorkspace.shared.open(url) }
    }

    @objc func modePicked(_ sender: NSSegmentedControl) {
        guard let app = chosenApp, app.canWrite, sender.selectedSegment == 0, let work else { return reload() }
        Task {
            do { try await work.remove(.write, from: app.id); session.succeeded(.app, app.id) }
            catch { session.failed(.app, SettingsWindowController.describe(error), app.id) }
            drawnKey = nil
            reload()
        }
    }

    @objc func disconnectPressed() {
        guard let app = chosenApp else { return }
        session.ask(.disconnect, app.id)
        reload()
    }

    @objc func confirmDisconnect() { Task { await disconnectNow() } }

    func disconnectNow() async {
        guard let app = chosenApp, let work else { return }
        do {
            try await work.disconnect(app.id)
            session.cancel(app.id)
            session.choose(.add)
            session.choose(directory.showing(nil))
        } catch { session.failed(.app, SettingsWindowController.describe(error), app.id) }
        reload()
    }

    @objc func cancelConfirm() {
        switch showing {
        case .app(let id), .agent(let id): session.cancel(id)
        case .add: break
        }
        reload()
    }

    @objc func renamed(_ sender: NSTextField) {
        let name = sender.stringValue.trimmingCharacters(in: .whitespaces)
        guard let work, let agent = chosenAgent, name != agent.name else { return }
        guard !name.isEmpty else {
            sender.stringValue = agent.name
            session.failed(.name, String(localized: "Give it a name."), agent.id)
            return reload()
        }
        Task {
            do { try await work.rename(agent, to: name); session.succeeded(.name, agent.id) }
            catch { session.failed(.name, SettingsWindowController.describe(error), agent.id); sender.stringValue = agent.name }
            reload()
        }
    }

    @objc func pickupPicked(_ sender: NSPopUpButton) {
        guard let work, let agent = chosenAgent,
              let from = (sender.selectedItem?.representedObject as? String).flatMap(Agent.PickupFrom.init(rawValue:)) else { return }
        Task {
            do { try await work.setPickup(agent, from); session.succeeded(.pickup, agent.id) }
            catch { session.failed(.pickup, SettingsWindowController.describe(error), agent.id) }
            reload()
        }
    }

    @objc func colorPicked(_ sender: NSButton) {
        guard let work, let agent = chosenAgent, let color = sender.identifier.flatMap({ AgentColor(rawValue: $0.rawValue) }) else { return }
        Task {
            do { try await work.setColor(agent, color); session.succeeded(.color, agent.id) }
            catch { session.failed(.color, SettingsWindowController.describe(error), agent.id) }
            reload()
        }
    }

    @objc func folderTicked(_ sender: NSButton) {
        guard let work, let agent = chosenAgent, let folder = sender.identifier?.rawValue else { return }
        let on = sender.state == .on
        Task {
            do {
                if on { try await work.join(agent, folder: folder) } else { try await work.leave(agent, folder: folder) }
                session.succeeded(.folder, agent.id)
            } catch { session.failed(.folder, SettingsWindowController.describe(error), agent.id) }
            drawnKey = nil
            reload()
        }
    }

    @objc func signOutPressed(_ sender: NSButton) {
        guard let work, let agent = chosenAgent, let id = sender.identifier?.rawValue else { return }
        Task {
            do { try await work.signOut(agent, id); session.succeeded(.signIn, agent.id) }
            catch { session.failed(.signIn, SettingsWindowController.describe(error), agent.id) }
            reload()
        }
    }

    @objc func disconnectAgentApp(_ sender: NSButton) {
        guard let work, let agent = chosenAgent, let id = sender.identifier?.rawValue else { return }
        Task {
            do { try await work.disconnect(id); session.succeeded(.signIn, agent.id) }
            catch { session.failed(.signIn, SettingsWindowController.describe(error), agent.id) }
            reload()
        }
    }

    @objc func disclosurePressed(_ sender: NSButton) {
        guard let agent = chosenAgent, let which = sender.identifier.flatMap({ AgentsPaneSession.Disclosure(rawValue: $0.rawValue) }) else { return }
        toggle(which, agent.id)
    }

    func toggle(_ which: AgentsPaneSession.Disclosure, _ agentID: String? = nil) {
        guard let id = agentID ?? chosenAgent?.id else { return }
        session.toggle(which, id)
        reload()
    }

    @objc func copyPrompt() {
        guard let agent = chosenAgent, let prompt = agent.codePrompt else { return }
        SettingsWindowController.shared?.copy(prompt)
        session.copied(String(localized: "Copied the prompt."), agent.id)
        reload()
    }

    @objc func copyToken() {
        if let agent = chosenAgent, let token = session.shown(agent.id).token { SettingsWindowController.shared?.copy(token) }
    }

    @objc func newTokenPressed() { Task { await newToken() } }

    /// A token for scripts (`wx login --token`); its other tokens keep working.
    func newToken() async {
        guard let agent = chosenAgent else { return }
        do {
            let made = try await model.engine.agentToken(agent.id)
            SettingsWindowController.shared?.copy(made.token)
            session.madeToken(made.token, agent.id)
            if !session.isOpen(.setup, agent.id) { session.toggle(.setup, agent.id) }
        } catch { session.failed(.token, SettingsWindowController.describe(error), agent.id) }
        reload()
    }

    @objc func deletePressed() {
        guard let agent = chosenAgent else { return }
        session.ask(.delete, agent.id)
        reload()
    }

    @objc func confirmDelete() { Task { await deleteNow() } }

    func deleteNow() async {
        guard let work, let agent = chosenAgent else { return }
        do {
            try await work.delete(agent)
            session.removed(agent.id)
        } catch { session.failed(.delete, SettingsWindowController.describe(error), agent.id) }
        reload()
    }

    /// Closing Settings ends what it showed once: reopened, it starts afresh.
    func reset() {
        session = AgentsPaneSession()
        drawnKey = nil
        reload()
    }

    // MARK: What the checks read (bin/mac-check)

    func snapshot() -> [String: Any] {
        let d = directory
        let showing = d.showing(session.chosen)
        func text(_ part: String) -> String { (parts[part] as? NSTextField)?.stringValue ?? "" }
        let kind: String
        switch showing {
        case .add: kind = "add"
        case .app: kind = "app"
        case .agent: kind = "agent"
        }
        let agent = chosenAgent
        return [
            "showing": kind,
            "agent": agent?.name ?? "",
            "app": chosenApp?.name ?? "",
            "apps": d.apps.map(\.name),
            "agents": d.agents.map(\.name),
            "sidebar": rows.map { row -> String in
                switch row {
                case .header(let t): "# " + t
                case .note(let t): "~ " + t
                case .item(_, let n, _): n
                case .add: "+ Add Agent"
                }
            },
            "sidebar_selected": {
                switch rows[safe: table.selectedRow] {
                case .item(_, let n, _)?: n
                case .add?: "+ Add Agent"
                default: ""
                }
            }(),
            "sidebar_lines": rows.compactMap { if case .item(_, _, let line) = $0 { line } else { nil } },
            "add_kind": session.addKind?.rawValue ?? "",
            "address": text("address"),
            "vendors": parts.keys.filter { $0.hasPrefix("vendor.") }.map { String($0.dropFirst(7)) }.sorted(),
            "setup_open": agent.map { session.isOpen(.setup, $0.id) } ?? false,
            "prompt": text("prompt"),
            "token_shown": !text("token").isEmpty,
            "works_in": agent.map(AgentsDirectory.lines) ?? [],
            "signed_in": agent?.signIns.map(\.line) ?? [],
            "copied": text("copied"),
            "confirm_delete": parts["confirmDelete"] != nil,
            "confirm_disconnect": parts["confirmDisconnect"] != nil,
            "read_only": (parts["mode"] as? NSSegmentedControl)?.selectedSegment == 0,
            "folders_ticked": parts.keys.filter { $0.hasPrefix("folder.") && (parts[$0] as? NSButton)?.state == .on }.map { String($0.dropFirst(7)) }.sorted(),
            "errors": parts.keys.filter { $0.hasPrefix("error.") }.sorted().compactMap { (parts[$0] as? NSTextField)?.stringValue },
        ]
    }
}

/// A sidebar row: an item's name follows its selection (white on the accent colour), a heading or note keeps its own colour.
private final class AgentsSidebarCell: NSTableCellView {
    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { if textField?.font?.pointSize == NSFont.systemFontSize { textField?.textColor = backgroundStyle == .emphasized ? .alternateSelectedControlTextColor : .labelColor } }
    }
}

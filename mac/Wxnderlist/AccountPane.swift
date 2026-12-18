import AppKit
import UniformTypeIdentifiers
import WxCore

/// Settings ▸ Account: you, your emails, where you're signed in, and your data. Drawn from the store
/// and from what the server last said (`emails`, `devices`), kept while the window is open.
@MainActor
final class AccountParts {
    let email = NSTextField(labelWithString: "")
    let emailRows = SettingsGroup([])
    let deviceRows = SettingsGroup([])
    let dataRows = SettingsGroup([])
    /// The Blocked People sheet's rows, each with Unblock (WxCore's BlockedPeople).
    let blockedStack = NSStackView()

    var emails: AccountEmails?
    var devices: [Device]?
    /// Why there's no list of devices.
    var devicesProblem: String?
    var appleLinker: AppleLinker?
    /// The server is being asked; something changed meanwhile, so ask once more.
    var loading = false, stale = false
    var sheet: NSWindow?
    var addDevice: AddDeviceView?
}

extension SettingsWindowController: NSTextFieldDelegate {
    /// Return and Escape in the name leave it (which saves it).
    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        guard command == #selector(NSResponder.insertNewline(_:)) || command == #selector(NSResponder.cancelOperation(_:)) else { return false }
        control.window?.makeFirstResponder(nil)
        return true
    }

    func accountPane() -> NSView {
        let picture = PictureButton(model: model) { [weak self] in self?.changePicture() }

        let name = NSTextField(string: "")
        name.identifier = .init("name")
        name.target = self
        name.action = #selector(renamed(_:))
        name.delegate = self
        // Saved on leaving the field too, not only on Return.
        (name.cell as? NSTextFieldCell)?.sendsActionOnEndEditing = true
        name.font = .systemFont(ofSize: 17, weight: .semibold)
        name.alignment = .center
        name.placeholderString = String(localized: "Your name")
        name.setAccessibilityLabel(String(localized: "Name"))
        name.widthAnchor.constraint(equalToConstant: 260).isActive = true
        controls["name"] = name

        account.email.font = .systemFont(ofSize: 12)
        account.email.textColor = .secondaryLabelColor
        let header = NSStackView(views: [picture, name, account.email])
        header.orientation = .vertical
        header.spacing = 8

        let emails: NSView
        if isGuest {
            emails = NSStackView(views: [NSView(), NSButton(title: String(localized: "Add Your Email to Keep Your Lists…"), target: self, action: #selector(addEmail)), NSView()])
            (emails as? NSStackView)?.distribution = .equalCentering
        } else {
            emails = Self.section(String(localized: "Emails"), account.emailRows, note: String(localized: "Each one signs you in. Emails from Wxnderlist go to the primary one."))
        }

        let recent = Self.link(String(localized: "Recent Sign-ins"), self, #selector(showRecentSignIns))
        let footer = SettingsGroup.row([NSButton(title: String(localized: "Sign Out…"), target: NSApp.delegate, action: #selector(AppDelegate.signOut(_:)))],
                                       [Self.link(String(localized: "Delete Account…"), self, #selector(deleteAccount), color: .systemRed)])

        account.blockedStack.orientation = .vertical
        account.blockedStack.alignment = .leading
        account.blockedStack.setAccessibilityIdentifier("blocked-people")
        drawAccount()
        let pane = Self.pane([header, emails, Self.section(String(localized: "Signed in on"), link: recent, account.deviceRows),
                              Self.section(String(localized: "Your data"), account.dataRows), Self.divider(), footer], spacing: 18)
        return ScrollingPane(pane)
    }

    var isGuest: Bool { ((try? model.store.me()) ?? nil)?.isGuest == true }

    /// A heading (a link at its right), its rows, and a note under them.
    static func section(_ title: String, link: NSView? = nil, _ rows: NSView, note: String? = nil) -> NSView {
        let heading = SettingsGroup.row([SettingsGroup.heading(title)], link.map { [$0] } ?? [], height: 17)
        heading.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        let words = note.map { text in
            let row = NSStackView(views: [SettingsGroup.note(text)])
            row.edgeInsets = heading.edgeInsets
            return row
        }
        let stack = NSStackView(views: [heading, rows] + [words].compactMap { $0 })
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        for view in stack.arrangedSubviews { view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
        return stack
    }

    /// Words you click, in the system's accent colour.
    static func link(_ title: String, _ target: AnyObject?, _ action: Selector, color: NSColor = .controlAccentColor) -> NSButton {
        let button = NSButton(title: title, target: target, action: action)
        button.isBordered = false
        button.contentTintColor = color
        return button
    }

    static func value(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.textColor = .secondaryLabelColor
        return label
    }

    static func icon(_ symbol: String) -> NSImageView {
        let icon = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage())
        icon.symbolConfiguration = .init(pointSize: 14, weight: .regular)
        icon.contentTintColor = .controlAccentColor
        icon.widthAnchor.constraint(equalToConstant: 20).isActive = true
        return icon
    }

    // MARK: Drawing

    /// Everything on the pane but the name (`reload()` has it) and the picture (it draws itself).
    func drawAccount() {
        let me = (try? model.store.me()) ?? nil
        let primary = account.emails?.emails.first(where: \.main)?.email ?? me?.email ?? model.account.email
        account.email.stringValue = primary
        account.email.isHidden = isGuest
        account.emailRows.show(emailRows(primary))
        account.deviceRows.show(deviceRows())
        account.dataRows.show(dataRows())
        drawBlocked()
        refitPane(of: account.dataRows)
    }

    private func emailRows(_ primary: String) -> [NSView] {
        // Until the server answers, the one we know.
        let emails = account.emails?.emails ?? [AccountEmails.Email(email: primary, main: true)]
        let canRemove = account.emails?.canRemove == true
        var rows: [NSView] = emails.map { email in
            let remove = canRemove ? Self.link(String(localized: "Remove…"), self, #selector(removeAccountEmail(_:)), color: .secondaryLabelColor) : nil
            remove?.identifier = .init(email.email)
            remove?.setAccessibilityLabel(String(localized: "Remove \(email.email)"))
            let address = NSTextField(labelWithString: email.email)
            address.lineBreakMode = .byTruncatingMiddle
            let row = SettingsGroup.row([address], email.main ? [Self.value(String(localized: "Primary"))] : [remove].compactMap { $0 })
            // The primary one's Remove… is in its menu: it's rarely what you want.
            if email.main, canRemove {
                row.menu = NSMenu()
                row.menu?.addItem(ClosureMenuItem(title: String(localized: "Remove…")) { [weak self] in self?.removeEmail(email.email) })
            }
            return row
        }
        if account.emails?.canAdd == true { rows.append(SettingsGroup.row([Self.link(String(localized: "Add Email…"), self, #selector(addAccountEmail))], [])) }
        // Only where the account's server has Sign in with Apple (SignInOffer).
        if SignInWindowController.canSignInWithApple,
           SignInOffer(model.signInOptions, server: model.account.server, builtInApple: SignInWindowController.canSignInWithApple).apple {
            let linked = account.emails?.apple == true
            rows.append(SettingsGroup.row([NSTextField(labelWithString: String(localized: "Apple ID"))],
                                          [linked ? Self.value(String(localized: "Linked")) : NSButton(title: String(localized: "Link Apple ID…"), target: self, action: #selector(linkAppleID))]))
        }
        return rows
    }

    private func deviceRows() -> [NSView] {
        var rows: [NSView] = Device.listed(account.devices ?? []).map { device in
            let name = NSTextField(labelWithString: device.current ? String(localized: "This Mac") : device.name)
            name.lineBreakMode = .byTruncatingTail
            if device.current { return SettingsGroup.row([Self.icon(Device.Kind.computer.symbol), name], [Self.value(String(localized: "This device"))]) }
            let signOut = NSButton(title: String(localized: "Sign Out…"), target: self, action: #selector(signOutDevice(_:)))
            signOut.identifier = .init(device.id)
            signOut.controlSize = .small
            signOut.setAccessibilityLabel(String(localized: "Sign out \(device.name)"))
            return SettingsGroup.row([Self.icon(device.kind.symbol), name], [Self.value(device.lastUsed()), signOut])
        }
        if let problem = account.devicesProblem { rows = [SettingsGroup.row([Self.value(problem)], [])] }
        let add = Self.link(String(localized: "Add a Device…"), self, #selector(showAddDevice))
        rows.append(SettingsGroup.row([Self.icon("plus"), add], [Self.value(String(localized: "With a QR code or link"))]))
        return rows
    }

    private func dataRows() -> [NSView] {
        func row(_ title: String, _ trailing: [NSView]) -> NSView { SettingsGroup.row([NSTextField(labelWithString: title)], trailing) }
        func button(_ title: String, _ action: Selector) -> NSButton {
            let button = NSButton(title: title, target: self, action: action)
            button.controlSize = .small
            return button
        }
        let url = URL(string: model.account.server)
        let server = (url?.host() ?? model.account.server) + (url?.port.map { ":\($0)" } ?? "")
        var rows = [
            row(String(localized: "Server"), [Self.value(server), button(String(localized: "Change…"), #selector(switchServer))]),
            row(String(localized: "Backup"), [button(String(localized: "Download…"), #selector(downloadBackup))]),
            row(String(localized: "Export and import"), [button(String(localized: "Export…"), #selector(exportData(_:))), button(String(localized: "Import…"), #selector(importData))]),
        ]
        if !BlockedPeople.rows(model.store).isEmpty {
            rows.append(row(BlockedPeople.title, [button(String(localized: "Show…"), #selector(showBlocked))]))
        }
        return rows
    }

    // MARK: What the server says

    /// Emails, devices and whether there's Sign in with Apple: asked for as Settings opens, and the
    /// first two again whenever something of the account's changes while it's open.
    func loadAccount(options: Bool = false) {
        guard !account.loading else { account.stale = true; return }
        account.loading = true
        let engine = model.engine, guest = isGuest
        Task { @MainActor [weak self] in
            if options, let self, let url = URL(string: model.account.server), let answer = await EmailAuth.signInOptions(baseURL: url) { model.signInOptions = answer }
            let emails = guest ? nil : try? await engine.accountEmails()
            let devices = try? await engine.devices()
            guard let self else { return }
            if let emails { account.emails = emails }
            if let devices { account.devices = devices }
            account.devicesProblem = devices == nil && account.devices == nil ? String(localized: "Needs a connection to the server.") : nil
            // Emails from here on go to the main one: the app shows that one too.
            if let main = emails?.emails.first(where: \.main)?.email, main != model.account.email {
                var saved = model.account
                saved.email = main
                try? saved.save()
            }
            drawAccount()
            account.loading = false
            if account.stale { account.stale = false; loadAccount() }
        }
    }

    // MARK: Emails (Wx.UserEmails)

    @objc func addAccountEmail() {
        guard let email = Prompt.text(String(localized: "Add an email"), message: String(localized: "We'll send a link to it. Open the link to add the email to your account."), placeholder: "you@example.com"),
              !email.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        let model = model
        Task { @MainActor in
            do {
                let devLink = try await model.engine.addAccountEmail(email)
                let alert = NSAlert()
                alert.messageText = String(localized: "Check your email")
                alert.informativeText = String(localized: "We sent a link to \(email). Open it to add the email to your account; it works for a day.")
                alert.addButton(withTitle: String(localized: "OK"))
                // A server that doesn't send email shows the link (development).
                if devLink != nil { alert.addButton(withTitle: String(localized: "Open the Link")) }
                if await Dialog.run({ alert.runModal() }) == .alertSecondButtonReturn, let devLink, let url = URL(string: model.account.server + devLink) {
                    NSWorkspace.shared.open(url)
                }
            } catch { model.present(error) }
        }
    }

    @objc func removeAccountEmail(_ sender: NSButton) {
        if let email = sender.identifier?.rawValue { removeEmail(email) }
    }

    func removeEmail(_ email: String) {
        guard Prompt.confirm(String(localized: "Remove \(email)?"), message: String(localized: "It won't sign you in any more, and invitations sent to it won't find you."), button: String(localized: "Remove")) else { return }
        let model = model
        Task { @MainActor [weak self] in
            do {
                try await model.engine.removeAccountEmail(email)
                self?.loadAccount()
            } catch { model.present(error) }
        }
    }

    @objc func linkAppleID() {
        let model = model
        account.appleLinker = AppleLinker(window: window, server: model.account.server) { [weak self] token, secret, code in
            self?.account.appleLinker = nil
            guard let token else { return }
            Task { @MainActor in
                do {
                    try await model.engine.linkApple(identityToken: token, secret: secret, code: code)
                    self?.loadAccount()
                } catch { model.present(error) }
            }
        }
        account.appleLinker?.start()
    }

    // MARK: Devices

    @objc func signOutDevice(_ sender: NSButton) {
        guard let device = account.devices?.first(where: { $0.id == sender.identifier?.rawValue }),
              Prompt.confirm(String(localized: "Sign out “\(device.name)”?"), message: String(localized: "That device stops syncing right away and has to sign in again."), button: String(localized: "Sign Out"))
        else { return }
        let model = model
        Task { @MainActor [weak self] in
            do { try await model.engine.revokeDevice(device.id) } catch { model.present(error) }
            self?.loadAccount()
        }
    }

    @objc func showAddDevice() {
        let view = AddDeviceView(model: model)
        show(sheet: String(localized: "Add a Device"), view)
        account.addDevice = view
        view.make()
    }

    /// The account's log, newest first.
    @objc func showRecentSignIns() {
        let engine = model.engine
        Task { @MainActor [weak self] in
            let rows: [NSView]
            do {
                rows = try await engine.securityEvents().map { event in
                    let when = Self.value(event.createdAt.shortTimestamp)
                    when.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
                    when.widthAnchor.constraint(equalToConstant: 100).isActive = true
                    let words = NSTextField(wrappingLabelWithString: event.text)
                    words.preferredMaxLayoutWidth = 290
                    let row = NSStackView(views: [when, words])
                    row.alignment = .firstBaseline
                    return row
                }
            } catch {
                rows = [Self.value(String(localized: "Needs a connection to the server."))]
            }
            let stack = NSStackView(views: rows)
            stack.orientation = .vertical
            stack.alignment = .leading
            stack.widthAnchor.constraint(equalToConstant: 410).isActive = true
            self?.show(sheet: String(localized: "Recent Sign-ins"), ScrollingPane(stack, most: 360),
                       note: String(localized: "Devices unused for 90 days are signed out automatically. If you don't recognize one, sign it out."))
        }
    }

    // MARK: Blocked people

    @objc func showBlocked() { show(sheet: BlockedPeople.title, account.blockedStack, note: BlockedPeople.explanation) }

    /// Who you've blocked, each with Unblock.
    func drawBlocked() {
        let rows = BlockedPeople.rows(model.store)
        var views: [NSView] = rows.map { row in
            let unblock = NSButton(title: BlockedPeople.unblock, target: self, action: #selector(unblock(_:)))
            unblock.controlSize = .small
            unblock.identifier = .init(row.id)
            return NSStackView(views: [NSTextField(labelWithString: row.name)] + (row.email.map { [Self.value($0)] } ?? []) + [unblock])
        }
        if views.isEmpty { views = [Self.value(BlockedPeople.empty)] }
        account.blockedStack.setViews(views, in: .top)
    }

    @objc func unblock(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue, let block = ((try? model.store.blocks()) ?? []).first(where: { $0.id == id }) else { return }
        let engine = model.engine
        Task { @MainActor [weak self] in
            do {
                try await engine.unblock(block)
                self?.drawAccount()
            } catch {
                ReportDialog.tell(ReportPrompt.failure(error))
            }
        }
    }

    // MARK: Sheets

    /// A sheet over Settings: a title, `content`, a note, and Done.
    func show(sheet title: String, _ content: NSView, note: String? = nil) {
        closeSheet()
        let done = NSButton(title: String(localized: "Done"), target: self, action: #selector(closeSheet))
        done.keyEquivalent = "\r"
        let bottom = NSStackView()
        bottom.setViews([done], in: .trailing)
        let words = note.map { text in
            let label = SettingsGroup.note(text)
            label.preferredMaxLayoutWidth = 410
            return label
        }
        let stack = NSStackView(views: [SettingsGroup.heading(title), content, words, bottom].compactMap { $0 })
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        stack.widthAnchor.constraint(equalToConstant: 450).isActive = true
        bottom.widthAnchor.constraint(equalToConstant: 410).isActive = true
        let controller = NSViewController()
        controller.view = stack
        let sheet = NSWindow(contentViewController: controller)
        sheet.styleMask = [.titled]
        sheet.title = title
        account.sheet = sheet
        window?.beginSheet(sheet)
    }

    @objc func closeSheet() {
        if let sheet = account.sheet { window?.endSheet(sheet) }
        account.sheet = nil
        account.addDevice = nil
    }
}

/// A pane that scrolls once it's taller than `most` (an account signed in on many devices).
final class ScrollingPane: NSScrollView {
    init(_ content: NSView, most: CGFloat = 720) {
        super.init(frame: .zero)
        let clip = FlippedView()
        clip.translatesAutoresizingMaskIntoConstraints = false
        content.translatesAutoresizingMaskIntoConstraints = false
        clip.addSubview(content)
        documentView = clip
        drawsBackground = false
        hasVerticalScroller = true
        autohidesScrollers = true
        let whole = heightAnchor.constraint(equalTo: clip.heightAnchor)
        // Below what a control asks for (750): a pane taller than this scrolls, and nothing in it is squeezed.
        whole.priority = .init(700)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: clip.topAnchor), content.bottomAnchor.constraint(equalTo: clip.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: clip.leadingAnchor), content.trailingAnchor.constraint(equalTo: clip.trailingAnchor),
            widthAnchor.constraint(equalTo: clip.widthAnchor), whole, heightAnchor.constraint(lessThanOrEqualToConstant: most),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }
}

/// Your picture: click it, or drop an image on it, to change it.
final class PictureButton: NSButton {
    private let model: AppModel
    private let run: () -> Void

    init(model: AppModel, run: @escaping () -> Void) {
        self.model = model
        self.run = run
        super.init(frame: .zero)
        title = ""
        isBordered = false
        target = self
        action = #selector(pressed)
        setAccessibilityLabel(String(localized: "Change Picture"))
        toolTip = String(localized: "Click or drop an image to change your picture")
        registerForDraggedTypes([.fileURL])

        let avatar = AvatarView(model: model, size: 72)
        avatar.userID = model.me
        let badge = CameraBadge()
        for view in [avatar, badge] {
            view.translatesAutoresizingMaskIntoConstraints = false
            view.setAccessibilityElement(false)
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 76), heightAnchor.constraint(equalToConstant: 76),
            avatar.centerXAnchor.constraint(equalTo: centerXAnchor), avatar.centerYAnchor.constraint(equalTo: centerYAnchor),
            badge.widthAnchor.constraint(equalToConstant: 22), badge.heightAnchor.constraint(equalToConstant: 22),
            badge.trailingAnchor.constraint(equalTo: trailingAnchor), badge.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    /// The picture and the badge are the button: clicks on them are its own.
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
    @objc private func pressed() { run() }

    private func image(_ info: NSDraggingInfo) -> URL? {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingContentsConformToTypes: [UTType.image.identifier], .urlReadingFileURLsOnly: true]
        return (info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL])?.first
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { image(sender) == nil ? [] : .copy }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let url = image(sender) else { return false }
        model.setAvatar(url)
        return true
    }
}

private final class CameraBadge: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let circle = NSBezierPath(ovalIn: bounds.insetBy(dx: 0.5, dy: 0.5))
        NSColor.controlBackgroundColor.setFill()
        circle.fill()
        NSColor.separatorColor.setStroke()
        circle.stroke()
        guard let camera = NSImage(systemSymbolName: "camera.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .regular).applying(.init(paletteColors: [.labelColor]))) else { return }
        camera.draw(in: NSRect(x: bounds.midX - camera.size.width / 2, y: bounds.midY - camera.size.height / 2, width: camera.size.width, height: camera.size.height))
    }
}

/// Add a Device: a link (as a QR code, too) and a code, made as it opens; or why there are none.
final class AddDeviceView: NSStackView {
    private let model: AppModel
    private var made: NewDevice?
    private let note = SettingsGroup.note("")
    let qrView = NSImageView()
    private let codeLabel = NSTextField(labelWithString: "")
    private let copyLink = NSButton(title: String(localized: "Copy Link"), target: nil, action: nil)

    init(model: AppModel) {
        self.model = model
        super.init(frame: .zero)
        copyLink.target = self
        copyLink.action = #selector(copyTheLink)
        codeLabel.font = .monospacedDigitSystemFont(ofSize: 15, weight: .semibold)
        codeLabel.isSelectable = true
        // On white in the dark too, with a margin: cameras need both.
        qrView.wantsLayer = true
        qrView.layer?.backgroundColor = .white
        qrView.layer?.cornerRadius = 8
        qrView.imageScaling = .scaleNone
        qrView.setAccessibilityLabel(String(localized: "QR code of the sign-in link"))
        NSLayoutConstraint.activate([qrView.widthAnchor.constraint(equalToConstant: 184), qrView.heightAnchor.constraint(equalToConstant: 184)])
        let beside = NSStackView(views: [copyLink, codeLabel, NSButton(title: String(localized: "Make a New Link"), target: self, action: #selector(make))])
        beside.orientation = .vertical
        beside.alignment = .leading
        beside.spacing = 12
        let details = NSStackView(views: [qrView, beside])
        details.spacing = 16
        orientation = .vertical
        alignment = .leading
        spacing = 14
        note.preferredMaxLayoutWidth = 410
        setViews([details, note], in: .top)
        draw(problem: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    private func draw(problem: String?) {
        // The code's place is kept while it's made, so the sheet doesn't jump.
        qrView.image = made?.link.flatMap { QRCode.image($0, side: 160) }
        copyLink.isEnabled = made?.link != nil
        codeLabel.stringValue = made.map { String(localized: "Code: \($0.code)") } ?? " "
        let email = model.account.email
        note.stringValue = problem
            ?? (made != nil && made?.link == nil ? String(localized: "On the other device, sign in with \(email) and enter the code. It can be used once and expires after 15 minutes.")
                : String(localized: "Scan it with the other device's camera, or open the link there. Or sign in there with \(email) and the code. It signs in to your account. It can be used once and expires after 15 minutes."))
    }

    @objc func make() {
        let engine = model.engine
        Task {
            do {
                made = try await engine.addDevice()
                draw(problem: nil)
            } catch {
                made = nil
                draw(problem: (error as? ApiError)?.message ?? String(localized: "Needs a connection to the server."))
            }
        }
    }

    @objc private func copyTheLink() {
        guard let link = made?.link else { return }
        Checks.pasteboard.clearContents()
        Checks.pasteboard.setString(link, forType: .string)
    }
}

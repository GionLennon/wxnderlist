import AppKit
import WxCore

/// Devices & Security: signed-in devices (sign any of them out) and what's
/// happened to the account.
final class SecurityWindowController: NSWindowController {
    nonisolated(unsafe) static var open: SecurityWindowController?
    let model: AppModel
    let devicesStack = NSStackView()
    let eventsStack = NSStackView()
    let status = NSTextField(labelWithString: "")
    /// Add a Device: the link (as a QR code, too) and the code just made, until the window closes;
    /// `addNote` says what to do with them, or why there are none.
    private var made: NewDevice?
    let addButton = NSButton(title: "", target: nil, action: nil)
    let addNote = NSTextField(wrappingLabelWithString: "")
    let qrView = NSImageView()
    let codeLabel = NSTextField(labelWithString: "")
    let copyLink = NSButton(title: String(localized: "Copy Link"), target: nil, action: nil)
    private var addDetails: NSStackView!

    static func show(model: AppModel) {
        let controller = open ?? SecurityWindowController(model: model)
        open = controller
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        controller.load()
    }

    init(model: AppModel) {
        self.model = model
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 520), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = String(localized: "Devices & Security")
        super.init(window: window)
        // Server data: refetched while open, on any change and once a minute.
        NotificationCenter.default.addObserver(forName: .storeDidChange, object: model, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if self?.window?.isVisible == true { self?.load() } }
        }

        func heading(_ text: String) -> NSTextField {
            let label = NSTextField(labelWithString: text)
            label.font = .boldSystemFont(ofSize: 13)
            return label
        }
        let note = NSTextField(wrappingLabelWithString: String(localized: "Devices unused for 90 days are signed out automatically. If you don't recognize one, sign it out."))
        note.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        note.textColor = .secondaryLabelColor
        for s in [devicesStack, eventsStack] {
            s.orientation = .vertical
            s.alignment = .leading
            s.spacing = 6
        }
        let scroll = NSScrollView()
        let clip = FlippedView()
        clip.addSubview(eventsStack)
        eventsStack.translatesAutoresizingMaskIntoConstraints = false
        clip.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            eventsStack.topAnchor.constraint(equalTo: clip.topAnchor), eventsStack.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            eventsStack.trailingAnchor.constraint(equalTo: clip.trailingAnchor), eventsStack.bottomAnchor.constraint(equalTo: clip.bottomAnchor),
        ])
        scroll.documentView = clip
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        clip.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor).isActive = true

        addButton.target = self
        addButton.action = #selector(addDevice)
        addButton.bezelStyle = .push
        copyLink.target = self
        copyLink.action = #selector(copyTheLink)
        codeLabel.font = .monospacedDigitSystemFont(ofSize: 15, weight: .semibold)
        codeLabel.isSelectable = true
        addNote.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        addNote.textColor = .secondaryLabelColor
        // On white in the dark too, with a margin: cameras need both.
        qrView.wantsLayer = true
        qrView.layer?.backgroundColor = .white
        qrView.layer?.cornerRadius = 8
        qrView.imageScaling = .scaleNone
        qrView.setAccessibilityLabel(String(localized: "QR code of the sign-in link"))
        NSLayoutConstraint.activate([qrView.widthAnchor.constraint(equalToConstant: 184), qrView.heightAnchor.constraint(equalToConstant: 184)])
        let beside = NSStackView(views: [copyLink, codeLabel])
        beside.orientation = .vertical
        beside.alignment = .leading
        beside.spacing = 12
        addDetails = NSStackView(views: [qrView, beside])
        addDetails.spacing = 16

        let stack = NSStackView(views: [addButton, addDetails, addNote, heading(String(localized: "Devices")), devicesStack, note, heading(String(localized: "Recent activity")), scroll, status])
        addNote.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40).isActive = true
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 20, bottom: 18, right: 20)
        for v in [note, scroll] { v.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40).isActive = true }
        scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 220).isActive = true
        window.contentView = stack
        drawAddDevice()
        window.center()
    }

    required init?(coder: NSCoder) { fatalError() }

    func load() {
        let engine = model.engine
        Task {
            do {
                let devices = try await engine.devices()
                let events = try await engine.securityEvents()
                devicesStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
                for d in devices {
                    let name = NSTextField(labelWithString: d.name)
                    let when = NSTextField(labelWithString: d.lastUsedAt.map { String(localized: "last used \($0.shortTimestamp)") } ?? String(localized: "signed in \(d.createdAt?.shortTimestamp ?? "")"))
                    when.textColor = .secondaryLabelColor
                    let signOut = NSButton(title: String(localized: "Sign Out…"), target: self, action: #selector(revoke(_:)))
                    signOut.identifier = .init(d.id)
                    signOut.toolTip = d.name
                    signOut.controlSize = .small
                    devicesStack.addArrangedSubview(NSStackView(views: [name, when, signOut]))
                }
                eventsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
                for e in events {
                    let when = NSTextField(labelWithString: e.createdAt.shortTimestamp)
                    when.textColor = .secondaryLabelColor
                    when.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
                    when.widthAnchor.constraint(equalToConstant: 110).isActive = true
                    eventsStack.addArrangedSubview(NSStackView(views: [when, NSTextField(labelWithString: e.text)]))
                }
                status.stringValue = ""
            } catch {
                status.stringValue = String(localized: "Needs a connection to the server.")
            }
        }
    }

    private func drawAddDevice(problem: String? = nil) {
        addButton.title = made == nil ? String(localized: "Add a Device") : String(localized: "Make a New Link")
        addDetails.isHidden = made == nil
        qrView.image = made?.link.flatMap { QRCode.image($0, side: 160) }
        qrView.isHidden = qrView.image == nil
        copyLink.isHidden = made?.link == nil
        codeLabel.stringValue = made.map { String(localized: "Code: \($0.code)") } ?? ""
        let email = model.account.email
        addNote.stringValue = problem
            ?? (made == nil ? String(localized: "Sign in on a phone, tablet or another computer with a QR code or a link.")
                : made?.link != nil ? String(localized: "Scan it with the other device's camera, or open the link there. Or sign in there with \(email) and the code. It signs in to your account. It can be used once and expires after 15 minutes.")
                : String(localized: "On the other device, sign in with \(email) and enter the code. It can be used once and expires after 15 minutes."))
    }

    @objc func addDevice() {
        let engine = model.engine
        Task {
            do {
                made = try await engine.addDevice()
                drawAddDevice()
            } catch {
                made = nil
                drawAddDevice(problem: (error as? ApiError)?.message ?? String(localized: "Needs a connection to the server."))
            }
        }
    }

    @objc func copyTheLink() {
        guard let link = made?.link else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(link, forType: .string)
    }

    @objc func revoke(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue,
              Prompt.confirm(String(localized: "Sign out “\(sender.toolTip ?? "")”?"), message: String(localized: "That device stops syncing right away and has to sign in again."), button: String(localized: "Sign Out"))
        else { return }
        let engine = model.engine
        Task {
            try? await engine.revokeDevice(id)
            load()
        }
    }
}

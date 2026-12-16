import AppKit
import Carbon.HIToolbox
import WxCore

/// A system-wide hotkey (⌃⌥W by default): captures what's selected in the app
/// you're in (Capture) and opens the quick capture panel with it. Carbon's
/// hotkeys need no permission. Picked per Mac in Settings ▸ General, from a
/// few that rarely clash with other apps (or off).
final class GlobalHotKey {
    nonisolated(unsafe) private var ref: EventHotKeyRef?
    nonisolated(unsafe) private var handler: EventHandlerRef?
    private let action: () -> Void

    nonisolated(unsafe) static var capture: GlobalHotKey?

    /// The keys to choose from: id, what Settings shows, the key and modifiers.
    struct Choice {
        let id: String
        let title: String
        let keyCode: Int
        let modifiers: Int
    }

    static let choices: [Choice] = [
        Choice(id: "ctrl-opt-w", title: "⌃⌥W", keyCode: kVK_ANSI_W, modifiers: controlKey | optionKey),
        Choice(id: "ctrl-opt-cmd-space", title: "⌃⌥⌘Space", keyCode: kVK_Space, modifiers: controlKey | optionKey | cmdKey),
        Choice(id: "ctrl-opt-space", title: "⌃⌥Space", keyCode: kVK_Space, modifiers: controlKey | optionKey),
    ]
    static let defaultsKey = "captureHotKey"

    /// The chosen keys' id ("off" for none). An earlier "off" switch carries over.
    static var choiceID: String {
        get {
            if let id = UserDefaults.standard.string(forKey: defaultsKey) { return id }
            if UserDefaults.standard.object(forKey: "captureHotKeyOn") as? Bool == false { return "off" }
            return choices[0].id
        }
        set { UserDefaults.standard.set(newValue, forKey: defaultsKey) }
    }

    static var choice: Choice? { choices.first { $0.id == choiceID } }

    init?(keyCode: Int, modifiers: Int, action: @escaping () -> Void) {
        self.action = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let me = Unmanaged.passUnretained(self).toOpaque()
        let installed = InstallEventHandler(GetApplicationEventTarget(), { _, _, data in
            guard let data else { return noErr }
            let hotKey = Unmanaged<GlobalHotKey>.fromOpaque(data).takeUnretainedValue()
            DispatchQueue.main.async { hotKey.action() }
            return noErr
        }, 1, &spec, me, &handler)
        let id = EventHotKeyID(signature: OSType(0x7778_6361), id: 1)  // "wxca"
        guard installed == noErr,
              RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), id, GetApplicationEventTarget(), 0, &ref) == noErr else { return nil }
    }

    deinit {
        if let ref { UnregisterEventHotKey(ref) }
        if let handler { RemoveEventHandler(handler) }
    }

    /// Registers the chosen keys (or none), replacing what was registered.
    @MainActor static func apply(model: @escaping () -> AppModel?) {
        capture = nil
        guard let choice else { return }
        capture = GlobalHotKey(keyCode: choice.keyCode, modifiers: choice.modifiers) {
            guard let model = model() else { return }
            // Read the selection before Wxnderlist comes forward.
            let from = Capture.frontmostApp
            QuickCapturePanel.show(model: model, item: Capture.from(from), returnTo: from)
        }
    }
}

/// The quick capture panel: a title (prefilled from what was captured), the link's
/// preview (the page's picture or the site's icon, its site and description: WxCore's
/// CapturePreview, read with LinkPreviews like the link previews elsewhere), the text that
/// comes with it, and the list it goes to (your Inbox). Add (Return) and Cancel (Esc).
/// Either way you're back in the app you were in.
final class QuickCapturePanel: NSPanel, NSTextFieldDelegate {
    let model: AppModel
    var item: SharedInbox.Item?
    let returnTo: NSRunningApplication?
    let field = NSTextField()
    let detail = NSTextField(labelWithString: "")
    let lists = NSPopUpButton()
    let card = CardView()
    /// The link's preview: its picture (or the site's icon), the site, and what the page says.
    let picture = NSImageView()
    let site = NSTextField(labelWithString: "")
    let about = NSTextField(wrappingLabelWithString: "")
    let previewRow = NSStackView()
    let addButton = NSButton(title: String(localized: "Add"), target: nil, action: nil)
    let cancelButton = NSButton(title: String(localized: "Cancel"), target: nil, action: nil)
    /// What the preview shows now (nil: no link).
    private(set) var preview: CapturePreview?

    nonisolated(unsafe) static var current: QuickCapturePanel?

    static func show(model: AppModel, item: SharedInbox.Item?, returnTo: NSRunningApplication? = nil) {
        current?.close()
        let panel = QuickCapturePanel(model: model, item: item, returnTo: returnTo)
        current = panel
        panel.present()
    }

    init(model: AppModel, item: SharedInbox.Item?, returnTo: NSRunningApplication?) {
        self.model = model
        self.item = item
        self.returnTo = returnTo
        super.init(contentRect: NSRect(x: 0, y: 0, width: 520, height: 132), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let palette = model.palette
        card.fill = palette.bgRaised
        card.border = palette.borderSubtle
        field.placeholderString = String(localized: "Capture a to-do…")
        field.stringValue = item?.title ?? ""
        field.font = palette.font(18, .medium)
        field.textColor = palette.fgPrimary
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.delegate = self
        field.cell?.lineBreakMode = .byTruncatingTail
        field.setAccessibilityLabel(String(localized: "To-do"))
        detail.font = palette.font(12)
        detail.textColor = palette.fgSecondary
        detail.lineBreakMode = .byTruncatingTail
        detail.stringValue = Self.describe(item)
        detail.isHidden = detail.stringValue.isEmpty

        // The link's preview, as the link previews elsewhere draw it.
        picture.imageScaling = .scaleProportionallyUpOrDown
        picture.wantsLayer = true
        picture.layer?.cornerRadius = 8
        picture.layer?.masksToBounds = true
        picture.layer?.backgroundColor = palette.bgSunken.cgColor
        picture.setAccessibilityLabel(String(localized: "Link preview"))
        site.font = palette.font(12, .semibold)
        site.textColor = palette.fgSecondary
        site.lineBreakMode = .byTruncatingTail
        about.font = palette.font(12)
        about.textColor = palette.fgSecondary
        about.maximumNumberOfLines = 2
        about.lineBreakMode = .byTruncatingTail
        about.preferredMaxLayoutWidth = 520 - 40 - 56 - 12
        let words = NSStackView(views: [site, about])
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = 2
        previewRow.setViews([picture, words], in: .leading)
        previewRow.alignment = .top
        previewRow.spacing = 12
        picture.translatesAutoresizingMaskIntoConstraints = false
        picture.widthAnchor.constraint(equalToConstant: 56).isActive = true
        picture.heightAnchor.constraint(equalToConstant: 56).isActive = true

        let all = (try? model.store.lists()) ?? []
        for list in all {
            lists.addItem(withTitle: list.isInbox ? String(localized: "Inbox") : list.title)
            lists.lastItem?.representedObject = list.id
        }
        if let inboxIndex = all.firstIndex(where: \.isInbox) { lists.selectItem(at: inboxIndex) }
        lists.controlSize = .small
        lists.setAccessibilityLabel(String(localized: "List"))
        // Add is the default button (Return), Cancel the cancel button (Esc).
        addButton.target = self
        addButton.action = #selector(addPressed)
        addButton.keyEquivalent = "\r"
        addButton.bezelStyle = .push
        addButton.bezelColor = palette.link
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed)
        cancelButton.keyEquivalent = "\u{1b}"
        cancelButton.bezelStyle = .push

        let content = NSView()
        let stack = NSStackView(views: [field, previewRow, detail])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.setCustomSpacing(6, after: previewRow)
        for v in [card, stack, lists, cancelButton, addButton] {
            v.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(v)
        }
        NSLayoutConstraint.activate([
            content.widthAnchor.constraint(equalToConstant: 520),
            card.topAnchor.constraint(equalTo: content.topAnchor), card.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            card.leadingAnchor.constraint(equalTo: content.leadingAnchor), card.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            field.widthAnchor.constraint(equalTo: stack.widthAnchor),
            detail.widthAnchor.constraint(equalTo: stack.widthAnchor),
            lists.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
            lists.centerYAnchor.constraint(equalTo: addButton.centerYAnchor),
            addButton.topAnchor.constraint(equalTo: stack.bottomAnchor, constant: 16),
            addButton.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
            addButton.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -14),
            cancelButton.trailingAnchor.constraint(equalTo: addButton.leadingAnchor, constant: -8),
            cancelButton.centerYAnchor.constraint(equalTo: addButton.centerYAnchor),
            addButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 72),
            cancelButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 72),
        ])
        contentView = content
        drawPreview(nil)
        // The page as read on this device: its picture (or the site's icon) and description.
        if let item, let address = item.link, preview?.fetches == true {
            Task { @MainActor [weak self] in
                let known = await LinkPreviews.shared.preview(address)
                self?.drawPreview(known.preview)
            }
        }
    }

    /// The preview row from what's known (`page`: the page as read here, nil before it is).
    func drawPreview(_ page: LinkPreview?) {
        preview = item.flatMap { CapturePreview($0, preview: page) }
        previewRow.isHidden = preview == nil
        site.stringValue = preview?.site ?? ""
        about.stringValue = preview?.description ?? ""
        about.isHidden = about.stringValue.isEmpty
        let files = item?.link.map { LinkPreviews.shared.files($0) }
        let image = (files?.image ?? files?.icon).flatMap { NSImage(contentsOf: $0) }
        picture.image = image ?? NSImage(systemSymbolName: preview?.site.hasPrefix("✉") == true ? "envelope" : "link", accessibilityDescription: nil)
        picture.imageScaling = image == nil ? .scaleNone : (files?.image != nil ? .scaleProportionallyUpOrDown : .scaleProportionallyDown)
        picture.contentTintColor = model.palette.fgSecondary
        // The panel fits what it shows (the top stays put).
        contentView?.layoutSubtreeIfNeeded()
        if let size = contentView?.fittingSize, size.height != frame.height {
            let top = frame.maxY
            setFrame(NSRect(x: frame.minX, y: top - size.height, width: frame.width, height: size.height), display: true)
        }
    }

    @objc func addPressed() { add() }
    @objc func cancelPressed() { finish() }

    /// The line under the preview: the start of the text that came with it.
    static func describe(_ item: SharedInbox.Item?) -> String {
        guard let note = item?.note?.split(whereSeparator: \.isNewline).first else { return "" }
        return "“\(note.prefix(80))”"
    }

    override var canBecomeKey: Bool { true }

    func present() {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        setFrameOrigin(NSPoint(x: screen.midX - frame.width / 2, y: screen.maxY - screen.height * 0.28 - frame.height))
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
        makeFirstResponder(field)
        field.currentEditor()?.selectAll(nil)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)): add()
        case #selector(NSResponder.cancelOperation(_:)): finish()
        default: return false
        }
        return true
    }

    override func resignKey() {
        super.resignKey()
        if isVisible { orderOut(nil) }
    }

    func add() {
        let title = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return finish() }
        var capture = item ?? SharedInbox.Item(title: title)
        capture.title = String(title.prefix(250))
        capture.listID = lists.selectedItem?.representedObject as? String
        ServicesProvider.add(capture, model: model)
        Sounds.play(.add)
        finish()
    }

    func finish() {
        orderOut(nil)
        Self.current = nil
        returnTo?.activate()
    }
}

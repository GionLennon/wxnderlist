import AppKit
import WxCore

/// The bar over a selection of writing on the page: ¶ (the styles, for the selected lines, in a
/// menu), then B, I, U (on when all the selected writing has the mark). A Liquid Glass capsule
/// that floats above the selection's first line (below it when there's no room above) in a panel
/// of its own, so the card never clips it, and it never takes the focus from the page. Pointing
/// at an option shows its name and shortcut above it at once.
@MainActor
final class PageFormatBar: NSObject {
    weak var editor: PageEditor?
    private(set) var isShown = false
    private var markButtons: [(PageMark.Name, FormatBarButton)] = []
    private let styleButton = FormatBarButton()
    private var watching: NSObjectProtocol?
    /// The option the pointer is over: its tip shows above it.
    private(set) var hovered: FormatBarButton?

    static let height: CGFloat = 32

    init(editor: PageEditor) {
        self.editor = editor
    }

    /// An option's tip: its name, and its shortcut where it has one ("Bold · ⌘B").
    static func tip(_ title: String, key: String?) -> String {
        guard let key else { return title }
        return "\(title) · ⌘\(key.uppercased())"
    }

    /// The tip of B, I or U, with the key PageEditor marks with (so a tip never shows a shortcut
    /// that doesn't work).
    static func tip(for name: PageMark.Name) -> String {
        let title = switch name {
        case .bold: String(localized: "Bold")
        case .italic: String(localized: "Italic")
        case .underline: String(localized: "Underline")
        case .code: String(localized: "Code")
        }
        return tip(title, key: PageEditor.markKeys.first { $0.value == name }?.key)
    }

    static let styleTip = String(localized: "Paragraph Style")

    private lazy var panel: NSPanel = {
        let panel = Self.floatingPanel()
        panel.hasShadow = true

        let glass = NSGlassEffectView()
        glass.cornerRadius = Self.height / 2

        styleButton.image = Self.styleImage
        styleButton.tip = Self.styleTip
        styleButton.target = self
        styleButton.action = #selector(styleClicked(_:))
        styleButton.width = 38
        styleButton.bar = self

        let symbols: [(PageMark.Name, String)] = [(.bold, "bold"), (.italic, "italic"), (.underline, "underline")]
        for (name, symbol) in symbols {
            let b = FormatBarButton()
            b.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 12, weight: .medium))
            b.tip = Self.tip(for: name)
            b.target = self
            b.action = #selector(markClicked(_:))
            b.tag = PageMark.Name.allCases.firstIndex(of: name) ?? 0
            b.bar = self
            markButtons.append((name, b))
        }

        let line = NSBox()
        line.boxType = .separator
        let stack = NSStackView(views: [styleButton, line] + markButtons.map(\.1))
        stack.spacing = 1
        stack.setCustomSpacing(4, after: styleButton)
        stack.setCustomSpacing(4, after: line)
        stack.edgeInsets = NSEdgeInsets(top: 4, left: 4, bottom: 4, right: 4)
        line.heightAnchor.constraint(equalToConstant: 16).isActive = true
        glass.contentView = stack
        panel.contentView = glass
        panel.setContentSize(NSSize(width: stack.fittingSize.width, height: Self.height))
        return panel
    }()

    /// ¶ with a small chevron: a menu opens under it.
    private static var styleImage: NSImage? {
        guard let mark = NSImage(systemSymbolName: "paragraphsign", accessibilityDescription: String(localized: "Paragraph Style"))?
                .withSymbolConfiguration(.init(pointSize: 12, weight: .medium)),
              let chevron = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 7, weight: .bold)) else { return nil }
        let gap: CGFloat = 3
        let size = NSSize(width: mark.size.width + gap + chevron.size.width, height: max(mark.size.height, chevron.size.height))
        let image = NSImage(size: size, flipped: false) { _ in
            mark.draw(in: NSRect(x: 0, y: (size.height - mark.size.height) / 2, width: mark.size.width, height: mark.size.height))
            chevron.draw(in: NSRect(x: mark.size.width + gap, y: (size.height - chevron.size.height) / 2, width: chevron.size.width, height: chevron.size.height))
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func floatingPanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = true
        return panel
    }

    // MARK: - The tip

    private let tipLabel: NSTextField = {
        let label = NSTextField(labelWithString: "")
        label.font = .systemFont(ofSize: 11, weight: .medium)
        label.textColor = .white
        return label
    }()

    private lazy var tipPanel: NSPanel = {
        let panel = Self.floatingPanel()
        panel.ignoresMouseEvents = true
        panel.hasShadow = true
        let background = NSView()
        background.wantsLayer = true
        background.layer?.cornerRadius = 7
        background.layer?.backgroundColor = NSColor(white: 0.17, alpha: 0.94).cgColor
        background.layer?.borderWidth = 1
        background.layer?.borderColor = NSColor(white: 1, alpha: 0.08).cgColor
        tipLabel.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(tipLabel)
        NSLayoutConstraint.activate([
            tipLabel.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 8),
            tipLabel.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -8),
            tipLabel.centerYAnchor.constraint(equalTo: background.centerYAnchor),
        ])
        panel.contentView = background
        return panel
    }()

    /// The tip showing now ("" when none), for the report.
    var tipShown: String { hovered?.tip ?? "" }

    /// The pointer went over an option (or off them all): its tip shows above the bar, centred on it.
    func hover(_ button: FormatBarButton?) {
        hovered?.needsDisplay = true
        hovered = isShown ? button : nil
        hovered?.needsDisplay = true
        guard let button = hovered, let window = button.window else {
            tipPanel.parent?.removeChildWindow(tipPanel)
            tipPanel.orderOut(nil)
            return
        }
        tipLabel.stringValue = button.tip
        let size = NSSize(width: ceil(tipLabel.fittingSize.width) + 16, height: 24)
        let over = window.convertToScreen(button.convert(button.bounds, to: nil))
        let origin = NSPoint(x: round(over.midX - size.width / 2), y: panel.frame.maxY + 4)
        tipPanel.setFrame(NSRect(origin: origin, size: size), display: true)
        if tipPanel.parent == nil { panel.addChildWindow(tipPanel, ordered: .above) }
        tipPanel.orderFront(nil)
    }

    /// Points at an option by name: "style", "bold", "italic", "underline" (the checks hover with this).
    func hover(named name: String) {
        _ = panel
        hover(name == "style" ? styleButton : markButtons.first { $0.0.rawValue == name }?.1)
    }

    // MARK: - Showing

    /// The selection, when the bar belongs over it: the page's text has the focus and some
    /// writing is selected.
    private var selection: (NSTextView, NSRange)? {
        guard let editor, let window = editor.textView.window, window.firstResponder === editor.textView else { return nil }
        let range = editor.textView.selectedRange()
        guard range.length > 0, range.upperBound <= editor.storage.length,
              !PageEditor.writing(in: editor.storage.attributedSubstring(from: range)).isEmpty else { return nil }
        return (editor.textView, range)
    }

    /// Shows, moves or hides the bar for the page's selection now.
    func update() {
        guard let editor, let (view, range) = selection, let window = view.window,
              let layout = view.layoutManager, let container = view.textContainer else { return hide() }
        let text = editor.storage.attributedSubstring(from: range)
        _ = panel
        for (name, b) in markButtons { b.isOn = PageEditor.allMarked(name, text) }

        // Above the selection's first line.
        let glyphs = layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        var line = NSRange()
        _ = layout.lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: &line)
        var rect = layout.boundingRect(forGlyphRange: NSIntersectionRange(glyphs, line), in: container)
        rect.origin.x += view.textContainerOrigin.x
        rect.origin.y += view.textContainerOrigin.y
        let onScreen = window.convertToScreen(view.convert(rect, to: nil))
        let size = panel.frame.size
        var origin = NSPoint(x: onScreen.minX, y: onScreen.maxY + 6)
        let room = window.contentLayoutRect.maxY + window.frame.minY
        if origin.y + size.height > room { origin.y = onScreen.minY - size.height - 6 }
        origin.x = min(max(origin.x, window.frame.minX + 8), window.frame.maxX - size.width - 8)
        panel.setFrameOrigin(origin)
        if !isShown {
            window.addChildWindow(panel, ordered: .above)
            isShown = true
        }
        if let hovered { hover(hovered) }
        // It moves with the selection when the detail scrolls.
        if watching == nil, let clip = view.enclosingScrollView?.contentView {
            clip.postsBoundsChangedNotifications = true
            watching = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: clip, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if self?.isShown == true { self?.update() } }
            }
        }
    }

    func hide() {
        guard isShown else { return }
        hover(nil)
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        isShown = false
    }

    /// Which marks show as on (for the report).
    var marksOn: [String] { markButtons.filter { $0.1.isOn }.map(\.0.rawValue) }

    /// The options in the order they show (for the report).
    var options: [String] { _ = panel; return ["style"] + markButtons.map(\.0.rawValue) }

    @objc func markClicked(_ sender: NSButton) {
        editor?.toggleMark(PageMark.Name.allCases[sender.tag])
    }

    /// The styles for the selected lines, in a menu under ¶.
    @objc func styleClicked(_ sender: NSButton) {
        hover(nil)
        styleMenu().popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.maxY + 6), in: sender)
    }

    func styleMenu() -> NSMenu {
        let menu = NSMenu()
        for (i, style) in PageEditor.lineStyles.enumerated() {
            let item = menu.addItem(withTitle: style.0, action: #selector(styleChosen(_:)), keyEquivalent: "")
            item.target = self
            item.tag = i
            item.image = NSImage(systemSymbolName: style.1, accessibilityDescription: nil)
        }
        return menu
    }

    private var checkMenu: NSMenu?

    /// Opens the style menu as a click does (the checks take its picture; it closes by itself).
    func openStyleMenu(closingAfter seconds: Double) {
        _ = panel
        let menu = styleMenu()
        checkMenu = menu
        let timer = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.checkMenu?.cancelTracking() } }
        RunLoop.main.add(timer, forMode: .common)
        defer { checkMenu = nil }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: styleButton.bounds.maxY + 6), in: styleButton)
    }

    @objc func styleChosen(_ sender: NSMenuItem) {
        chooseStyle(PageEditor.lineStyles[sender.tag].0)
    }

    /// Picks a style under ¶ by its title (the checks pick with this: a menu open waits for a person).
    func chooseStyle(_ title: String) {
        guard let style = PageEditor.lineStyles.first(where: { $0.0 == title }) else { return }
        editor?.styleSelectedLines(style.2)
    }

    /// Clicks B, I or U (the checks press with this).
    func press(_ name: PageMark.Name) {
        _ = panel
        markButtons.first { $0.0 == name }?.1.performClick(nil)
    }
}

/// One option on the format bar: a symbol, a rounded fill under the pointer and when it's on.
/// What it draws comes from `isOn` (the selection's marks) and the bar's `hovered`.
@MainActor
final class FormatBarButton: NSButton {
    weak var bar: PageFormatBar?
    var tip = "" { didSet { setAccessibilityHelp(tip) } }
    var width: CGFloat = 28 { didSet { invalidateIntrinsicContentSize() } }
    var isOn = false { didSet { if isOn != oldValue { needsDisplay = true } } }

    init() {
        super.init(frame: .zero)
        title = ""
        isBordered = false
        imagePosition = .imageOnly
        refusesFirstResponder = true
        contentTintColor = .labelColor
        setButtonType(.momentaryChange)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var intrinsicContentSize: NSSize { NSSize(width: width, height: 24) }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { bar?.hover(self) }
    override func mouseExited(with event: NSEvent) { if bar?.hovered === self { bar?.hover(nil) } }

    override func draw(_ dirtyRect: NSRect) {
        let hovered = bar?.hovered === self
        if isOn || hovered || isHighlighted {
            let fill = NSColor.labelColor.withAlphaComponent(isHighlighted ? 0.16 : isOn ? 0.12 : 0.08)
            fill.setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 7, yRadius: 7).fill()
        }
        super.draw(dirtyRect)
    }
}

import AppKit
import WxCore

/// The bar over a selection of writing on the page: B, I, U (on when all the selected writing
/// has the mark) and ¶ (the styles, for the selected lines). It floats above the selection's
/// first line (below it when there's no room above) in a panel of its own, so the card never
/// clips it, and it never takes the focus from the page.
@MainActor
final class PageFormatBar: NSObject {
    weak var editor: PageEditor?
    private(set) var isShown = false
    private var markButtons: [(PageMark.Name, NSButton)] = []
    private let styleButton = NSButton()
    private var watching: NSObjectProtocol?

    init(editor: PageEditor) {
        self.editor = editor
    }

    private lazy var panel: NSPanel = {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = true

        let background = NSVisualEffectView()
        background.material = .menu
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 8
        background.layer?.masksToBounds = true

        let size: CGFloat = 13
        let titles: [(PageMark.Name, NSAttributedString, String)] = [
            (.bold, NSAttributedString(string: "B", attributes: [.font: NSFont.systemFont(ofSize: size, weight: .bold)]), String(localized: "Bold")),
            (.italic, NSAttributedString(string: "I", attributes: [.font: NSFontManager.shared.convert(.systemFont(ofSize: size), toHaveTrait: .italicFontMask)]), String(localized: "Italic")),
            (.underline, NSAttributedString(string: "U", attributes: [.font: NSFont.systemFont(ofSize: size), .underlineStyle: NSUnderlineStyle.single.rawValue]), String(localized: "Underline")),
        ]
        for (name, title, label) in titles {
            let b = button(title, label, #selector(markClicked(_:)))
            b.setButtonType(.pushOnPushOff)
            b.tag = PageMark.Name.allCases.firstIndex(of: name) ?? 0
            markButtons.append((name, b))
        }
        let pilcrow = button(NSAttributedString(string: "¶", attributes: [.font: NSFont.systemFont(ofSize: size)]), String(localized: "Style"), #selector(styleClicked(_:)))
        styleButton.attributedTitle = pilcrow.attributedTitle
        styleButton.setAccessibilityLabel(String(localized: "Style"))
        copyLook(from: pilcrow, to: styleButton)

        let stack = NSStackView(views: markButtons.map(\.1) + [styleButton])
        stack.spacing = 2
        stack.edgeInsets = NSEdgeInsets(top: 3, left: 4, bottom: 3, right: 4)
        stack.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: background.leadingAnchor), stack.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            stack.topAnchor.constraint(equalTo: background.topAnchor), stack.bottomAnchor.constraint(equalTo: background.bottomAnchor),
        ])
        panel.contentView = background
        panel.setContentSize(stack.fittingSize)
        return panel
    }()

    private func button(_ title: NSAttributedString, _ label: String, _ action: Selector) -> NSButton {
        let b = NSButton(title: "", target: self, action: action)
        b.attributedTitle = title
        b.bezelStyle = .accessoryBarAction
        b.isBordered = true
        b.refusesFirstResponder = true
        b.setAccessibilityLabel(label)
        b.widthAnchor.constraint(equalToConstant: 28).isActive = true
        return b
    }

    private func copyLook(from: NSButton, to: NSButton) {
        to.target = self
        to.action = #selector(styleClicked(_:))
        to.bezelStyle = from.bezelStyle
        to.isBordered = true
        to.refusesFirstResponder = true
        to.widthAnchor.constraint(equalToConstant: 28).isActive = true
    }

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
        for (name, b) in markButtons { b.state = PageEditor.allMarked(name, text) ? .on : .off }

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
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        isShown = false
    }

    /// Which marks show as on (for the report).
    var marksOn: [String] { markButtons.filter { $0.1.state == .on }.map(\.0.rawValue) }

    @objc func markClicked(_ sender: NSButton) {
        editor?.toggleMark(PageMark.Name.allCases[sender.tag])
    }

    /// The styles for the selected lines, under ¶.
    @objc func styleClicked(_ sender: NSButton) {
        let menu = NSMenu()
        for (i, style) in PageEditor.lineStyles.enumerated() {
            let item = menu.addItem(withTitle: style.0, action: #selector(styleChosen(_:)), keyEquivalent: "")
            item.target = self
            item.tag = i
            item.image = NSImage(systemSymbolName: style.1, accessibilityDescription: nil)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.maxY + 4), in: sender)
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

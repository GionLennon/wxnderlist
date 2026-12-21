import AppKit
import WxCore

/// A pill under the detail's title ("When", "Who"), 28 tall (at least
/// 28 wide), rounded 8, its icon 6 from its text (13). Set, it's the row tinted toward the primary
/// colour; empty, the sub-row colour. Who, set, shows the person's 18 avatar and name.
/// Under the pointer it darkens a little (brightness 0.97).
final class ChipButton: NSButton {
    private var isDate = false
    private let icon = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private var avatar: AvatarView?
    private let stack = NSStackView()
    private var fill: NSColor = .clear
    private var hovering = false { didSet { if hovering != oldValue { needsDisplay = true } } }
    static let height = DetailLayout.pillHeight

    convenience init(symbol: String) {
        self.init(frame: .zero)
        title = ""
        isBordered = false
        focusRingType = .none
        isDate = symbol == "calendar"
        icon.image = NSImage.icon(symbol, side: 16)
        // A 16 icon (the design's stroke 1.5 is about SF Symbols' regular weight at this size).
        icon.symbolConfiguration = .init(pointSize: 13, weight: .regular)
        icon.widthAnchor.constraint(equalToConstant: 16).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 16).isActive = true
        stack.setViews([icon, label], in: .leading)
        // A long name is cut short ("…") rather than widening the pane: the split view holds the
        // panes' widths at 260, so a pill holding out at 750 would move the divider.
        label.lineBreakMode = .byTruncatingTail
        label.cell?.truncatesLastVisibleLine = true
        // In order: a name gives way first, then the date, before the row around it clips (200).
        label.setContentCompressionResistancePriority(.init(100), for: .horizontal)
        setContentCompressionResistancePriority(.init(isDate ? 180 : 150), for: .horizontal)
        stack.setClippingResistancePriority(.init(160), for: .horizontal)
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 6, bottom: 0, right: 10)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(equalToConstant: Self.height),
            widthAnchor.constraint(greaterThanOrEqualToConstant: Self.height),
        ])
    }

    override var intrinsicContentSize: NSSize {
        let lead: CGFloat = avatar == nil || avatar?.isHidden == true ? 16 : 18
        return NSSize(width: max(Self.height, stack.edgeInsets.left + lead + 6 + label.intrinsicContentSize.width + stack.edgeInsets.right), height: Self.height)
    }

    /// The whole chip is the button.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = superview.map { convert(point, from: $0) } ?? point
        // A hidden button keeps its last frame (a stack view leaves it there): it takes no clicks.
        return !isHiddenOrHasHiddenAncestor && bounds.contains(local) ? self : nil
    }

    /// `avatar`: whose picture leads a set Who (the model draws it). `member`: a set Who's name
    /// as drawn (an agent's with whose it is after it, dimmer), in place of `text`.
    func set(_ text: String, isSet: Bool, warning: Bool, palette: Palette, avatar who: (AppModel, String)? = nil, member: MemberName? = nil) {
        fill = isSet ? palette.pillsTint : palette.bgBase
        var ink = palette.pills
        if isDate {
            if isSet {
                fill = palette.localColor(warning ? "dateLateFill" : "dateFill", fallback: palette.colors.pillsTint)
            }
            ink = palette.localColor(isSet ? "dateInk" : "dateEmpty", fallback: palette.colors.pills)
        }
        // A set Who reads as a name (the text colour); the rest are actions (the primary colour, or the date's own).
        let color: NSColor = warning ? palette.fgDanger : (who != nil ? palette.fgPrimary : ink)
        label.attributedStringValue = member?.attributed(font: palette.font(13, .semibold), color: color, ownerColor: palette.fgSecondary, ownerFont: palette.font(13))
            // The ↻ of a repeating one is our icon.
            ?? (isDate ? .keys(text, font: palette.font(13, isSet ? .semibold : .regular), color: color, side: 16)
                : NSAttributedString(string: text, attributes: [.foregroundColor: color, .font: palette.font(13, isSet ? .semibold : .regular)]))
        self.text = isDate ? text : label.stringValue
        icon.contentTintColor = warning ? palette.fgDanger : ink
        if let (model, id) = who {
            if avatar == nil {
                let view = AvatarView(model: model, size: 18)
                avatar = view
                stack.insertView(view, at: 0, in: .leading)
            }
            avatar?.userID = id
            avatar?.isHidden = false
            icon.isHidden = true
            stack.edgeInsets.left = 5
        } else {
            avatar?.isHidden = true
            icon.isHidden = false
            stack.edgeInsets.left = 6
        }
        setAccessibilityTitle(member?.spoken ?? text)
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }

    /// Its words, as set (↻ too, which is drawn as an icon).
    private(set) var text = ""

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds, xRadius: DetailLayout.pillRadius, yRadius: DetailLayout.pillRadius)
        (hovering ? fill.blended(withFraction: 0.03, of: .black) ?? fill : fill).setFill()
        path.fill()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        hovering = false
    }
}

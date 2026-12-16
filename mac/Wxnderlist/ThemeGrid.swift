import AppKit
import WxCore

/// Settings ▸ Appearance's theme picker (the design's grid): a card per theme
/// in its own colours (light or dark, as the app draws now) and your font — its
/// name with a swatch, a line of sample text, and its sound. Click to choose.
final class ThemeGrid: NSScrollView {
    let model: AppModel
    private let grid = NSGridView()
    private(set) var cards: [ThemeCard] = []

    init(model: AppModel) {
        self.model = model
        super.init(frame: .zero)
        hasVerticalScroller = true
        drawsBackground = false
        borderType = .noBorder
        grid.rowSpacing = 8
        grid.columnSpacing = 8
        // Two columns: Settings is narrow.
        let columns = 2
        var row: [NSView] = []
        for theme in Theme.all {
            let card = ThemeCard(theme: theme) { [weak self] name in
                self?.model.perform { try await $0.chooseTheme(name) }
                Sounds.preview(Theme.named(name).sound)
            }
            cards.append(card)
            row.append(card)
            if row.count == columns { grid.addRow(with: row); row = [] }
        }
        if !row.isEmpty { grid.addRow(with: row + Array(repeating: NSGridCell.emptyContentView, count: columns - row.count)) }
        let flipped = FlippedView()
        grid.translatesAutoresizingMaskIntoConstraints = false
        flipped.addSubview(grid)
        flipped.translatesAutoresizingMaskIntoConstraints = false
        documentView = flipped
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: flipped.topAnchor, constant: 2),
            grid.leadingAnchor.constraint(equalTo: flipped.leadingAnchor, constant: 2),
            grid.bottomAnchor.constraint(equalTo: flipped.bottomAnchor, constant: -2),
            flipped.widthAnchor.constraint(equalTo: contentView.widthAnchor),
            heightAnchor.constraint(equalToConstant: 250),
            widthAnchor.constraint(equalToConstant: 2 * 150 + 8 + 4 + 14),
        ])
        setAccessibilityLabel(String(localized: "Themes"))
    }

    required init?(coder: NSCoder) { fatalError() }

    /// The chosen theme's card is ringed. Every card shows your font: choosing a theme keeps it.
    func draw(selected: String, dark: Bool, font: Theme.Font) {
        for card in cards {
            card.custom = model.localThemes.edits(for: card.theme).applying(to: card.theme)
            card.selected = card.theme.name == selected
            card.dark = dark
            card.shownFont = font
        }
    }
}

final class ThemeCard: NSButton {
    let theme: Theme
    var custom: Theme? { didSet { if custom != oldValue { needsDisplay = true } } }
    let onPick: (String) -> Void
    var selected = false { didSet { if selected != oldValue { needsDisplay = true; setAccessibilityValue(selected ? "selected" : nil) } } }
    var dark = false { didSet { if dark != oldValue { needsDisplay = true } } }
    var shownFont = Theme.Font.rounded { didSet { if shownFont != oldValue { needsDisplay = true } } }

    init(theme: Theme, onPick: @escaping (String) -> Void) {
        self.theme = theme
        self.onPick = onPick
        super.init(frame: .zero)
        isBordered = false
        title = ""
        target = self
        action = #selector(pick)
        setAccessibilityLabel(theme.name)
        toolTip = "\(theme.name) · ♪ \(theme.sound.rawValue.capitalized)"
        widthAnchor.constraint(equalToConstant: 150).isActive = true
        heightAnchor.constraint(equalToConstant: 72).isActive = true
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc func pick() { onPick(theme.name) }

    override func draw(_ dirtyRect: NSRect) {
        let palette = Palette(WxCore.Appearance(theme: custom ?? theme, mode: dark ? .dark : .light, fontChoice: shownFont.rawValue, soundOn: true))
        let box = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 1.5), xRadius: 10, yRadius: 10)
        palette.bgBase.setFill()
        box.fill()
        (selected ? palette.buttons : palette.borderSubtle).setStroke()
        box.lineWidth = selected ? 3 : 1
        box.stroke()
        let swatch = NSRect(x: 10, y: bounds.height - 22, width: 10, height: 10)
        palette.buttons.setFill()
        NSBezierPath(roundedRect: swatch, xRadius: 2, yRadius: 2).fill()
        let truncating = NSMutableParagraphStyle()
        truncating.lineBreakMode = .byTruncatingTail
        let name = NSAttributedString(string: theme.name, attributes: [.font: palette.font(12, .bold), .foregroundColor: palette.fgPrimary, .paragraphStyle: truncating])
        name.draw(with: NSRect(x: 26, y: bounds.height - 26, width: bounds.width - 34, height: 17), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        let sample = NSMutableAttributedString(string: "Lorem ", attributes: [.font: palette.font(11), .foregroundColor: palette.fgPrimary])
        sample.append(NSAttributedString(string: "ipsum ", attributes: [.font: palette.font(11, .bold), .foregroundColor: palette.fgPrimary]))
        sample.append(NSAttributedString(string: "dolor", attributes: [.font: palette.font(11), .foregroundColor: palette.due]))
        sample.draw(at: NSPoint(x: 10, y: bounds.height - 45))
        let sound = NSAttributedString(string: "♪ \(theme.sound.rawValue.capitalized)", attributes: [.font: palette.font(10), .foregroundColor: palette.fgSecondary])
        sound.draw(at: NSPoint(x: 10, y: 8))
    }

    override var isFlipped: Bool { false }
}

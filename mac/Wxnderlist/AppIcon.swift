import AppKit
import WxCore

/// This Mac's app icon. macOS has no alternate icons for apps, so the Dock's is set while the app
/// runs, and the app's file gets the same one as its Finder icon, which stays when it quits.
/// Classic is the app's own icon: nothing is set, and the system draws it light, dark, clear or tinted.
@MainActor enum AppIcon {
    private static let onFileKey = "appIconOnFile"
    /// What the Dock was last given.
    private static var drawn: (name: String?, dark: Bool)?

    static var choice: AppIconChoice {
        // A check starts from the same icon every time, and leaves this Mac's choice alone.
        Checks.running || Checks.hostingUnitTests ? AppIconChoice() : AppIconChoice(from: .standard)
    }

    /// Shows the choice's icon, in the app's light or dark.
    static func draw(_ palette: Palette) {
        guard !Checks.running, !Checks.hostingUnitTests else { return }
        let name = choice.icon(theme: palette.appearance.theme).dockIconPicture
        // The app's own has no light and dark here: the system draws them.
        let dark = name != nil && palette.dark
        guard drawn == nil || drawn! != (name, dark) else { return }
        drawn = (name, dark)
        let image = name.flatMap { picture($0, dark: dark) }
        NSApp.applicationIconImage = image
        // Not on a development build: signing the next build refuses an app with a Finder icon.
        #if !DEBUG
        keepOnFile(image, key: name.map { "\($0) \(dark ? "dark" : "light")" })
        #endif
    }

    /// Written once for each icon and version: an update replaces the app's file, and the icon with it.
    private static func keepOnFile(_ image: NSImage?, key: String?) {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        let key = key.map { "\($0) \(version) \(Bundle.main.bundlePath)" }
        guard UserDefaults.standard.string(forKey: onFileKey) != key else { return }
        if NSWorkspace.shared.setIcon(image, forFile: Bundle.main.bundlePath) { UserDefaults.standard.set(key, forKey: onFileKey) }
    }

    /// An icon in one of its looks, whatever the Mac's own appearance is, with the margins and
    /// shadow the system gives the other apps' icons: 512 pixels, the icon 412 of them.
    /// (The system gives an app only the light look of its Icon Composer files.)
    static func picture(_ name: String, dark: Bool) -> NSImage? {
        guard let icon = NSImage(named: name), let appearance = NSAppearance(named: dark ? .darkAqua : .aqua),
              let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 512, pixelsHigh: 512, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?.retagging(with: .displayP3),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        let shadow = NSShadow()
        shadow.shadowColor = NSColor(white: 0, alpha: 0.25)
        shadow.shadowBlurRadius = 17
        shadow.shadowOffset = NSSize(width: 0, height: -4)
        shadow.set()
        appearance.performAsCurrentDrawingAppearance { icon.draw(in: NSRect(x: 50, y: 50, width: 412, height: 412)) }
        let image = NSImage(size: bitmap.size)
        image.addRepresentation(bitmap)
        return image
    }
}

/// Settings ▸ Appearance's app icons: one per theme in a row, the one showing ringed, and Match theme.
final class AppIconRow: NSStackView {
    static let iconSize: CGFloat = 50
    let model: AppModel
    private(set) var icons: [AppIconButton] = []
    let match = NSButton(checkboxWithTitle: String(localized: "Match theme"), target: nil, action: nil)
    private var showing = Theme.named(nil)

    init(model: AppModel) {
        self.model = model
        super.init(frame: .zero)
        icons = Theme.all.map { theme in AppIconButton(theme: theme) { [weak self] in self?.choose(.picking($0)) } }
        match.target = self
        match.action = #selector(matchToggled)
        let top = NSStackView(views: [SettingsGroup.heading(String(localized: "App icon")), NSView(), match])
        let row = Self.row(icons)
        row.setAccessibilityElement(true)
        row.setAccessibilityRole(.radioGroup)
        row.setAccessibilityLabel(String(localized: "App icon"))
        orientation = .vertical
        spacing = 10
        for view in [top, row] {
            addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    /// The icons from the pane's left edge to its right.
    static func row(_ icons: [AppIconButton]) -> NSStackView {
        let row = NSStackView(views: icons)
        row.distribution = .equalSpacing
        // The smallest gap: the rings' room already keeps the icons apart, and more squeezes the last one.
        row.spacing = 0
        return row
    }

    @objc private func matchToggled() { choose(.matching(match.state == .on, showing: showing)) }

    private func choose(_ choice: AppIconChoice) {
        choice.save(to: .standard)
        AppIcon.draw(model.palette)
        draw(choice, theme: model.palette.appearance.theme, dark: model.palette.dark)
    }

    func draw(_ choice: AppIconChoice, theme: Theme, dark: Bool) {
        showing = choice.icon(theme: theme)
        match.state = choice.matchesTheme ? .on : .off
        for icon in icons {
            icon.selected = icon.theme == showing
            icon.dark = dark
        }
    }
}

/// One app icon to pick: its picture, ringed in its theme's ribbon colour when it's the one showing.
final class AppIconButton: NSButton {
    let theme: Theme
    let onPick: (Theme) -> Void
    var selected = false { didSet { if selected != oldValue { needsDisplay = true } } }
    var dark = false { didSet { if dark != oldValue { needsDisplay = true } } }
    private static let edge = CGFloat(AppIconRing.gap + AppIconRing.width)

    init(theme: Theme, onPick: @escaping (Theme) -> Void) {
        self.theme = theme
        self.onPick = onPick
        super.init(frame: .zero)
        isBordered = false
        title = ""
        target = self
        action = #selector(pick)
        toolTip = theme.name
        setAccessibilityLabel(theme.name)
        let side = AppIconRow.iconSize + 2 * Self.edge
        widthAnchor.constraint(equalToConstant: side).isActive = true
        heightAnchor.constraint(equalToConstant: side).isActive = true
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc func pick() { onPick(theme) }

    override func accessibilityRole() -> NSAccessibility.Role? { .radioButton }
    override func accessibilityValue() -> Any? { NSNumber(value: selected) }
    override var focusRingMaskBounds: NSRect { iconRect }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: iconRect, xRadius: iconRect.width * 0.235, yRadius: iconRect.width * 0.235).fill() }

    private var iconRect: NSRect { bounds.insetBy(dx: Self.edge, dy: Self.edge) }

    override func draw(_ dirtyRect: NSRect) {
        NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
            NSImage(named: theme.appIconPicture)?.draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        guard selected else { return }
        let inset = CGFloat(AppIconRing.width / 2), radius = CGFloat(AppIconRing.radius(Double(AppIconRow.iconSize)))
        let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: inset, dy: inset), xRadius: radius, yRadius: radius)
        ring.lineWidth = CGFloat(AppIconRing.width)
        Palette.color(theme.set(dark: dark).colors.ribbon).setStroke()
        ring.stroke()
    }
}

extension AppIconButton: DumpDescribed {
    var dumpDescription: String { "app icon \"\(theme.name)\"\(selected ? " chosen" : "") \(dark ? "dark" : "light")" }
}

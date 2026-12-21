import AppKit
import WxCore

/// Settings ▸ Tip Jar (docs/tip-jar.md): a way to say thanks that buys
/// nothing. The pane only appears in an app from the App Store, when the server has the tip jar on
/// and the App Store sells the tips (`TipJarStore.open`). Never in the app from the website: it
/// can't use Apple's payments, though the App Store still lists the iPhone app's tips to it.
extension SettingsWindowController {
    func addTipJarPaneIfEnabled(to tabs: NSTabViewController) {
        guard Self.fromAppStore() else { return }
        let engine = model.engine
        Task { @MainActor [weak self] in
            guard let store = await TipJarStore.open(engine), let self else { return }
            tabs.addTabViewItem(Self.tipJarPane(store: store, window: self.window))
        }
    }

    /// An app from the Mac App Store carries Apple's receipt; one from the website, or built here, doesn't.
    static func fromAppStore(_ bundle: Bundle = .main) -> Bool {
        guard let receipt = bundle.appStoreReceiptURL else { return false }
        return FileManager.default.fileExists(atPath: receipt.path)
    }

    static func tipJarPane(store: TipJarStore, window: NSWindow?) -> NSTabViewItem {
        let title = String(localized: "Tip Jar")
        let intro = NSTextField(wrappingLabelWithString: TipJar.intro)
        intro.preferredMaxLayoutWidth = 380
        let thanks = NSTextField(labelWithString: "")
        thanks.textColor = .secondaryLabelColor

        let buttons = store.tiers.map { tier, price in
            TipButton(title: "\(tier.symbol)  \(tier.label) · \(price)") { button in
                button.isEnabled = false
                Task { @MainActor in
                    defer { button.isEnabled = true }
                    thanks.stringValue = TipJar.message(await store.tip(tier)) ?? ""
                }
            }
        }

        let stack = NSStackView(views: [intro] + buttons + [thanks])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 24, left: 30, bottom: 24, right: 30)
        let controller = NSViewController()
        controller.view = stack
        controller.title = title
        stack.layoutSubtreeIfNeeded()
        controller.preferredContentSize = stack.fittingSize
        let item = NSTabViewItem(viewController: controller)
        item.label = title
        item.image = NSImage.settingsTab("heart", title)
        return item
    }
}

/// A push button that runs a closure.
final class TipButton: NSButton {
    private var run: ((NSButton) -> Void)?

    convenience init(title: String, run: @escaping (NSButton) -> Void) {
        self.init(frame: .zero)
        self.title = title
        bezelStyle = .rounded
        self.run = run
        target = self
        action = #selector(clicked)
    }

    @objc private func clicked() { run?(self) }
}

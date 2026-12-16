import AppKit
import WxCore

/// Settings ▸ Tip Jar (docs/tip-jar.md): a way to say thanks that buys
/// nothing. The pane only appears when the server says the tip jar is on, so
/// self-hosted servers and development builds never show it.
extension SettingsWindowController {
    func addTipJarPaneIfEnabled(to tabs: NSTabViewController) {
        let engine = model.engine
        Task { @MainActor [weak self] in
            guard await engine.tipJarEnabled(), let self else { return }
            let store = TipJarStore()
            await store.load()
            tabs.addTabViewItem(Self.tipJarPane(store: store, window: self.window))
        }
    }

    static func tipJarPane(store: TipJarStore, window: NSWindow?) -> NSTabViewItem {
        let title = String(localized: "Tip Jar")
        let intro = NSTextField(wrappingLabelWithString: String(localized: "Wxnderlist is free, with no ads. If it helps you, you can leave a tip. It unlocks nothing: everything stays free for everyone."))
        intro.preferredMaxLayoutWidth = 380
        let thanks = NSTextField(labelWithString: "")
        thanks.textColor = .secondaryLabelColor

        let buttons = TipJar.tiers.map { tier in
            TipButton(title: "\(tier.symbol)  \(tier.label) · \(store.price(tier))") { button in
                button.isEnabled = false
                Task { @MainActor in
                    defer { button.isEnabled = true }
                    switch try? await store.tip(tier) {
                    case .thanked?: thanks.stringValue = String(localized: "Thank you! That means a lot.")
                    case .pending?: thanks.stringValue = String(localized: "Waiting for approval. Thank you!")
                    default: break
                    }
                }
            }
        }
        for button in buttons { button.isEnabled = store.isAvailable }
        let unavailable = NSTextField(labelWithString: String(localized: "Tips aren't available in this build."))
        unavailable.textColor = .secondaryLabelColor
        unavailable.isHidden = store.isAvailable

        let stack = NSStackView(views: [intro] + buttons + [unavailable, thanks])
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
        item.image = NSImage(systemSymbolName: "heart", accessibilityDescription: title)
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

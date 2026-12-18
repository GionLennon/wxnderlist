import SwiftUI
import WxCore

/// Settings ▸ Tip Jar (docs/tip-jar.md): a way to say thanks that buys nothing. Settings shows it
/// only when the server has it on and the App Store can sell the tips (`TipJarStore.open`).
struct TipJarSection: View {
    let store: TipJarStore
    @State private var message: String?
    @State private var busy = false

    var body: some View {
        SettingsCard {
            ForEach(store.tiers, id: \.tier.id) { tier, price in
                Button { buy(tier) } label: {
                    HStack {
                        Text("\(tier.symbol)  \(tier.label)")
                        Spacer()
                        Text(price).foregroundStyle(Color.secondary)
                    }
                }
                .disabled(busy)
                .accessibilityIdentifier("tip-\(tier.id)")
            }
            if let message { Text(message).foregroundStyle(.secondary).accessibilityIdentifier("tip-message") }
        } footer: {
            Text(TipJar.intro)
        }
    }

    func buy(_ tier: TipJar.Tier) {
        busy = true
        message = nil
        Task {
            message = TipJar.message(await store.tip(tier))
            busy = false
        }
    }
}

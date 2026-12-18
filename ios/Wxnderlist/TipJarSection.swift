import SwiftUI
import WxCore

/// Settings ▸ Tip Jar (docs/tip-jar.md): a way to say thanks that buys
/// nothing. Only shows when the server says the tip jar is on, so self-hosted
/// servers and development builds never show it.
struct TipJarSection: View {
    @Environment(Session.self) var session
    @State private var enabled = false
    @State private var store: TipJarStore?
    @State private var message: String?
    @State private var busy = false

    var body: some View {
        Group {
            if enabled, let store {
                SettingsCard {
                    ForEach(TipJar.tiers) { tier in
                        Button {
                            buy(tier, store)
                        } label: {
                            HStack {
                                Text("\(tier.symbol)  \(tier.label)")
                                Spacer()
                                Text(store.price(tier)).foregroundStyle(.secondary)
                            }
                        }
                        .disabled(busy || !store.isAvailable)
                    }
                    if let message { Text(message).foregroundStyle(.secondary) }
                } header: {
                    Text("Tip Jar")
                } footer: {
                    Text(store.isAvailable
                         ? "Wxnderlist is free, with no ads. A tip unlocks nothing: everything stays free for everyone."
                         : "Tips aren't available in this build.")
                }
            }
        }
        .task {
            guard await session.engine.tipJarEnabled() else { return }
            let store = TipJarStore()
            await store.load()
            self.store = store
            enabled = true
        }
    }

    func buy(_ tier: TipJar.Tier, _ store: TipJarStore) {
        busy = true
        Task {
            defer { busy = false }
            switch try? await store.tip(tier) {
            case .thanked?: message = String(localized: "Thank you! That means a lot.")
            case .pending?: message = String(localized: "Waiting for approval. Thank you!")
            default: break
            }
        }
    }
}

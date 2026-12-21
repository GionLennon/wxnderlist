import Foundation
#if canImport(StoreKit)
import StoreKit
#endif

/// The tip jar (docs/tip-jar.md): a way to say thanks that buys nothing.
/// The apps pay through Apple's in-app purchase; the server only says
/// whether to show it (off on self-hosted servers unless their owner turns it on).
public enum TipJar {
    public struct Tier: Sendable, Equatable, Identifiable {
        public let id: String
        public let label: String
        public let symbol: String
        /// The price on the web; the apps show the App Store's, in local currency.
        public let usd: String
    }

    /// The same everywhere (fixtures/tip_jar.json).
    public static let tiers: [Tier] = [
        Tier(id: "cookie", label: "A cookie", symbol: "🍪", usd: "1"),
        Tier(id: "coffee", label: String(localized: "A coffee"), symbol: "☕️", usd: "3"),
        Tier(id: "lunch", label: String(localized: "A lunch"), symbol: "🥪", usd: "8"),
        Tier(id: "thanks", label: String(localized: "A big thank-you"), symbol: "💚", usd: "20"),
    ]

    /// The App Store product for a tier: the app's bundle id plus `.tip.<tier>`.
    public static func productID(bundleID: String, tier: String) -> String { "\(bundleID).tip.\(tier)" }

    /// How buying a tip ended.
    public enum Outcome: Equatable, Sendable { case thanked, pending, cancelled, failed }

    /// What the app says afterwards (nil: nothing, they changed their mind).
    public static func message(_ outcome: Outcome) -> String? {
        switch outcome {
        case .thanked: "Thank you! That means a lot."
        case .pending: "Waiting for approval. Thank you!"
        case .cancelled: nil
        case .failed: "That didn't work. Please try again later."
        }
    }

    public static let intro = "Wxnderlist is free, with no ads. If it helps you, you can leave a tip. It unlocks nothing: everything stays free for everyone."
}

extension SyncEngine {
    /// Whether this server shows the tip jar (online; false when it can't say).
    public func tipJarEnabled() async -> Bool {
        guard let reply = try? await transport.request("GET", "/tip_jar", [:]) else { return false }
        return reply["enabled"]?.boolValue == true
    }
}

#if canImport(StoreKit)
/// Buying a tip with StoreKit. Only builds from the App Store or TestFlight can, and only once the
/// products are set up in App Store Connect. Elsewhere (the Mac app from the website, development
/// builds) there are none, and the apps don't show the tip jar.
@MainActor
public final class TipJarStore {
    public private(set) var products: [String: Product] = [:]
    let bundleID: String

    public init(bundleID: String = Bundle.main.bundleIdentifier ?? "") {
        self.bundleID = bundleID
    }

    /// Asks the App Store for the tiers' products and local prices.
    public func load() async {
        let ids = TipJar.tiers.map { TipJar.productID(bundleID: bundleID, tier: $0.id) }
        let found = (try? await Product.products(for: ids)) ?? []
        products = Dictionary(found.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    }

    /// The tip jar to show: nil when the server has it off, or the App Store has nothing to sell here.
    public static func open(_ engine: SyncEngine) async -> TipJarStore? {
        guard await engine.tipJarEnabled() else { return nil }
        let store = TipJarStore()
        await store.load()
        return store.tiers.isEmpty ? nil : store
    }

    /// The tiers the App Store sells, each with its price in local currency.
    public var tiers: [(tier: TipJar.Tier, price: String)] {
        TipJar.tiers.compactMap { tier in product(tier).map { (tier, $0.displayPrice) } }
    }

    private func product(_ tier: TipJar.Tier) -> Product? { products[TipJar.productID(bundleID: bundleID, tier: tier.id)] }

    /// For the app's whole life, from launch: finishes tips that came through outside `tip`
    /// (a parent approved it later, or the app was closed halfway). Apple offers them again until they're finished.
    public static func finishLateTips() -> Task<Void, Never> {
        Task { for await result in Transaction.updates { if case .verified(let tip) = result { await tip.finish() } } }
    }

    /// Leaves a tip. A tip is consumable: it's finished at once, and nothing is unlocked or stored.
    public func tip(_ tier: TipJar.Tier) async -> TipJar.Outcome {
        guard let product = product(tier), let result = try? await product.purchase() else { return .failed }
        switch result {
        case .success(.verified(let transaction)):
            await transaction.finish()
            return .thanked
        case .success(.unverified): return .failed
        case .pending: return .pending
        case .userCancelled: return .cancelled
        @unknown default: return .failed
        }
    }
}
#endif

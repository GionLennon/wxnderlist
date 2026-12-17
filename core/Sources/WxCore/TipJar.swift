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
        /// Shown until the App Store answers with the real, local price.
        public let usd: String
    }

    /// The same three everywhere (fixtures/tip_jar.json).
    public static let tiers: [Tier] = [
        Tier(id: "coffee", label: String(localized: "A coffee"), symbol: "☕️", usd: "3"),
        Tier(id: "lunch", label: String(localized: "A lunch"), symbol: "🥪", usd: "8"),
        Tier(id: "thanks", label: String(localized: "A big thank-you"), symbol: "💚", usd: "20"),
    ]

    /// The App Store product for a tier: the app's bundle id plus `.tip.<tier>`.
    public static func productID(bundleID: String, tier: String) -> String { "\(bundleID).tip.\(tier)" }
}

extension SyncEngine {
    /// Whether this server shows the tip jar (online; false when it can't say).
    public func tipJarEnabled() async -> Bool {
        guard let reply = try? await transport.request("GET", "/tip_jar", [:]) else { return false }
        return reply["enabled"]?.boolValue == true
    }
}

#if canImport(StoreKit)
/// Buying a tip with StoreKit. Products exist only once they're set up in
/// App Store Connect (or a StoreKit configuration file in Xcode); until then
/// `load` finds none and the apps say tips aren't available in this build.
@MainActor
public final class TipJarStore {
    public enum Outcome: Equatable { case thanked, cancelled, pending }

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

    public var isAvailable: Bool { !products.isEmpty }

    /// The price to show for a tier: the store's, in local currency, or the fixture's.
    public func price(_ tier: TipJar.Tier) -> String {
        products[TipJar.productID(bundleID: bundleID, tier: tier.id)]?.displayPrice ?? "$\(tier.usd)"
    }

    /// Leaves a tip. A tip is consumable: it's finished at once, and nothing is unlocked or stored.
    public func tip(_ tier: TipJar.Tier) async throws -> Outcome {
        guard let product = products[TipJar.productID(bundleID: bundleID, tier: tier.id)] else { return .cancelled }
        switch try await product.purchase() {
        case .success(let verification):
            if case .verified(let transaction) = verification { await transaction.finish() }
            return .thanked
        case .pending: return .pending
        case .userCancelled: return .cancelled
        @unknown default: return .cancelled
        }
    }
}
#endif

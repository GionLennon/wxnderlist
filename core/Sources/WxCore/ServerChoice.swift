import Foundation

/// The servers the apps know by name: ours, and for development builds our staging server and
/// this Mac. Any other one is typed (`SignInServer`).
public enum ServerChoice: String, CaseIterable, Sendable {
    case production, staging, thisMac

    /// The same servers also answer at the wxnderlist.app names (`formerURLs`).
    public static let productionURL = "https://app.wxlist.app"
    public static let stagingURL = "https://staging.wxlist.app"
    /// The same servers' earlier names.
    public static let formerURLs: [String: ServerChoice] = [
        "https://app.wxnderlist.app": .production,
        "https://staging.wxnderlist.app": .staging,
    ]
    public static let thisMacURL: String = {
        #if DEBUG
        // The signed-out checks point it where nothing answers: port 4000 may be anyone's server.
        if let url = ProcessInfo.processInfo.environment["WX_THIS_MAC_URL"] { return url }
        #endif
        return "http://localhost:4000"
    }()

    public var title: String {
        switch self {
        case .production: String(localized: "Wxnderlist")
        case .staging: String(localized: "Wxnderlist (staging)")
        case .thisMac: String(localized: "This Mac (development)")
        }
    }

    public var url: String {
        switch self {
        case .production: Self.productionURL
        case .staging: Self.stagingURL
        case .thisMac: Self.thisMacURL
        }
    }

    /// The one at this address, under any of its names.
    static func named(_ address: String) -> ServerChoice? { allCases.first { $0.url == address } ?? formerURLs[address] }

    /// A development (Debug) build's quick choices, apart from the rest of the screen; none in a
    /// release. "This Mac" only where it's reachable as localhost (the Mac app and the simulator).
    public static func quick(development: Bool, thisMac: Bool = true) -> [ServerChoice] {
        guard development else { return [] }
        return thisMac ? [.production, .staging, .thisMac] : [.production, .staging]
    }
}

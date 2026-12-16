import Foundation

/// Push notifications from the apps' side (docs/push.md). The server pushes
/// only when no copy of yours is likely to have shown it already; each app
/// copy says how it's being used (`InUse`) and registers its device
/// (`PushDevice`) over the user channel. `SocketTransport` keeps both and says
/// them again on every fresh connection: the server forgets a copy when its
/// socket closes.
public enum InUse: String, Sendable, Equatable {
    /// In front where you'd see what's new: holds pushes back (the iPhone in front).
    case active
    /// Being used, but not where you'd see what's new: pushes still come.
    case present
    /// Idle, locked, asleep, or (iPhone) in the background.
    case away

    /// Two minutes without any input is away.
    public static let idleAfter: TimeInterval = 120

    /// The Mac: never active, even in front. With the app open you may still
    /// not notice an assignment or a comment (it shows nowhere you'd look), so
    /// a Mac never holds a push back; being used, it's present, else away
    /// (idle, the screen locked, or asleep). `appActive` stays for the day it
    /// knows whether you'd see it (Backend: "Push only what you wouldn't have seen").
    public static func mac(appActive: Bool, idleSeconds: TimeInterval, screenLocked: Bool, asleep: Bool) -> InUse {
        if screenLocked || asleep || idleSeconds >= idleAfter { return .away }
        return .present
    }

    /// The iPhone: in front is active, anything else away (a phone's banner
    /// for another app's push is the push itself).
    public static func iPhone(foreground: Bool) -> InUse { foreground ? .active : .away }
}

/// This copy's device, as the server keeps it (`push_devices`).
public struct PushDevice: Equatable, Sendable {
    /// APNs' device token, in hex.
    public let token: String
    /// `ios` or `macos`.
    public let platform: String
    /// `sandbox` or `production`.
    public let environment: String
    public let bundleID: String

    public init(token: String, platform: String, environment: String, bundleID: String) {
        self.token = token
        self.platform = platform
        self.environment = environment
        self.bundleID = bundleID
    }

    public init(token: Data, platform: String, environment: String, bundleID: String) {
        self.init(token: Self.hex(token), platform: platform, environment: environment, bundleID: bundleID)
    }

    public static func hex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }

    var payload: JSONValue {
        ["token": .string(token), "platform": .string(platform), "environment": .string(environment), "bundle_id": .string(bundleID)]
    }

    /// Which APNs a build's tokens belong to, from how it was signed: its
    /// embedded provisioning profile (`embedded.mobileprovision` on the iPhone,
    /// `Contents/embedded.provisionprofile` on the Mac). `aps-environment`
    /// `development` (an Xcode build, `make ios-device`) is the sandbox;
    /// anything else, or no profile at all (the App Store strips it), is
    /// production. Not `#if DEBUG`: a Release build installed from Xcode still
    /// gets sandbox tokens.
    public static func environment(profile: Data?) -> String {
        guard let profile, let plist = plist(inProfile: profile),
            let entitlements = plist["Entitlements"] as? [String: Any]
        else { return "production" }
        let aps = entitlements["aps-environment"] ?? entitlements["com.apple.developer.aps-environment"]
        return (aps as? String) == "development" ? "sandbox" : "production"
    }

    /// A profile is a signed envelope (CMS) around a plain XML plist.
    static func plist(inProfile data: Data) -> [String: Any]? {
        guard let start = data.range(of: Data("<?xml".utf8)),
            let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex)
        else { return nil }
        let xml = data[start.lowerBound..<end.upperBound]
        return (try? PropertyListSerialization.propertyList(from: Data(xml), format: nil)) as? [String: Any]
    }

    /// The embedded profile of the running app, if it has one.
    public static func embeddedProfile(bundle: Bundle = .main) -> Data? {
        let urls = [
            bundle.url(forResource: "embedded", withExtension: "mobileprovision"),
            bundle.bundleURL.appendingPathComponent("Contents/embedded.provisionprofile"),
        ]
        for case let url? in urls { if let data = try? Data(contentsOf: url) { return data } }
        return nil
    }
}

/// Settings ▸ Push notifications: what to say about this device, and the one
/// thing to offer (docs/push.md). The same rules on the Mac and the iPhone;
/// each app says them in its own words.
public enum PushSetting {
    /// The system's permission to show this app's notifications.
    public enum Permission: Sendable, Equatable {
        case notAsked, denied
        /// The iPhone's provisional kind: to Notification Center, no banner or sound.
        case quiet
        case allowed
    }

    public enum Status: Sendable, Equatable {
        /// Not connected yet: whether the server sends pushes isn't known.
        case connecting
        /// The server has no APNs key (a self-hosted one, say): nothing to turn on.
        case serverOff
        case notAsked, denied, quiet
        /// Turned off on this device (here, not in the system's settings).
        case off
        case turningOn, on
    }

    public enum Action: Sendable, Equatable {
        /// Ask for permission (the system shows its question, once).
        case ask
        /// Asked and refused: only the system's settings can change it.
        case openSystemSettings
        case turnOn, turnOff
    }

    public static func state(permission: Permission, serverOn: Bool?, wanted: Bool, registered: Bool) -> (status: Status, action: Action?) {
        guard let serverOn else { return (.connecting, nil) }
        guard serverOn else { return (.serverOff, nil) }
        switch permission {
        case .denied: return (.denied, .openSystemSettings)
        case .notAsked: return (.notAsked, .ask)
        case .quiet, .allowed:
            guard wanted else { return (.off, .turnOn) }
            if permission == .quiet { return (.quiet, .ask) }
            return registered ? (.on, .turnOff) : (.turningOn, .turnOff)
        }
    }

    /// This device's choice, on unless turned off here.
    public static var wanted: Bool {
        get { !UserDefaults.standard.bool(forKey: "pushOff") }
        set { UserDefaults.standard.set(!newValue, forKey: "pushOff") }
    }
}

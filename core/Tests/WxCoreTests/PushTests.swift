import Foundation
import Testing
@testable import WxCore

/// A user channel that says push is on and records what each connection was told.
final class PushServer: WebSocketConnector, @unchecked Sendable {
    let lock = NSLock()
    private var _events: [[String]] = []
    let pushOn: Bool

    init(pushOn: Bool = true) { self.pushOn = pushOn }

    /// Per connection: its events after the join, as "event state-or-token".
    var events: [[String]] { lock.withLock { _events } }

    func connect(to url: URL) async throws -> WebSocketConnection {
        lock.withLock { _events.append([]) }
        let pushOn = pushOn
        return FakeSocket { [weak self] frame, socket in
            guard let self, let parts = frame.arrayValue, let event = parts[3].stringValue else { return }
            if event == "phx_join" {
                socket.reply(to: frame, status: "ok", response: ["push": .bool(pushOn)])
                return
            }
            guard parts[2] == "user:me" else {  // heartbeats
                socket.reply(to: frame, status: "ok", response: [:])
                return
            }
            let detail = parts[4]["state"]?.stringValue ?? parts[4]["token"]?.stringValue ?? ""
            self.lock.withLock { self._events[self._events.count - 1].append("\(event) \(detail)".trimmingCharacters(in: .whitespaces)) }
            socket.reply(to: frame, status: "ok", response: event == "push_device" ? ["push": .bool(pushOn)] : [:])
        }
    }
}

struct PushTests {
    let device = PushDevice(token: Data([0x0a, 0xff, 0x01]), platform: "ios", environment: "sandbox", bundleID: "app.wxlist")

    @Test func tokensAreHex() {
        #expect(device.token == "0aff01")
    }

    @Test func theMacIsPresentWhenUsedAndAwayWhenIdleLockedOrAsleep() {
        // Never active, even in front: you may not notice an assignment with the app open.
        #expect(InUse.mac(appActive: true, idleSeconds: 5, screenLocked: false, asleep: false) == .present)
        #expect(InUse.mac(appActive: false, idleSeconds: 5, screenLocked: false, asleep: false) == .present)
        #expect(InUse.mac(appActive: true, idleSeconds: 119, screenLocked: false, asleep: false) == .present)
        #expect(InUse.mac(appActive: true, idleSeconds: 120, screenLocked: false, asleep: false) == .away)
        #expect(InUse.mac(appActive: true, idleSeconds: 0, screenLocked: true, asleep: false) == .away)
        #expect(InUse.mac(appActive: false, idleSeconds: 0, screenLocked: false, asleep: true) == .away)
        #expect(InUse.iPhone(foreground: true) == .active)
        #expect(InUse.iPhone(foreground: false) == .away)
    }

    func profile(_ entitlements: String) -> Data {
        // The plist sits inside binary signature bytes, as in a real profile.
        let xml = """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
            <plist version="1.0"><dict><key>Name</key><string>Wx</string>
            <key>Entitlements</key><dict>\(entitlements)</dict></dict></plist>
            """
        return Data([0x30, 0x82, 0x00, 0xff, 0x06]) + Data(xml.utf8) + Data([0xa0, 0x82, 0x00, 0x3c, 0x3c])
    }

    @Test func theEnvironmentComesFromTheEmbeddedProfile() {
        #expect(PushDevice.environment(profile: profile("<key>aps-environment</key><string>development</string>")) == "sandbox")
        #expect(PushDevice.environment(profile: profile("<key>aps-environment</key><string>production</string>")) == "production")
        // The Mac's key.
        #expect(PushDevice.environment(profile: profile("<key>com.apple.developer.aps-environment</key><string>development</string>")) == "sandbox")
        // The App Store strips the profile; a profile without push, or unreadable, is production too.
        #expect(PushDevice.environment(profile: nil) == "production")
        #expect(PushDevice.environment(profile: profile("")) == "production")
        #expect(PushDevice.environment(profile: Data([1, 2, 3])) == "production")
    }

    final class Count: @unchecked Sendable {
        let lock = NSLock()
        var n = 0
        func add() { lock.withLock { n += 1 } }
        var value: Int { lock.withLock { n } }
    }

    @Test func theJoinReplySaysWhetherPushIsOn() async throws {
        let on = SocketTransport(baseURL: URL(string: "http://test")!, token: "t", userID: "me", connector: PushServer(pushOn: true))
        #expect(await on.pushOn == nil)
        let asked = Count()
        await on.onPushOn { asked.add() }
        #expect(asked.value == 0)  // it doesn't connect by itself
        try await on.ensureConnected()
        #expect(await on.pushOn == true)
        #expect(asked.value == 1)
        // Once: not again on the next connection.
        await on.disconnect()
        try await on.ensureConnected()
        #expect(asked.value == 1)
        // Already known: at once.
        await on.onPushOn { asked.add() }
        #expect(asked.value == 2)

        let off = SocketTransport(baseURL: URL(string: "http://test")!, token: "t", userID: "me", connector: PushServer(pushOn: false))
        await off.onPushOn { asked.add() }
        try await off.ensureConnected()
        #expect(await off.pushOn == false)
        #expect(asked.value == 2)
    }

    @Test func inUseIsSaidWhenItChangesAndAgainOnAFreshConnection() async throws {
        let server = PushServer()
        let transport = SocketTransport(baseURL: URL(string: "http://test")!, token: "t", userID: "me", connector: server)
        // Not connected: kept for the connection, not connecting just to say it.
        await transport.setInUse(.active)
        #expect(server.events.isEmpty)
        try await transport.ensureConnected()
        await transport.setInUse(.active)  // no change, nothing said
        await transport.setInUse(.present)
        #expect(await transport.registerPush(device))
        #expect(server.events == [["in_use active", "in_use present", "push_device 0aff01"]])

        // The server forgot this copy with the old socket: both said again.
        await transport.disconnect()
        try await transport.ensureConnected()
        #expect(server.events.last == ["in_use present", "push_device 0aff01"])

        // Away is how a new channel starts: nothing to say. Removed: not said again.
        await transport.setInUse(.away)
        await transport.removePush()
        await transport.disconnect()
        try await transport.ensureConnected()
        #expect(server.events[1] == ["in_use present", "push_device 0aff01", "in_use away", "push_device_remove"])
        #expect(server.events.last == [])
    }

    @Test func aServerWithoutPushRefusesTheDevice() async throws {
        let server = PushServer(pushOn: false)
        let transport = SocketTransport(baseURL: URL(string: "http://test")!, token: "t", userID: "me", connector: server)
        #expect(await transport.registerPush(device) == false)
        #expect(await transport.pushRegistered == false)
        // Refused: not said again on the next connection.
        await transport.disconnect()
        try await transport.ensureConnected()
        #expect(server.events.last == [])
    }

    @Test func settingsSayWhatThisDeviceDoesAndOfferOneThing() {
        typealias S = PushSetting
        // Before connecting, and on a server without APNs: nothing to offer.
        #expect(S.state(permission: .allowed, serverOn: nil, wanted: true, registered: false) == (.connecting, nil))
        #expect(S.state(permission: .allowed, serverOn: false, wanted: true, registered: false) == (.serverOff, nil))
        // The system's permission first: ask, or only its settings can change a refusal.
        #expect(S.state(permission: .notAsked, serverOn: true, wanted: true, registered: false) == (.notAsked, .ask))
        #expect(S.state(permission: .denied, serverOn: true, wanted: true, registered: false) == (.denied, .openSystemSettings))
        #expect(S.state(permission: .denied, serverOn: true, wanted: false, registered: false) == (.denied, .openSystemSettings))
        // Allowed: this device's own switch.
        #expect(S.state(permission: .allowed, serverOn: true, wanted: true, registered: true) == (.on, .turnOff))
        #expect(S.state(permission: .allowed, serverOn: true, wanted: true, registered: false) == (.turningOn, .turnOff))
        #expect(S.state(permission: .allowed, serverOn: true, wanted: false, registered: false) == (.off, .turnOn))
        // The iPhone's quiet kind: asking for more is what's left (unless it's off here).
        #expect(S.state(permission: .quiet, serverOn: true, wanted: true, registered: true) == (.quiet, .ask))
        #expect(S.state(permission: .quiet, serverOn: true, wanted: false, registered: false) == (.off, .turnOn))
    }
}

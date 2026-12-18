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

    @Test func theDeviceIsSaidAgainOnAFreshConnectionUntilItsRemoved() async throws {
        let server = PushServer()
        let transport = SocketTransport(baseURL: URL(string: "http://test")!, token: "t", userID: "me", connector: server)
        try await transport.ensureConnected()
        #expect(await transport.registerPush(device))
        #expect(server.events == [["push_device 0aff01"]])

        await transport.disconnect()
        try await transport.ensureConnected()
        #expect(server.events.last == ["push_device 0aff01"])

        // Removed: not said again.
        await transport.removePush()
        await transport.disconnect()
        try await transport.ensureConnected()
        #expect(server.events[1] == ["push_device 0aff01", "push_device_remove"])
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
        // Allowed: the system's settings turn it off; what was turned off here is turned on here.
        #expect(S.state(permission: .allowed, serverOn: true, wanted: true, registered: true) == (.on, .openSystemSettings))
        #expect(S.state(permission: .allowed, serverOn: true, wanted: true, registered: false) == (.turningOn, .openSystemSettings))
        #expect(S.state(permission: .allowed, serverOn: true, wanted: false, registered: false) == (.off, .turnOn))
        // No token: a build without the entitlement says so and offers nothing; another failure can be tried again.
        for permission in [S.Permission.allowed, .notAsked, .denied] {
            #expect(S.state(permission: permission, serverOn: true, wanted: true, registered: false, failure: .notSigned) == (.unavailable, nil))
        }
        #expect(S.state(permission: .allowed, serverOn: true, wanted: true, registered: false, failure: .other) == (.failed, .turnOn))
        #expect(S.state(permission: .allowed, serverOn: true, wanted: true, registered: true, failure: .other) == (.on, .openSystemSettings))
        #expect(S.state(permission: .allowed, serverOn: false, wanted: true, registered: false, failure: .notSigned) == (.serverOff, nil))
        #expect(S.Failure(NSError(domain: NSCocoaErrorDomain, code: 3000)) == .notSigned)
        #expect(S.Failure(URLError(.timedOut)) == .other)
        // The iPhone's quiet kind: asking for more is what's left (unless it's off here).
        #expect(S.state(permission: .quiet, serverOn: true, wanted: true, registered: true) == (.quiet, .ask))
        #expect(S.state(permission: .quiet, serverOn: true, wanted: false, registered: false) == (.off, .turnOn))
    }
}

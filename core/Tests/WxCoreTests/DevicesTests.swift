import Foundation
import Testing
@testable import WxCore

/// Settings ▸ Account ▸ Signed in on (fixtures/devices.json, read by the server's tests too).
@Suite struct DevicesTests {
    struct Spec: Decodable { let kinds: [[String]]; let last_used: [[JSONValue]], models: [[String]] }

    func device(_ name: String, used: String? = nil, current: Bool = false) -> WxCore.Device {
        WxCore.Device(id: name, name: name, createdAt: "2026-12-01T08:00:00Z", lastUsedAt: used, current: current)
    }

    @Test func aNameSaysWhatItIs() throws {
        for pair in try Fixtures.load("devices.json", as: Spec.self).kinds {
            #expect(device(pair[0]).kind.rawValue == pair[1], "\(pair[0])")
        }
    }

    /// An iPhone signs in under its model's name, which still says it's a phone.
    @Test func anIPhoneIsCalledByItsModel() throws {
        for pair in try Fixtures.load("devices.json", as: Spec.self).models {
            #expect(WxCore.Device.name(model: pair[0]) == pair[1])
        }
        for name in WxCore.Device.models.values { #expect(device(name).kind == .phone, "\(name)") }
    }

    @Test func lastUsedCountsWholeDays() throws {
        for pair in try Fixtures.load("devices.json", as: Spec.self).last_used {
            #expect(WxCore.Device.lastUsed(days: Int(pair[0].intValue ?? -1)) == pair[1].stringValue)
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = try #require("2026-12-17T00:30:00Z".timestamp)
        // An hour ago, but yesterday.
        #expect(device("Mac", used: "2026-12-16T23:30:00.123456Z").lastUsed(now: now, calendar: calendar) == "Yesterday")
        // Never used since it signed in.
        #expect(device("Mac").lastUsed(now: now, calendar: calendar) == "16 days ago")
    }

    @Test func theOneYoureOnIsFirst() {
        let devices = [device("iPhone"), device("Mac", current: true), device("Web")]
        #expect(WxCore.Device.listed(devices).map(\.name) == ["Mac", "iPhone", "Web"])
    }
}

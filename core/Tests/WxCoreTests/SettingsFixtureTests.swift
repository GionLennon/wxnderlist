import Foundation
import Testing
@testable import WxCore

@Suite struct SettingsFixtureTests {
    /// WxCore's defaults must be values the server accepts (fixtures/settings.json).
    @Test func defaultsAreAllowedByTheServer() throws {
        let data = try Data(contentsOf: Fixtures.directory.appendingPathComponent("settings.json"))
        let spec = try JSONDecoder().decode(JSONValue.self, from: data)["settings"]?.objectValue ?? [:]
        // Retired settings are still accepted (older apps send them) but have no default.
        let retired = Set(try JSONDecoder().decode(JSONValue.self, from: data)["retired"]?.arrayValue?.compactMap(\.stringValue) ?? [])
        #expect(retired == ["new_lists_mixed", "detail_style", "background_photo"])
        #expect(Set(spec.keys) == Set(Store.settingDefaults.keys).union(retired))
        for (key, value) in Store.settingDefaults {
            if let allowed = spec[key]?.arrayValue {
                #expect(allowed.contains(.string(value)), "\(key) = \(value)")
            } else if let pattern = spec[key]?["pattern"]?.stringValue {
                #expect(value.range(of: pattern, options: .regularExpression) != nil, "\(key) = \(value)")
            }
        }
    }
}

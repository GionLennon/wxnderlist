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

    /// The words Settings shows are the fixture's, in its order, and name every value the server accepts.
    @Test func optionsAreTheFixtures() throws {
        struct Spec: Decodable { let settings: [String: JSONValue]; let labels: [String: [[String]]] }
        let spec = try Fixtures.load("settings.json", as: Spec.self)
        for (key, labels) in spec.labels {
            let keys = key == "smart_list" ? spec.settings.keys.filter { $0.hasPrefix("smart_list.") } : [key]
            #expect(!keys.isEmpty)
            for key in keys {
                #expect(SettingOptions.of(key) == labels.map { SettingOptions.Option($0[0], $0[1]) }, "\(key)")
                #expect(Set(labels.map { JSONValue.string($0[1]) }) == Set(spec.settings[key]?.arrayValue ?? []), "\(key)")
            }
        }
        #expect(SettingOptions.of("sounds") == nil)
    }
}

import Foundation
import Testing
@testable import WxCore

@Suite struct AccountSettingsTests {
    @Test func weekStartsWhereChosen() throws {
        let store = try Store()
        #expect(store.firstWeekday() == 2)
    }
}

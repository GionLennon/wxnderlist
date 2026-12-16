import XCTest

/// Scrolling the home screen of an account the size of a real one, measured: the hitches while
/// it scrolls and slows (XCTest's scrolling metric) and how often the home screen and its rows
/// are made again (the app's draw counts): a row doesn't read the store as it scrolls into view,
/// and the screen isn't made again as the title passes under the bar. bin/ios-scroll-check seeds
/// the account first through wx, so nothing syncs while it scrolls (TEST_RUNNER_WX_SCROLL_EMAIL: 4
/// folders, 40 lists, 10 to-dos in each), and runs this; without it this is skipped.
final class HomeScrollTests: XCTestCase {
    static var server: String { ProcessInfo.processInfo.environment["WX_SERVER_URL"] ?? "http://localhost:4000" }

    @MainActor func testScrollingTheHomeScreen() throws {
        guard let email = ProcessInfo.processInfo.environment["WX_SCROLL_EMAIL"] else {
            throw XCTSkip("no seeded account: run bin/ios-scroll-check")
        }
        let app = XCUIApplication()
        app.launchEnvironment = ["WX_SERVER_URL": Self.server, "WX_SIGN_IN_EMAIL": email, "WX_ROUTE": "home", "WX_ACTIONS": "wait:3000", "WX_PROFILE_SQL": "1"]
        app.launch()
        let done = app.descendants(matching: .any).matching(identifier: "automation-done").firstMatch
        XCTAssert(done.waitForExistence(timeout: 120), "the app's automation didn't finish:\n\(app.debugDescription)")
        let list = app.collectionViews.firstMatch
        XCTAssert(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'List 10'")).firstMatch.waitForExistence(timeout: 60), "the lists aren't there")
        let draws = app.descendants(matching: .any).matching(identifier: "draws").firstMatch
        let before = (draws.value as? String) ?? ""
        let options = XCTMeasureOptions()
        options.iterationCount = 5
        measure(metrics: [XCTOSSignpostMetric.scrollingAndDecelerationMetric], options: options) {
            list.swipeUp(velocity: .fast)
            list.swipeDown(velocity: .fast)
        }
        let after = (draws.value as? String) ?? ""
        print("WX-DRAWS before: \(before)")
        print("WX-DRAWS after: \(after)")
        func value(_ key: String, _ text: String) -> Int {
            text.split(separator: " ").first { $0.hasPrefix(key + "=") }.flatMap { Int($0.dropFirst(key.count + 1)) } ?? 0
        }
        // Scrolling reads what it shows, not the store: the screen is made again only when the store
        // changes (a late sync, a minute's tick: 2 or 3 times), and the rows ask the store for
        // little (about 1,000 statements).
        XCTAssertLessThanOrEqual(value("home", after) - value("home", before), 5, "the home screen was made again as it scrolled: \(before) → \(after)")
        XCTAssertLessThan(value("sql", after) - value("sql", before), 4000, "scrolling read the store too much: \(before) → \(after)")
    }
}

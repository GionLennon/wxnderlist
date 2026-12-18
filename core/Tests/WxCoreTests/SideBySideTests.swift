import Testing
@testable import WxCore

struct SideBySideTests {
    private let todo: (String) -> Bool = { $0.hasPrefix("todo") }

    @Test func onlyAnOpenFoldingPhoneWiderThanTallShowsHalves() {
        #expect(SideBySide.shows(width: 951, tall: true))
        // Open, turned the other way; closed; a large iPhone on its side.
        #expect(!SideBySide.shows(width: 669, tall: true))
        #expect(!SideBySide.shows(width: 466, tall: true))
        #expect(!SideBySide.shows(width: 956, tall: false))
    }

    @Test func theHalvesMeetInTheMiddleOfTheWindow() {
        #expect(SideBySide.halves(width: 951, leading: 0, trailing: 0) == (475.5, 475.5))
        // A safe area on one side only: that half has less room inside, and the middle stays.
        let uneven = SideBySide.halves(width: 900, leading: 51, trailing: 0)
        #expect(uneven == (424.5, 475.5))
        #expect(51 + uneven.left == uneven.right)
    }

    @Test func theToDosAreOnTheRight() {
        #expect(SideBySide.split(["list", "todo a", "todo b"], isTodo: todo) == (["list"], ["todo a", "todo b"]))
        #expect(SideBySide.split(["list"], isTodo: todo) == (["list"], []))
        #expect(SideBySide.split(["todo a"], isTodo: todo) == ([], ["todo a"]))
        #expect(SideBySide.split([String](), isTodo: todo) == ([], []))
    }

    @Test func goingSomewhereOnTheLeftClosesTheToDo() {
        let path = ["list", "todo a"]
        #expect(SideBySide.leftWent(to: [], from: path, isTodo: todo) == [])
        #expect(SideBySide.leftWent(to: ["other"], from: path, isTodo: todo) == ["other"])
        // The same place again isn't going anywhere.
        #expect(SideBySide.leftWent(to: ["list"], from: path, isTodo: todo) == path)
    }

    @Test func aLinkedToDoOpensOverTheOneOnTheRight() {
        let path = ["list", "todo a"]
        #expect(SideBySide.rightWent(to: ["todo b"], from: path, isTodo: todo) == ["list", "todo a", "todo b"])
        #expect(SideBySide.rightWent(to: [], from: ["list", "todo a", "todo b"], isTodo: todo) == path)
    }

    /// The iPad's panes: the to-do stays narrow, and in every iPad's window the list has the most room.
    @Test func padPanes() {
        #expect(PadPanes.todo(window: 1376) == 385)  // 13-inch, landscape
        #expect(PadPanes.todo(window: 1032) == 352)  // and portrait
        #expect(PadPanes.todo(window: 2000) == 440)
        for window in [1133.0, 1180, 1210, 1366, 1376] {
            let todo = PadPanes.todo(window: window)
            #expect(window - PadPanes.lists.usual - todo > max(todo, PadPanes.lists.usual), "\(window)")
        }
        for window in [744.0, 820, 834, 1024, 1032] { #expect(window - PadPanes.todo(window: window) > PadPanes.todo(window: window), "\(window)") }
    }
}

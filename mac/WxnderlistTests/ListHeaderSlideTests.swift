import AppKit
import Testing
@testable import Wxnderlist

/// The list's header follows the sidebar as it slides: in the window's top row while the sidebar
/// shows, under the toolbar once it's hidden, and in between while it moves (never a jump).
@MainActor
struct ListHeaderSlideTests {
    let below: CGFloat = 58
    var inRow: CGFloat { TaskListViewController.titleInRow }

    @Test func shownSidebarKeepsTheHeaderInTheTopRow() {
        for x: CGFloat in [248, 249, 280, 320] {
            #expect(TaskListViewController.titleTop(listX: x, belowToolbar: below) == inRow)
        }
    }

    @Test func hiddenSidebarPutsTheHeaderUnderTheToolbar() {
        #expect(TaskListViewController.titleTop(listX: 0, belowToolbar: below) == below)
    }

    @Test func fullScreenPutsTheHeaderUnderTheToolbarsStrip() {
        for x: CGFloat in [0, 124, 248, 320] {
            #expect(TaskListViewController.titleTop(listX: x, belowToolbar: below, fullScreen: true) == below)
        }
    }

    @Test func slidingMovesTheHeaderInSmallSteps() {
        // The sidebar's slide, a point at a time: the header moves the same way each step, and
        // never more than a few pixels between two of them.
        var last = TaskListViewController.titleTop(listX: 248, belowToolbar: below)
        for x in stride(from: CGFloat(247), through: 0, by: -1) {
            let top = TaskListViewController.titleTop(listX: x, belowToolbar: below)
            #expect(top >= last)
            #expect(top - last <= 1)
            last = top
        }
        #expect(last == below)
    }

    @Test func halfwayIsHalfwayDown() {
        let top = TaskListViewController.titleTop(listX: 124, belowToolbar: below)
        #expect(abs(top - (inRow + below) / 2) <= 0.5)
    }
}

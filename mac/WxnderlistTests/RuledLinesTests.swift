import AppKit
import Testing
@testable import Wxnderlist

/// The ruled lines under a list's rows (its empty state): 1.5 thick with round ends.
@MainActor @Suite struct RuledLinesTests {
    @Test func aRuleIsOneAndAHalfThickWithRoundEnds() {
        let rule = TaskTableView.rule(at: 100, width: 400)
        let box = rule.bounds
        #expect(box.height == 1.5)
        #expect(box.midY == 100)
        #expect(box.minX == 8)
        #expect(box.maxX == 392)
        // Round ends: the corners are cut away, a point just inside the box's corner isn't in the line.
        #expect(!rule.contains(NSPoint(x: box.minX + 0.05, y: box.minY + 0.05)))
        #expect(!rule.contains(NSPoint(x: box.maxX - 0.05, y: box.maxY - 0.05)))
        #expect(rule.contains(NSPoint(x: box.midX, y: box.midY)))
    }
}

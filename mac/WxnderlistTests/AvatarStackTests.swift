import AppKit
import CoreText
import Testing
import WxCore
@testable import Wxnderlist

/// A list header's stacked pictures (WxCore's AvatarStack.header, the same on the iPhone):
/// the initials of a picture partly under the next one stay whole, so "RH" under "MO" never
/// reads as "RI".
@MainActor @Suite struct AvatarStackTests {
    /// Two letters' ink, as the pictures draw them (SF semibold at the stack's size).
    func inkWidth(_ initials: String, size: Double) -> Double {
        let font = NSFont.systemFont(ofSize: size, weight: .semibold)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: initials, attributes: [.font: font]))
        let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return CTLineGetImageBounds(line, context).width
    }

    @Test func coveredInitialsStayWhole() {
        let stack = AvatarStack.header
        for initials in ["RH", "MO", "SO", "MW", "WM", "WW"] {
            let ink = inkWidth(initials, size: stack.initialsSize)
            #expect(ink <= stack.widestWholeInitials, "\(initials) is \(ink) wide; a covered picture shows \(stack.widestWholeInitials)")
        }
    }

    /// The mask cuts the next picture's disc, with the gap, out of the one before it.
    @Test func theMaskCutsTheNextDiscWithItsGap() throws {
        let stack = AvatarStack.header
        let mask = try #require(TaskListViewController.cutout(stack) as? CAShapeLayer)
        let path = try #require(mask.path)
        let outside = -mask.frame.minX
        func shown(_ x: Double, _ y: Double) -> Bool { path.contains(CGPoint(x: outside + x, y: outside + y), using: .evenOdd) }
        let mid = stack.size / 2
        #expect(shown(stack.uncovered - 0.2, mid))
        #expect(!shown(stack.uncovered + 0.2, mid))
        #expect(shown(mid, mid))
    }
}

import Foundation
import Testing
@testable import WxCore

struct ActionMotionTests {
    @Test func crossLandsIndependentlyOfBox() {
        let start = ActionMotion(milliseconds: 0)
        #expect(start.boxScale == 0.65)
        #expect(start.crossOpacity == 0)
        #expect(ActionMotion(milliseconds: 75).crossScale == 0.85)
        let peak = ActionMotion(milliseconds: 176)
        #expect(peak.boxScale == 1.1)
        #expect(peak.boxTurn == 3)
        #expect(peak.crossOpacity == 1)
        #expect(peak.strike > 0 && peak.strike < 1)
    }

    @Test func clothRespectsAvailableRoomAndNeverScalesTheStar() {
        let peak = ActionMotion(milliseconds: 128)
        #expect(peak.stretch(height: 39, room: 9) == 1.07)
        #expect(peak.stretch(height: 51, room: 0) == 1)
        #expect(peak.stretch(height: 48, room: 2) * 48 <= 50)
        #expect(ActionMotion(milliseconds: 75).starScale == 0.85)
        #expect(ActionMotion(milliseconds: 143).starTurn == 2)
        // The star is done by 240 ms.
        let done = ActionMotion(milliseconds: 240)
        #expect(done.stretch(height: 39, room: 9) == 1 && done.starScale == 1 && done.starTurn == 0 && done.starOpacity == 1)
        for t in 0...320 {
            let frame = ActionMotion(milliseconds: Double(t))
            #expect(frame.starScale >= 0.85 && frame.starScale <= 1.08)
            #expect(frame.crossScale >= 0.85)
        }
    }

    @Test func actionsExpireAndDoNotFollowReusedRows() {
        let now = Date(timeIntervalSince1970: 100)
        var actions = ActionMotion.Starts()
        actions.begin(.star("a"), at: now)
        #expect(actions.start(.star("b"), at: now) == nil)
        #expect(actions.start(.check("a"), at: now) == nil)
        #expect(actions.start(.star("a"), at: now) == now)
        #expect(actions.start(.star("a"), at: now.addingTimeInterval(0.33)) == nil)
        let end = ActionMotion(milliseconds: 320)
        #expect(end.boxScale == 1 && end.boxTurn == 0 && end.crossScale == 1 && end.strike == 1)
        #expect(end.stretch(height: 39, room: 9) == 1 && end.starScale == 1 && end.starTurn == 0)
    }
}

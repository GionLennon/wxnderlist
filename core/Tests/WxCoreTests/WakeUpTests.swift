import Foundation
import Testing
@testable import WxCore

struct WakeUpTests {
    @Test func afterTheIntervalRunsOutTheNextWaitStillWaits() async {
        // Once the interval has won a wait, the next one waits again: if it returned at
        // once, the app would sync without stopping.
        let wakeUp = WakeUp()
        let clock = ContinuousClock()
        var started = clock.now
        await wakeUp.wait(upTo: .milliseconds(50))
        #expect(clock.now - started >= .milliseconds(50))

        started = clock.now
        await wakeUp.wait(upTo: .milliseconds(200))
        #expect(clock.now - started >= .milliseconds(200))
    }

    @Test func aNudgeEndsTheWaitEarly() async {
        let wakeUp = WakeUp()
        Task {
            try? await Task.sleep(for: .milliseconds(20))
            await wakeUp.nudge()
        }
        let clock = ContinuousClock()
        let started = clock.now
        await wakeUp.wait(upTo: .seconds(10))
        #expect(clock.now - started < .seconds(5))
    }

    @Test func aNudgeWhileNobodyWaitsIsKeptForTheNextWait() async {
        let wakeUp = WakeUp()
        await wakeUp.nudge()
        await wakeUp.nudge()
        let clock = ContinuousClock()
        var started = clock.now
        await wakeUp.wait(upTo: .seconds(10))
        #expect(clock.now - started < .seconds(5))
        // Two nudges make one early wake-up, not two.
        started = clock.now
        await wakeUp.wait(upTo: .milliseconds(100))
        #expect(clock.now - started >= .milliseconds(100))
    }

    @Test func anOldTimerDoesNotEndALaterWait() async {
        let wakeUp = WakeUp()
        // The first wait ends by a nudge; its 100 ms timer is still running.
        Task {
            try? await Task.sleep(for: .milliseconds(10))
            await wakeUp.nudge()
        }
        await wakeUp.wait(upTo: .milliseconds(100))
        let clock = ContinuousClock()
        let started = clock.now
        await wakeUp.wait(upTo: .milliseconds(300))
        #expect(clock.now - started >= .milliseconds(300))
    }
}

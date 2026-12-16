import AuthenticationServices
import Foundation
import Testing
@testable import Wxnderlist

/// Sign in with Apple in the Mac download: Apple calls the session's handler on its own queue, so
/// it can't be the main actor's (the app's default), or Swift stops the app. The handler is called here the way Apple calls it, off the main
/// thread: it mustn't trap, and the main actor gets what happened.
@Suite struct WebSignInTests {
    func call(_ callback: URL?, _ error: (any Error)?) async -> (URL?, SignInWindowController.WebSignInProblem?, Bool) {
        await withCheckedContinuation { done in
            nonisolated(unsafe) let handler = SignInWindowController.onMain { url, problem in
                done.resume(returning: (url, problem, Thread.isMainThread))
            }
            DispatchQueue.global().async { handler(callback, error) }
        }
    }

    @Test func calledOffTheMainThreadItFinishesOnIt() async {
        let back = URL(string: "wxnderlist://apple-sign-in?code=abc")!
        let (url, problem, onMain) = await call(back, nil)
        #expect(url == back && problem == nil && onMain)
    }

    @Test func cancelledAndFailedAreToldApart() async {
        let cancelled = ASWebAuthenticationSessionError(.canceledLogin)
        #expect(await call(nil, cancelled).1 == .cancelled)
        let failed = NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "No connection"])
        #expect(await call(nil, failed).1 == .failed("No connection"))
    }
}

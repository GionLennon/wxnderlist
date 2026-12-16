import Foundation
import Testing
@testable import WxCore

/// An alert built from a server refusal says something a person can read, not "WxCore.ApiError error 1".
@Suite struct ApiErrorTests {
    @Test func theServersOwnWordsComeFirst() {
        let error = ApiError(status: 422, body: ["error": "invalid", "message": "A name can't be empty."])
        #expect(error.localizedDescription == "A name can't be empty.")
    }

    @Test func otherwiseWhatTheStatusMeans() {
        #expect(ApiError(status: 403, body: [:]).localizedDescription == "You don't have access to that.")
        #expect(ApiError(status: 409, body: ["error": "conflict"]).localizedDescription == "It changed somewhere else meanwhile. Try again.")
        #expect(ApiError(status: 503, body: [:]).localizedDescription == "The server had a problem. Try again later.")
        #expect(ApiError(status: 422, body: ["error": "invalid"]).localizedDescription == "The server couldn't do that.")
    }
}

import Foundation
import Testing
@testable import WxCore

@Suite(.enabled(if: serverURL != nil), .serialized)
struct GuestTests {
    @Test func tryingItThenKeepingItWithAnEmail() async throws {
        let url = try #require(serverURL)
        #expect(await EmailAuth.signInOptions(baseURL: url)?.tryIt == true)
        let (session, email) = try await EmailAuth.tryWithoutAccount(baseURL: url, device: "Test")
        #expect(email.hasSuffix(".invalid"))
        let phone = try await Device.with(session)
        try await phone.engine.sync()
        #expect(try phone.store.me()?.isGuest == true)
        let list = try await phone.engine.createList(title: "Trip")
        let task = try await phone.engine.createTask(listID: list.id, title: "Pack")
        try await phone.engine.sync()
        await #expect(throws: ApiError.self) { try await phone.engine.invite(email: "someone@example.com", toList: list.id) }

        let mine = "guest-\(UUIDv7.generate())@example.com"
        let code = try #require(try await phone.engine.requestEmailCode(mine).devCode)
        await #expect(throws: ApiError.self) { try await phone.engine.addEmail(mine, code: code == "000000" ? "111111" : "000000") }
        #expect(try phone.store.me()?.isGuest == true)
        try await phone.engine.addEmail(mine, code: code)
        #expect(try phone.store.me()?.isGuest == false)
        #expect(try phone.store.me()?.email == mine)

        // Another device signs in with that email and finds everything.
        let laptop = try await phone.anotherDevice(email: mine)
        try await laptop.engine.sync()
        #expect(try laptop.store.fetch(TaskRecord.self, id: task.id)?.title == "Pack")
    }
}

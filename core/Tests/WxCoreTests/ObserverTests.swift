import Foundation
import Synchronization
import Testing
@testable import WxCore

@Suite struct ObserverTests {
    @Test func observerFiresAfterEachCommitUntilCancelled() async throws {
        let store = try Store()
        let count = Atomic<Int>(0)
        let observer = try store.observe { count.add(1, ordering: .relaxed) }
        try store.write { db in try ListRecord(id: "l1", revision: 1, title: "Home").insert(db) }
        try store.write { db in try TaskRecord(id: "t1", revision: 1, listID: "l1", title: "Milk", position: "a0").insert(db) }
        try await Task.sleep(for: .milliseconds(50))
        #expect(count.load(ordering: .relaxed) >= 2)
        observer.cancel()
        let before = count.load(ordering: .relaxed)
        try store.write { db in try TaskRecord(id: "t2", revision: 1, listID: "l1", title: "Eggs", position: "a1").insert(db) }
        try await Task.sleep(for: .milliseconds(50))
        #expect(count.load(ordering: .relaxed) == before)
    }
}

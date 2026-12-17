import Foundation
#if canImport(CoreSpotlight)
import CoreSpotlight
import UniformTypeIdentifiers
#endif

/// Open to-dos in system search (Spotlight on the Mac and iPhone). The apps
/// call `update` after changes (it's cheap when nothing changed) and open a
/// to-do when someone picks a result (the item's id is the to-do's id; its
/// domain is the list's id).
public final class SpotlightIndex: @unchecked Sendable {
    public static let shared = SpotlightIndex()
    public static let activityType = "com.apple.corespotlightitem"

    /// What was last indexed, to send only changes.
    private var indexed: [String: String] = [:]
    private let queue = DispatchQueue(label: "wx.spotlight")

    /// The entries for the store's open to-dos: id → (title, list name, signature).
    public static func entries(_ store: Store) throws -> [(id: String, listID: String, title: String, list: String, due: String?, signature: String)] {
        let lists = Dictionary(uniqueKeysWithValues: try store.lists().map { ($0.id, $0.isInbox ? String(localized: "Inbox") : $0.title) })
        return try store.fetchAll(TaskRecord.self).compactMap { t in
            guard !t.completed, let list = lists[t.listID] else { return nil }
            return (t.id, t.listID, t.title, list, t.dueDate, "\(t.title)|\(list)|\(t.dueDate ?? "")")
        }
    }

    /// Indexes new and changed to-dos and removes gone ones. Returns how many are indexed.
    @discardableResult
    public func update(_ store: Store) -> Int {
        guard let entries = try? Self.entries(store) else { return indexed.count }
        return queue.sync {
            let current = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0.signature) })
            let changed = entries.filter { indexed[$0.id] != $0.signature }
            let gone = indexed.keys.filter { current[$0] == nil }
            #if canImport(CoreSpotlight)
            if !changed.isEmpty {
                let items = changed.map { e -> CSSearchableItem in
                    let attributes = CSSearchableItemAttributeSet(contentType: .text)
                    attributes.title = e.title
                    attributes.contentDescription = e.due.map { "\(e.list) · due \($0)" } ?? e.list
                    return CSSearchableItem(uniqueIdentifier: e.id, domainIdentifier: e.listID, attributeSet: attributes)
                }
                CSSearchableIndex.default().indexSearchableItems(items)
            }
            if !gone.isEmpty { CSSearchableIndex.default().deleteSearchableItems(withIdentifiers: Array(gone)) }
            #endif
            indexed = current
            return indexed.count
        }
    }

    /// Forget everything (signing out).
    public func clear() {
        queue.sync { indexed = [:] }
        #if canImport(CoreSpotlight)
        CSSearchableIndex.default().deleteAllSearchableItems()
        #endif
    }

    #if canImport(Darwin)
    /// The to-do id from a Spotlight result's user activity.
    public static func taskID(from activity: NSUserActivity) -> String? {
        #if canImport(CoreSpotlight)
        return activity.userInfo?[CSSearchableItemActivityIdentifier] as? String
        #else
        return nil
        #endif
    }
    #endif
}

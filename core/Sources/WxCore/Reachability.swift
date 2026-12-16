import Foundation
#if canImport(Network)
import Network
#endif

/// The network as the sync loop sees it: whether there's a way out, and over
/// which interfaces (Wi-Fi, cellular, wired…).
public struct NetworkState: Sendable, Equatable {
    public var online: Bool
    public var interfaces: Set<String>

    public init(online: Bool, interfaces: Set<String> = []) {
        self.online = online
        self.interfaces = interfaces
    }

    /// What a change of network means for the sync loop.
    public enum Reaction: Sendable, Equatable {
        /// Nothing to do.
        case none
        /// Back online, or on another way out (Wi-Fi to cellular): the socket
        /// may be dead without knowing it, so drop it and sync now.
        case reconnect
        /// Gone offline: nothing to do until it's back (syncs would only fail).
        case offline
    }

    /// `previous` nil: the first state seen (the app just started; its own first sync handles it).
    public static func reaction(from previous: NetworkState?, to now: NetworkState) -> Reaction {
        guard let previous else { return .none }
        if !now.online { return previous.online ? .offline : .none }
        if !previous.online { return .reconnect }
        return previous.interfaces == now.interfaces ? .none : .reconnect
    }
}

/// Tells the sync coordinator when the network changes (NWPathMonitor where
/// there is one; nothing elsewhere, like the CLI on Linux).
final class NetworkWatcher: @unchecked Sendable {
    #if canImport(Network)
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "wx.network")
    #endif

    func start(_ onChange: @escaping @Sendable (NetworkState) -> Void) {
        #if canImport(Network)
        monitor.pathUpdateHandler = { path in
            var kinds = Set<String>()
            for (type, name) in [(NWInterface.InterfaceType.wifi, "wifi"), (.cellular, "cellular"), (.wiredEthernet, "wired"), (.other, "other"), (.loopback, "loopback")]
            where path.usesInterfaceType(type) { kinds.insert(name) }
            onChange(NetworkState(online: path.status == .satisfied, interfaces: kinds))
        }
        monitor.start(queue: queue)
        #endif
    }

    func stop() {
        #if canImport(Network)
        monitor.cancel()
        #endif
    }
}

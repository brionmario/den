import Foundation
import KinemaServices
import Network
import Observation

/// Finds folder servers on this network with Bonjour, for the setup page and for a computer whose address changed.
@MainActor
@Observable
final class FolderFinder {
    struct Found: Identifiable, Equatable {
        /// The server's own ID, the same wherever it is.
        let id: String
        let name: String
        let endpoint: NWEndpoint
    }

    private(set) var found: [Found] = []
    /// The network can't be searched, usually because Local Network access is off.
    private(set) var blocked = false
    @ObservationIgnored private var browser: NWBrowser?

    func start() {
        guard browser == nil else { return }
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: "_filora._tcp", domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let list = results.compactMap { r -> Found? in
                guard case .service(let name, _, _, _) = r.endpoint else { return nil }
                var id = name
                if case .bonjour(let txt) = r.metadata, let own = txt["id"] { id = own }
                return Found(id: id, name: name, endpoint: r.endpoint)
            }
            Task { @MainActor in
                var seen = Set<String>()
                self?.found = list.sorted { $0.name < $1.name }.filter { seen.insert($0.id).inserted }
            }
        }
        browser.stateUpdateHandler = { [weak self] state in
            let blocked: Bool
            switch state {
            case .waiting, .failed: blocked = true
            default: blocked = false
            }
            Task { @MainActor in self?.blocked = blocked }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    func stop() {
        browser?.cancel()
        browser = nil
        found = []
    }

    /// Where the server with this ID is now, looking for a few seconds.
    static func locate(_ id: String) async -> (host: String, port: Int)? {
        let finder = FolderFinder()
        finder.start()
        defer { finder.stop() }
        for _ in 0..<16 {
            try? await Task.sleep(for: .milliseconds(250))
            if Task.isCancelled { return nil }
            if let hit = finder.found.first(where: { $0.id == id }) { return await address(hit.endpoint) }
        }
        return nil
    }

    /// The address behind a Bonjour name: a short connection says where it leads.
    static func address(_ endpoint: NWEndpoint) async -> (host: String, port: Int)? {
        let parameters = NWParameters.tcp
        if let ip = parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options { ip.version = .v4 }
        let connection = NWConnection(to: endpoint, using: parameters)
        defer { connection.cancel() }
        let done = Locked(false)
        return await withCheckedContinuation { next in
            @Sendable func finish(_ value: (host: String, port: Int)?) {
                let first = done.withLock { was -> Bool in defer { was = true }; return !was }
                if first { next.resume(returning: value) }
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    guard case .hostPort(let host, let port)? = connection.currentPath?.remoteEndpoint else { return finish(nil) }
                    // "192.168.1.20%en0": the part after % only means something on this device.
                    finish((String("\(host)".split(separator: "%")[0]), Int(port.rawValue)))
                case .failed, .cancelled: finish(nil)
                default: break
                }
            }
            connection.start(queue: .global(qos: .userInitiated))
            DispatchQueue.global().asyncAfter(deadline: .now() + 5) { finish(nil) }
        }
    }
}

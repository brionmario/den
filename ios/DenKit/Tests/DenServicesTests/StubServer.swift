// A stand-in for OkHttp's MockWebServer: each StubServer owns a made-up host,
// answers from a queue (or a dispatcher) and records what was asked.
import Foundation
@testable import DenServices

struct Recorded: Sendable {
    let method: String
    let url: URL
    let headers: [String: String]
    let body: String?

    var path: String { url.path }

    func query(_ name: String) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
    }
}

final class StubServer: @unchecked Sendable {
    let host = "\(UUID().uuidString.lowercased()).test"
    private let lock = NSLock()
    private var queue: [(Int, String)] = []
    private var recorded: [Recorded] = []
    private var taken = 0
    var dispatcher: (@Sendable (Recorded) -> (Int, String))? {
        get { lock.withLock { _dispatcher } }
        set { lock.withLock { _dispatcher = newValue } }
    }
    private var _dispatcher: (@Sendable (Recorded) -> (Int, String))?

    private static let installed: Void = {
        Http.install(protocols: [StubProtocol.self])
        debridPollDelay.withLock { $0 = 0.001 }
    }()

    init() {
        _ = Self.installed
        StubProtocol.servers.withLock { $0[host] = self }
    }

    deinit {
        let h = host
        StubProtocol.servers.withLock { $0[h] = nil }
    }

    /** The base URL for a provider, ending in a slash. */
    func url(_ path: String = "/") -> String { "https://\(host)\(path)" }

    func reply(_ code: Int, _ body: String = "") {
        lock.withLock { queue.append((code, body)) }
    }

    func reply(_ body: String) { reply(200, body) }

    var requestCount: Int { lock.withLock { recorded.count } }

    /** The next request not yet taken, in the order they came. */
    func takeRequest() -> Recorded {
        lock.withLock {
            let r = recorded[taken]
            taken += 1
            return r
        }
    }

    func answer(_ r: Recorded) -> (Int, String) {
        lock.lock()
        recorded.append(r)
        let d = _dispatcher
        if d == nil, !queue.isEmpty {
            let next = queue.removeFirst()
            lock.unlock()
            return next
        }
        lock.unlock()
        return d?(r) ?? (500, "no reply queued")
    }
}

final class StubProtocol: URLProtocol, @unchecked Sendable {
    static let servers = Locked<[String: StubServer]>([:])

    override class func canInit(with request: URLRequest) -> Bool {
        guard let host = request.url?.host else { return false }
        return servers.withLock { $0[host] != nil }
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let host = url.host, let server = Self.servers.withLock({ $0[host] }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        var body: Data? = request.httpBody
        if body == nil, let stream = request.httpBodyStream {
            var data = Data()
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let n = stream.read(&buffer, maxLength: buffer.count)
                if n <= 0 { break }
                data.append(buffer, count: n)
            }
            stream.close()
            body = data
        }
        let recorded = Recorded(
            method: request.httpMethod ?? "GET",
            url: url,
            headers: request.allHTTPHeaderFields ?? [:],
            body: body.map { String(decoding: $0, as: UTF8.self) }
        )
        let (code, text) = server.answer(recorded)
        let response = HTTPURLResponse(url: url, statusCode: code, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(text.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

/** Parses JSON text in a test. */
func json(_ text: String) -> JSON {
    try! JSON.parse(text)
}

// Ported from android/app/src/main/java/com/yeshandev/kinematv/data/Http.kt at 5570daf.
import Foundation

/** Why a provider call failed. Messages are safe to show: no URLs, tokens or bodies. */
public enum ProviderException: Error, Sendable, Equatable, LocalizedError {
    case network
    case credentialRejected(service: String)
    case rateLimited(service: String)
    case service(service: String, detail: String)
    case malformed(service: String)
    case tooLarge(service: String)
    /** What the paired computer says it couldn't do, such as reach a service or find its key. */
    case computer(String)
    /** The prepared job can't serve this file (any more); prepare again. */
    case fileNotFound(service: String)

    public var message: String {
        switch self {
        case .network: return "Couldn't reach the service. Check the connection and try again."
        case .credentialRejected(let s): return "\(s) refused its key. Replace it on your computer's admin page."
        case .rateLimited(let s): return "\(s) is busy. Try again in a minute."
        case .service(let s, let detail): return "\(s): \(detail)"
        case .malformed(let s): return "\(s) sent a response The Den can't read."
        case .tooLarge(let s): return "\(s) sent too much data."
        case .computer(let words): return words
        case .fileNotFound(let s): return "\(s) no longer has this file. Try again."
        }
    }

    public var errorDescription: String? { message }
}

/** An HTTP request as the providers build it. */
public struct HttpRequest: Sendable {
    public var url: URL
    public var method: String = "GET"
    public var headers: [String: String] = [:]
    public var body: Data?

    public init(url: URL, method: String = "GET", headers: [String: String] = [:], body: Data? = nil) {
        self.url = url
        self.method = method
        self.headers = headers
        self.body = body
    }

    /** A form POST (`application/x-www-form-urlencoded`), as OkHttp's FormBody writes it. */
    public static func form(_ url: URL, _ fields: [(String, String)], headers: [String: String] = [:]) -> HttpRequest {
        var h = headers
        h["Content-Type"] = "application/x-www-form-urlencoded"
        let body = fields.map { formEncode($0.0) + "=" + formEncode($0.1) }.joined(separator: "&")
        return HttpRequest(url: url, method: "POST", headers: h, body: Data(body.utf8))
    }

    /** A `multipart/form-data` POST of text fields. */
    public static func multipart(_ url: URL, _ fields: [(String, String)], headers: [String: String] = [:]) -> HttpRequest {
        let boundary = "filora-" + UUID().uuidString
        var h = headers
        h["Content-Type"] = "multipart/form-data; boundary=\(boundary)"
        var body = ""
        for (name, value) in fields {
            let quoted = name.replacingOccurrences(of: "\"", with: "%22").replacingOccurrences(of: "\r", with: "%0D").replacingOccurrences(of: "\n", with: "%0A")
            body += "--\(boundary)\r\nContent-Disposition: form-data; name=\"\(quoted)\"\r\n\r\n\(value)\r\n"
        }
        body += "--\(boundary)--\r\n"
        return HttpRequest(url: url, method: "POST", headers: h, body: Data(body.utf8))
    }

    static func formEncode(_ text: String) -> String {
        var out = ""
        for b in text.utf8 {
            switch b {
            case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "0")...UInt8(ascii: "9"),
                 UInt8(ascii: "-"), UInt8(ascii: "_"), UInt8(ascii: "."), UInt8(ascii: "*"):
                out.append(Character(UnicodeScalar(b)))
            case UInt8(ascii: " "):
                out.append("+")
            default:
                out += String(format: "%%%02X", b)
            }
        }
        return out
    }
}

/**
 * Shared HTTP rules (from kinema's adapters): bounded timeouts, no redirects so
 * a bearer token can never follow one, and a cap on response size.
 */
public enum Http {
    /** The detail of the failure for a 404: the service answered that it has no such thing. */
    static let notFound = "not found"

    /** How a client treats redirects. */
    public enum Client: Sendable {
        /** Provider APIs: no redirects at all. 8 s to connect, 20 s for the whole call. */
        case api
        /** Cinemeta catalogs: redirects only to Cinemeta's own HTTPS hosts. 15 s for the whole call. */
        case catalog
        /** Images, subtitle files: redirects allowed; they never carry provider tokens. */
        case media
        /** IntroDB: small answers that must never hold up the player. 4 s for the whole call. */
        case quick
    }

    static let cinemetaHosts: Set<String> = ["v3-cinemeta.strem.io", "cinemeta-catalogs.strem.io"]

    /** Extra URL protocols put in front of the network, for tests. Set before the first request. */
    public static func install(protocols: [AnyClass]) {
        sessions.withLock { $0 = Sessions(protocols: protocols) }
    }

    private final class Sessions: @unchecked Sendable {
        let api: URLSession
        let catalog: URLSession
        let media: URLSession
        let quick: URLSession

        init(protocols: [AnyClass]) {
            func config(resource: TimeInterval, request: TimeInterval) -> URLSessionConfiguration {
                let c = URLSessionConfiguration.ephemeral
                c.timeoutIntervalForRequest = request
                c.timeoutIntervalForResource = resource
                c.httpCookieAcceptPolicy = .never
                c.httpShouldSetCookies = false
                c.urlCache = nil
                c.requestCachePolicy = .reloadIgnoringLocalCacheData
                c.httpMaximumConnectionsPerHost = 6
                c.waitsForConnectivity = false
                if !protocols.isEmpty { c.protocolClasses = protocols + (c.protocolClasses ?? []) }
                return c
            }
            api = URLSession(configuration: config(resource: 20, request: 20), delegate: RedirectPolicy(.api), delegateQueue: nil)
            catalog = URLSession(configuration: config(resource: 15, request: 10), delegate: RedirectPolicy(.catalog), delegateQueue: nil)
            media = URLSession(configuration: config(resource: 7 * 24 * 3600, request: 20), delegate: RedirectPolicy(.media), delegateQueue: nil)
            quick = URLSession(configuration: config(resource: 4, request: 3), delegate: RedirectPolicy(.quick), delegateQueue: nil)
        }

        func session(_ client: Client) -> URLSession {
            switch client {
            case .api: return api
            case .catalog: return catalog
            case .media: return media
            case .quick: return quick
            }
        }
    }

    private static let sessions = Locked(Sessions(protocols: []))

    private final class RedirectPolicy: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        let client: Client
        init(_ client: Client) { self.client = client }

        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            switch client {
            case .api, .quick:
                // The 3xx itself comes back as the reply, as OkHttp does with followRedirects(false).
                completionHandler(nil)
            case .catalog:
                if let url = request.url, url.scheme == "https", let host = url.host, Http.cinemetaHosts.contains(host) {
                    completionHandler(request)
                } else {
                    task.cancel()
                    completionHandler(nil)
                }
            case .media:
                completionHandler(request)
            }
        }
    }

    public struct Reply: Sendable {
        public let code: Int
        public let body: String
    }

    public struct Bytes: Sendable {
        public let code: Int
        public let body: Data
    }

    public static func executeBytes(
        _ request: HttpRequest,
        service: String,
        maxBytes: Int,
        using client: Client = .api
    ) async throws -> Bytes {
        var r = URLRequest(url: request.url)
        r.httpMethod = request.method
        for (k, v) in request.headers { r.setValue(v, forHTTPHeaderField: k) }
        r.httpBody = request.body
        let session = sessions.current.session(client)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: r)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw ProviderException.network
        }
        guard let http = response as? HTTPURLResponse else { throw ProviderException.network }
        if data.count > maxBytes { throw ProviderException.tooLarge(service: service) }
        return Bytes(code: http.statusCode, body: data)
    }

    public static func execute(
        _ request: HttpRequest,
        service: String,
        maxBytes: Int = 4 * 1024 * 1024,
        using client: Client = .api
    ) async throws -> Reply {
        let bytes = try await executeBytes(request, service: service, maxBytes: maxBytes, using: client)
        return Reply(code: bytes.code, body: String(decoding: bytes.body, as: UTF8.self))
    }

    /** The paired computer's own error, when the reply is that and not the service's. */
    static func fromComputer(_ code: Int, _ body: Data) -> ProviderException? {
        guard code == 409 || code == 502, let body = try? JSON.parse(body), body["from"].text() == "den", let words = body["error"].text() else { return nil }
        return .computer(String(words.prefix(300)))
    }

    public static func getJson(
        _ request: HttpRequest,
        service: String,
        maxBytes: Int = 4 * 1024 * 1024,
        using client: Client = .api
    ) async throws -> JSON {
        let reply = try await executeBytes(request, service: service, maxBytes: maxBytes, using: client)
        if let error = fromComputer(reply.code, reply.body) { throw error }
        switch reply.code {
        case 200...299: break
        case 401, 403: throw ProviderException.credentialRejected(service: service)
        case 429: throw ProviderException.rateLimited(service: service)
        case 404: throw ProviderException.service(service: service, detail: notFound)
        default: throw ProviderException.service(service: service, detail: "error \(reply.code)")
        }
        // URLSession hands the body over off the main thread, and this function is
        // nonisolated, so a half-megabyte catalog page is never parsed on the main actor.
        do {
            return try JSON.parse(reply.body)
        } catch {
            throw ProviderException.malformed(service: service)
        }
    }

    /** A GET that asks for JSON. */
    public static func get(_ url: URL, headers: [String: String] = [:]) -> HttpRequest {
        var h = headers
        h["Accept"] = h["Accept"] ?? "application/json"
        return HttpRequest(url: url, headers: h)
    }
}

/** Printable ASCII only, as OkHttp requires of header values. */
func isHeaderSafe(_ text: String) -> Bool {
    !text.isEmpty && text.unicodeScalars.allSatisfy { $0.value >= 0x21 && $0.value <= 0x7E }
}

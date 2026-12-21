// The viewer's own folder, shared by server/den_server.py on their computer.
import Foundation
import DenCore

/** Where a folder server is. Its access token is kept apart, in the Keychain. */
public struct FolderAddress: Codable, Sendable, Equatable {
    /** Stays the same when the computer's address changes. */
    public var id: String
    public var name: String
    public var host: String
    public var port: Int

    public init(id: String, name: String, host: String, port: Int) {
        self.id = id
        self.name = name
        self.host = host
        self.port = port
    }

    public static let defaultPort = 8642

    var base: URL? { Self.url(host, port) }
    /** Where folders, keys and devices are managed. */
    public var admin: URL? { base?.appendingPathComponent("admin") }

    static func url(_ host: String, _ port: Int) -> URL? {
        var c = URLComponents()
        c.scheme = "http"
        c.host = host.contains(":") ? "[\(host)]" : host
        c.port = port
        c.path = "/"
        return c.url
    }

    /** "192.168.1.20:8642", "my-mac.local" or the same with http:// in front. */
    public static func parse(_ text: String) -> (host: String, port: Int)? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let c = URLComponents(string: t.contains("://") ? t : "http://\(t)"),
              c.scheme == "http", let host = c.host, !host.isEmpty, c.user == nil else { return nil }
        return (host.trimmingCharacters(in: CharacterSet(charactersIn: "[]")), c.port ?? defaultPort)
    }
}

public struct FolderSubtitle: Codable, Sendable, Hashable {
    public let id: String
    public let name: String
    /** What follows the video's own name: "en", "en.forced". */
    public let tag: String

    public init(id: String, name: String, tag: String) {
        self.id = id
        self.name = name
        self.tag = tag
    }

    private var words: [String] { tag.lowercased().split { ". _-".contains($0) }.map(String.init) }
    /** Nil when the name doesn't say; it isn't taken to be English. */
    public var language: String? {
        words.filter { !["sdh", "cc", "hi", "forced"].contains($0) }.first { languageName($0) != nil }.flatMap { normalizeLanguages([$0]).first }
    }
    public var forced: Bool { words.contains("forced") }
    public var hearingImpaired: Bool { words.contains("sdh") || words.contains("cc") }
    public var ext: String { (name as NSString).pathExtension.lowercased() }
}

public struct FolderFile: Codable, Sendable, Hashable {
    public let id: String
    public let path: String
    public let size: Int
    /** Seconds since 1970. */
    public let modified: Int
    public let subtitles: [FolderSubtitle]
    /** The IMDb ID chosen for it on the admin page, over what its name says. */
    public let match: String?
    public let matchName: String?
    public let matchYear: Int?

    public init(id: String, path: String, size: Int, modified: Int, subtitles: [FolderSubtitle] = [], match: String? = nil, matchName: String? = nil, matchYear: Int? = nil) {
        self.id = id
        self.path = path
        self.size = size
        self.modified = modified
        self.subtitles = subtitles
        self.match = match
        self.matchName = matchName
        self.matchYear = matchYear
    }

    public var name: String { path.split(separator: "/").last.map(String.init) ?? path }
}

/** What the computer can do for the apps with the keys it holds, and what it decides for every device. */
public struct ServerSettings: Codable, Sendable, Equatable {
    public struct Keys: Codable, Sendable, Equatable {
        public var tmdb = false
        public var debrid: String?
        public var opensubtitles = false

        public init() {}
    }

    public var keys = Keys()
    public var folderOnly = true

    public init() {}

    public var service: DebridService? { DebridService.allCases.first { $0.id == keys.debrid } }
}

/** The way to a service through the paired computer, which adds the key. [token] is the app's pass to the computer. */
public struct Via: Sendable {
    let base: String
    let token: String

    init(base: String, token: String) {
        self.base = base.hasSuffix("/") ? base : base + "/"
        self.token = token
    }
}

/** Talks to one folder server: its name, pairing, the list, and links to files. */
public enum FolderServer {
    public static let service = "Your folder"

    public static func info(host: String, port: Int) async throws -> FolderAddress {
        guard let base = FolderAddress.url(host, port) else { throw ProviderException.network }
        let body = try await Http.getJson(Http.get(base.appendingPathComponent("api/info")), service: service, maxBytes: 64 * 1024, using: .quick)
        return try address(body, host, port)
    }

    /** Trades the code on the computer's screen for an access token. */
    public static func pair(host: String, port: Int, code: String, device: String = "", app: String = "") async throws -> (FolderAddress, token: String) {
        guard let base = FolderAddress.url(host, port) else { throw ProviderException.network }
        let request = HttpRequest(
            url: base.appendingPathComponent("api/pair"), method: "POST", headers: ["Content-Type": "application/json"],
            body: try JSONSerialization.data(withJSONObject: ["code": code, "name": device, "app": app])
        )
        let reply = try await Http.execute(request, service: service, maxBytes: 64 * 1024)
        switch reply.code {
        case 200: break
        case 403: throw PlaybackException("That isn't the code shown on your computer. Check it and try again.")
        case 429: throw PlaybackException("Too many wrong codes. Wait a minute, then try again.")
        default: throw ProviderException.malformed(service: service)
        }
        guard let body = try? JSON.parse(reply.body), let token = body["token"].str(), isHeaderSafe(token) else {
            throw ProviderException.malformed(service: service)
        }
        return (await settled(try address(body, host, port), body["address"].str()), token)
    }

    /**
     * Bonjour can answer with a self-assigned address (169.254…), as over a cable, that
     * goes away with the link. The computer's network address is kept instead when it answers.
     */
    static func settled(_ at: FolderAddress, _ own: String?) async -> FolderAddress {
        guard at.host.hasPrefix("169.254."), let own, !own.hasPrefix("169.254."), !own.hasPrefix("127."),
              let there = try? await info(host: own, port: at.port), there.id == at.id else { return at }
        return there
    }

    private static func address(_ body: JSON, _ host: String, _ port: Int) throws -> FolderAddress {
        guard body["app"].str() == "den-server", let id = body["id"].str(), !id.isEmpty else {
            throw PlaybackException("No folder server answered at that address.")
        }
        return FolderAddress(id: id, name: String((body["name"].text() ?? "My computer").prefix(80)), host: host, port: port)
    }

    public static func files(_ at: FolderAddress, token: String) async throws -> [FolderFile] {
        guard let base = at.base else { throw ProviderException.network }
        let request = Http.get(base.appendingPathComponent("api/library"), headers: headers(token))
        let reply = try await Http.executeBytes(request, service: service, maxBytes: 32 * 1024 * 1024)
        switch reply.code {
        case 200: break
        case 401: throw ProviderException.credentialRejected(service: service)
        default: throw ProviderException.service(service: service, detail: "error \(reply.code)")
        }
        struct Answer: Decodable { let items: [FolderFile] }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: reply.body) else { throw ProviderException.malformed(service: service) }
        return answer.items
    }

    /** Nil from a server that is too old to hold keys. */
    static func settings(_ at: FolderAddress, token: String) async throws -> ServerSettings? {
        guard let base = at.base else { throw ProviderException.network }
        let reply = try await Http.executeBytes(Http.get(base.appendingPathComponent("api/settings"), headers: headers(token)), service: service, maxBytes: 64 * 1024)
        switch reply.code {
        case 200:
            guard let settings = try? JSONDecoder().decode(ServerSettings.self, from: reply.body) else { throw ProviderException.malformed(service: service) }
            return settings
        case 404: return nil
        case 401: throw ProviderException.credentialRejected(service: service)
        default: throw ProviderException.service(service: service, detail: "error \(reply.code)")
        }
    }

    /** Puts a title that isn't in the folder on the computer's request list. False when it was there already. */
    static func request(_ at: FolderAddress, token: String, _ ref: TitleRef) async throws -> Bool {
        var body: [String: Any] = ["id": ref.id, "kind": ref.kind == .movie ? "movie" : "series", "name": ref.name]
        if let year = ref.year.flatMap({ Int($0.prefix(4)) }) { body["year"] = year }
        let reply = try await post(at, "api/requests", token: token, body)
        switch reply.code {
        case 200: return (try? JSON.parse(reply.body))?["added"].bool() ?? true
        case 401: throw ProviderException.credentialRejected(service: service)
        case 404: throw PlaybackException("Den Server on your computer is too old for requests. Update it, then try again.")
        default: throw PlaybackException((try? JSON.parse(reply.body))?["error"].text() ?? "Your computer answered with error \(reply.code).")
        }
    }

    /** These have arrived in the folder, so they leave the request list. */
    static func ready(_ at: FolderAddress, token: String, _ ids: [String]) async throws {
        _ = try await post(at, "api/requests/ready", token: token, ["ids": ids])
    }

    private static func post(_ at: FolderAddress, _ path: String, token: String, _ body: [String: Any]) async throws -> Http.Reply {
        guard let base = at.base else { throw ProviderException.network }
        let request = HttpRequest(
            url: base.appendingPathComponent(path), method: "POST", headers: headers(token).merging(["Content-Type": "application/json"]) { $1 },
            body: try JSONSerialization.data(withJSONObject: body)
        )
        return try await Http.execute(request, service: service, maxBytes: 64 * 1024, using: .quick)
    }

    /** Where the computer passes calls to [service] on, with its key added. */
    static func via(_ at: FolderAddress, token: String, _ service: String) -> Via? {
        at.base.map { Via(base: $0.appendingPathComponent("via/\(service)").absoluteString, token: token) }
    }

    /** Sent with every request; kept out of links, so a link alone opens nothing. */
    public static func headers(_ token: String) -> [String: String] { ["Authorization": "Bearer \(token)"] }

    /** The file's extension ends the link, so the player knows its kind. */
    public static func link(_ at: FolderAddress, _ id: String, ext: String) -> URL? {
        let safe = ext.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        return at.base?.appendingPathComponent("file/\(id)/video.\(safe)")
    }
}

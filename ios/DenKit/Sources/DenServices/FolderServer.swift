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
    /** Said to an open private account that may have adult titles, and to nobody else. */
    var adult: Bool?

    public init() {}

    public var service: DebridService? { DebridService.allCases.first { $0.id == keys.debrid } }
}

/** The way to a service through the paired computer, which adds the key. [token] is the app's pass to the computer. */
public struct Via: Sendable {
    let base: String
    let token: String
    /** What a private account's password opened, for what only it may ask. */
    let open: String?

    init(base: String, token: String, open: String? = nil) {
        self.base = base.hasSuffix("/") ? base : base + "/"
        self.token = token
        self.open = open
    }
}

/** What the computer says to a title that is asked for: on the list now, on it already, or in the folder for this account. */
public enum RequestAnswer: Sendable { case added, waiting, here }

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

    /** What [viewer], a profile on this device, may see. [open]: whether [pass] still opens their private account. */
    static func files(_ at: FolderAddress, token: String, viewer: String = "", pass: String? = nil) async throws -> (items: [FolderFile], open: Bool) {
        guard let base = at.base, var link = URLComponents(url: base.appendingPathComponent("api/library"), resolvingAgainstBaseURL: false) else { throw ProviderException.network }
        if !viewer.isEmpty { link.queryItems = [URLQueryItem(name: "profile", value: viewer)] }
        guard let url = link.url else { throw ProviderException.network }
        let request = Http.get(url, headers: headers(token, open: pass))
        let reply = try await Http.executeBytes(request, service: service, maxBytes: 32 * 1024 * 1024)
        switch reply.code {
        case 200: break
        case 401: throw ProviderException.credentialRejected(service: service)
        default: throw ProviderException.service(service: service, detail: "error \(reply.code)")
        }
        struct Answer: Decodable { let items: [FolderFile]; let open: Bool? }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: reply.body) else { throw ProviderException.malformed(service: service) }
        return (answer.items, answer.open ?? true)
    }

    /** Nil from a server that is too old to hold keys. */
    static func settings(_ at: FolderAddress, token: String, pass: String? = nil) async throws -> ServerSettings? {
        guard let base = at.base else { throw ProviderException.network }
        let reply = try await Http.executeBytes(Http.get(base.appendingPathComponent("api/settings"), headers: headers(token, open: pass)), service: service, maxBytes: 64 * 1024)
        switch reply.code {
        case 200:
            guard let settings = try? JSONDecoder().decode(ServerSettings.self, from: reply.body) else { throw ProviderException.malformed(service: service) }
            return settings
        case 404: return nil
        case 401: throw ProviderException.credentialRejected(service: service)
        default: throw ProviderException.service(service: service, detail: "error \(reply.code)")
        }
    }

    /** Puts a title that isn't in the folder on the computer's request list. [profile] is who asks, when they have a name, and [viewer] their account. */
    static func request(_ at: FolderAddress, token: String, _ ref: TitleRef, _ part: Part = Part(), profile: String, viewer: String = "", pass: String? = nil) async throws -> RequestAnswer {
        var body: [String: Any] = ["id": ref.id, "kind": ref.kind == .movie ? "movie" : "series", "name": ref.name, "profile": profile, "account": viewer]
        if let year = ref.year.flatMap({ Int($0.prefix(4)) }) { body["year"] = year }
        if let season = part.season { body["season"] = season }
        if let episode = part.episode { body["episode"] = episode }
        let reply = try await post(at, "api/requests", token: token, pass: pass, body)
        try accepted(reply)
        let answer = try? JSON.parse(reply.body)
        if answer?["here"].bool() == true { return .here }
        return answer?["added"].bool() ?? true ? .added : .waiting
    }

    private static func about(_ p: Profile) -> [String: Any] { ["id": p.id, "name": p.name, "avatar": p.avatar.label, "theme": p.accent.label] }

    private static func answer<T: Decodable>(_ type: T.Type, _ reply: Http.Reply) throws -> T {
        try accepted(reply)
        guard let answer = try? JSONDecoder().decode(type, from: Data(reply.body.utf8)) else { throw ProviderException.malformed(service: service) }
        return answer
    }

    /** Which of the computer's profiles each of this device's own is, and what it may do. */
    struct Joined: Decodable { let ids: [String: String]; let accounts: [String: Account.Rules] }

    /** This device's own profiles join the computer's. `locked` are the private ones. */
    static func join(_ at: FolderAddress, token: String, _ profiles: [Profile], locked: Set<String>) async throws -> Joined {
        let list = profiles.map { p in about(p).merging(["private": locked.contains(p.id)]) { $1 } }
        return try answer(Joined.self, try await post(at, "api/profiles", token: token, ["profiles": list]))
    }

    /** This device uses the computer's profiles from now on. */
    static func moved(_ at: FolderAddress, token: String) async throws -> Everyone {
        try answer(Everyone.self, try await post(at, "api/profiles/moved", token: token, [:]))
    }

    /** Adds or changes a profile, or removes one. Nil when the computer won't have it. */
    static func send(_ at: FolderAddress, token: String, _ one: ProfileStore.Unsent) async throws -> Everyone? {
        let reply = try await post(at, one.profile == nil ? "api/profile/remove" : "api/profile", token: token, one.profile.map(about) ?? ["id": one.id])
        return reply.code == 400 ? nil : try answer(Everyone.self, reply)
    }

    /** What a profile keeps, as the computer answers with it. A record it can't read is left out. */
    struct Shared: Decodable {
        let cursor: String
        let records: [SharedRecord]
        let everyone: Everyone

        private enum CodingKeys: String, CodingKey { case cursor, records }
        private struct Readable: Decodable {
            let record: SharedRecord?
            init(from decoder: Decoder) throws { record = try? SharedRecord(from: decoder) }
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            cursor = try c.decode(String.self, forKey: .cursor)
            records = try c.decode([Readable].self, forKey: .records).compactMap(\.record)
            everyone = try Everyone(from: decoder)
        }
    }

    static func sync(_ at: FolderAddress, token: String, viewer: String, pass: String?, cursor: String, _ records: [SharedRecord]) async throws -> Shared {
        struct Body: Encodable { let profile: String; let cursor: String; let records: [SharedRecord] }
        let body = try JSONEncoder().encode(Body(profile: viewer, cursor: cursor, records: records))
        return try answer(Shared.self, try await post(at, "api/sync", token: token, pass: pass, data: body, maxBytes: 32 * 1024 * 1024))
    }

    /** Opens a private account with its password. */
    static func open(_ at: FolderAddress, token: String, viewer: String, password: String) async throws -> String {
        let reply = try await post(at, "api/private/open", token: token, ["profile": viewer, "password": password])
        try accepted(reply)
        guard let pass = (try? JSON.parse(reply.body))?["token"].str(), isHeaderSafe(pass) else { throw ProviderException.malformed(service: service) }
        return pass
    }

    static func close(_ at: FolderAddress, token: String, viewer: String, pass: String) async throws {
        _ = try await post(at, "api/private/close", token: token, ["profile": viewer, "token": pass])
    }

    /** These have arrived in the folder, so [profile]'s part of them leaves the request list. */
    static func ready(_ at: FolderAddress, token: String, _ ids: [String], profile: String, viewer: String = "") async throws {
        _ = try await post(at, "api/requests/ready", token: token, ["ids": ids, "profile": profile, "account": viewer])
    }

    /** Says which of a title's choices to get. */
    static func choose(_ at: FolderAddress, token: String, _ id: String, _ key: String, viewer: String = "", pass: String? = nil) async throws {
        try accepted(try await post(at, "api/requests/choose", token: token, pass: pass, ["id": id, "key": key, "account": viewer]))
    }

    /** The request list, oldest first. Nil when nothing on the computer works through it, or it is too old to say. */
    static func queue(_ at: FolderAddress, token: String, viewer: String = "", pass: String? = nil) async throws -> [QueuedRequest]? {
        guard let base = at.base, var link = URLComponents(url: base.appendingPathComponent("api/requests"), resolvingAgainstBaseURL: false) else { throw ProviderException.network }
        if !viewer.isEmpty { link.queryItems = [URLQueryItem(name: "profile", value: viewer)] }
        guard let url = link.url else { throw ProviderException.network }
        let request = Http.get(url, headers: headers(token, open: pass))
        let reply = try await Http.executeBytes(request, service: service, maxBytes: 1024 * 1024, using: .quick)
        struct Answer: Decodable { let worker: Bool; let requests: [QueuedRequest] }
        switch reply.code {
        case 200:
            guard let answer = try? JSONDecoder().decode(Answer.self, from: reply.body) else { throw ProviderException.malformed(service: service) }
            return answer.worker ? answer.requests : nil
        case 404: return nil
        case 401: throw ProviderException.credentialRejected(service: service)
        default: throw ProviderException.service(service: service, detail: "error \(reply.code)")
        }
    }

    private static func accepted(_ reply: Http.Reply) throws {
        switch reply.code {
        case 200: return
        case 401: throw ProviderException.credentialRejected(service: service)
        case 404: throw PlaybackException("Den on your computer is too old for requests. Update it, then try again.")
        default: throw PlaybackException((try? JSON.parse(reply.body))?["error"].text() ?? "Your computer answered with error \(reply.code).")
        }
    }

    private static func post(_ at: FolderAddress, _ path: String, token: String, pass: String? = nil, _ body: [String: Any]) async throws -> Http.Reply {
        try await post(at, path, token: token, pass: pass, data: try JSONSerialization.data(withJSONObject: body))
    }

    private static func post(_ at: FolderAddress, _ path: String, token: String, pass: String?, data: Data, maxBytes: Int = 256 * 1024) async throws -> Http.Reply {
        guard let base = at.base else { throw ProviderException.network }
        let request = HttpRequest(
            url: base.appendingPathComponent(path), method: "POST", headers: headers(token, open: pass).merging(["Content-Type": "application/json"]) { $1 },
            body: data
        )
        return try await Http.execute(request, service: service, maxBytes: maxBytes, using: .quick)
    }

    /** Where the computer passes calls to [service] on, with its key added. */
    static func via(_ at: FolderAddress, token: String, open: String? = nil, _ service: String) -> Via? {
        at.base.map { Via(base: $0.appendingPathComponent("via/\(service)").absoluteString, token: token, open: open) }
    }

    static func headers(_ token: String, open: String?) -> [String: String] {
        var all = headers(token)
        if let open, isHeaderSafe(open) { all["X-Den-Open"] = open }
        return all
    }

    /** Sent with every request; kept out of links, so a link alone opens nothing. */
    public static func headers(_ token: String) -> [String: String] { ["Authorization": "Bearer \(token)"] }

    /** The file's extension ends the link, so the player knows its kind. */
    public static func link(_ at: FolderAddress, _ id: String, ext: String) -> URL? {
        let safe = ext.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        return at.base?.appendingPathComponent("file/\(id)/video.\(safe)")
    }
}

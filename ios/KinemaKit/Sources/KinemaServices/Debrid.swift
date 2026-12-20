// Ported from android/app/src/main/java/com/yeshandev/kinematv/providers/Debrid.kt at 5570daf.
//
// Kotlin's providers.DebridFile (id, path, size) is the same shape as kinema-core's,
// so the port uses KinemaCore.DebridFile for both.
import Foundation
import KinemaCore

public struct Prepared: Sendable, Equatable {
    public let service: String
    public let hash: String
    public let jobId: String
    public let files: [DebridFile]

    public init(service: String, hash: String, jobId: String, files: [DebridFile]) {
        self.service = service
        self.hash = hash
        self.jobId = jobId
        self.files = files
    }
}

/**
 * A debrid service. The resolved URL is a bearer capability for the user's
 * account: it goes only to the built-in player (or an external player the user
 * picked), and is never logged or stored on disk.
 */
public protocol DebridClient: Sendable {
    var name: String { get }
    func check() async throws
    /** Adds the magnet and waits until its file list is known. Never selects a file. */
    func prepare(_ hash: String) async throws -> Prepared
    func resolve(_ prepared: Prepared, file: DebridFile) async throws -> String
    /**
     * Info hashes (lower case) of torrents already in the account and ready to
     * stream. Read-only: nothing is added or changed.
     */
    func ready() async throws -> Set<String>
}

let POLLS = 30
/** The most account torrents read for the In your account label. */
let ACCOUNT_ROWS = 5000

/** How long the debrid clients wait between polls; tests make it short. */
let debridPollDelay = Locked<Double>(1.0)

func pollPause(_ seconds: Double) async throws {
    try await Task.sleep(nanoseconds: UInt64(seconds * debridPollDelay.current * 1_000_000_000))
}

private func isJobId(_ s: String) -> Bool {
    (1...64).contains(s.utf8.count) && s.unicodeScalars.allSatisfy { $0.isASCII && ($0.properties.isAlphabetic || ("0"..."9").contains($0) || $0 == "_" || $0 == "-") }
}

private func magnet(_ hash: String) -> String { "magnet:?xt=urn:btih:\(hash.lowercased())" }

/** HTTPS, with a host, no user info and no fragment. */
private func mediaUrl(_ value: String?, _ service: String) throws -> String {
    guard let value, let c = URLComponents(string: value), c.scheme?.lowercased() == "https", let host = c.host, !host.isEmpty,
          c.user == nil, c.password == nil, c.fragment == nil else {
        throw ProviderException.malformed(service: service)
    }
    return value
}

private func parse(_ body: String, _ service: String) throws -> JSON {
    do { return try JSON.parse(body) } catch { throw ProviderException.malformed(service: service) }
}

/** A request's body: a URL-encoded form or a multipart one. */
enum DebridBody {
    case form([(String, String)])
    case multipart([(String, String)])
}

/**
 * Sends one request with the app's pass as the bearer token (BearerClient), whatever the
 * reply's status. The paired computer swaps the pass for the account's key.
 */
private func exchange(_ name: String, _ token: () -> String?, _ base: String, _ path: String, body: DebridBody? = nil) async throws -> Http.Reply {
    // Printable ASCII only, as header values must be.
    guard let t = token()?.trimmingCharacters(in: .whitespacesAndNewlines), isHeaderSafe(t) else {
        throw ProviderException.credentialRejected(service: name)
    }
    guard let url = URL(string: base + path) else { throw ProviderException.malformed(service: name) }
    let headers = ["Authorization": "Bearer \(t)", "Accept": "application/json"]
    let request: HttpRequest
    switch body {
    case .form(let fields)?: request = HttpRequest.form(url, fields, headers: headers)
    case .multipart(let fields)?: request = HttpRequest.multipart(url, fields, headers: headers)
    case nil: request = HttpRequest(url: url, headers: headers)
    }
    let reply = try await Http.execute(request, service: name)
    if let error = Http.fromComputer(reply.code, Data(reply.body.utf8)) { throw error }
    return reply
}

/** Sends one request with the bearer token (BearerClient); a reply outside 2xx throws. */
private func send(_ name: String, _ token: () -> String?, _ base: String, _ path: String, form: [(String, String)]? = nil) async throws -> String {
    let reply = try await exchange(name, token, base, path, body: form.map { .form($0) })
    switch reply.code {
    case 200...299: return reply.body
    case 401, 403: throw ProviderException.credentialRejected(service: name)
    case 429: throw ProviderException.rateLimited(service: name)
    default: throw ProviderException.service(service: name, detail: "error \(reply.code)")
    }
}

public final class RealDebrid: DebridClient {
    public let name = "Real-Debrid"
    private let token: @Sendable () -> String?
    private let base: String

    public init(token: @escaping @Sendable () -> String?, base: String) {
        self.token = token
        self.base = base.hasSuffix("/") ? base : base + "/"
    }

    private func send(_ path: String, form: [(String, String)]? = nil) async throws -> String {
        try await KinemaServices.send(name, token, base, path, form: form)
    }

    public func check() async throws {
        let user = try parse(try await send("user"), name)
        if (user["id"].long() ?? 0) <= 0 || user["username"].text() == nil { throw ProviderException.malformed(service: name) }
    }

    public func ready() async throws -> Set<String> {
        // 204 when the account has no torrents.
        let body = try await send("torrents?limit=\(ACCOUNT_ROWS)&page=1")
        if body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return [] }
        guard let rows = try parse(body, name).arr() else { throw ProviderException.malformed(service: name) }
        return Set(rows.prefix(ACCOUNT_ROWS)
            .filter { $0["status"].text() == "downloaded" }
            .compactMap { r in r["hash"].str().flatMap { isInfoHash($0) ? $0.lowercased() : nil } })
    }

    private func files(_ info: JSON) throws -> [DebridFile] {
        guard let rows = info["files"].arr() else { throw ProviderException.malformed(service: name) }
        if rows.count > 4096 { throw ProviderException.tooLarge(service: name) }
        let files = try rows.map { r -> DebridFile in
            guard let id = r["id"].idString(), (Int(id) ?? 0) > 0 else { throw ProviderException.malformed(service: name) }
            guard let path = r["path"].str(), !path.isEmpty, path.count <= 4096 else { throw ProviderException.malformed(service: name) }
            guard let bytes = r["bytes"].long(), bytes >= 0 else { throw ProviderException.malformed(service: name) }
            return DebridFile(id: id, path: path, size: UInt64(bytes))
        }
        if files.isEmpty || Set(files.map(\.id)).count != files.count { throw ProviderException.malformed(service: name) }
        return files
    }

    public func prepare(_ hash: String) async throws -> Prepared {
        let added = try parse(try await send("torrents/addMagnet", form: [("magnet", magnet(hash))]), name)
        // The job ID goes into request paths, so only a plain ID is accepted.
        guard let job = added["id"].idString(), isJobId(job) else { throw ProviderException.malformed(service: name) }
        for attempt in 0..<POLLS {
            let info = try parse(try await send("torrents/info/\(job)"), name)
            switch info["status"].text() {
            case "magnet_error", "error", "virus", "dead":
                throw ProviderException.service(service: name, detail: "this torrent failed")
            case "magnet_conversion":
                if attempt < POLLS - 1 { try await pollPause(1) }
            case "waiting_files_selection", "queued", "downloading", "downloaded", "compressing", "uploading":
                return Prepared(service: name, hash: hash, jobId: job, files: try files(info))
            default:
                throw ProviderException.malformed(service: name)
            }
        }
        throw ProviderException.service(service: name, detail: "still converting the magnet; try again shortly")
    }

    public func resolve(_ prepared: Prepared, file: DebridFile) async throws -> String {
        var selected = false
        for attempt in 0..<POLLS {
            let info = try parse(try await send("torrents/info/\(prepared.jobId)"), name)
            switch info["status"].text() {
            case "magnet_error", "error", "virus", "dead":
                throw ProviderException.service(service: name, detail: "this torrent failed")
            case "waiting_files_selection":
                if !selected {
                    if !(try files(info)).contains(file) { throw ProviderException.fileNotFound(service: name) }
                    _ = try await send("torrents/selectFiles/\(prepared.jobId)", form: [("files", file.id)])
                    selected = true
                }
            case "downloaded":
                guard let rows = info["files"].arr() else { throw ProviderException.malformed(service: name) }
                let chosen = rows.filter { $0["selected"].long() == 1 }
                guard let links = info["links"].arr() else { throw ProviderException.malformed(service: name) }
                if chosen.count != links.count { throw ProviderException.malformed(service: name) }
                // Links pair with selected files by position, never by file ID.
                guard let at = chosen.firstIndex(where: { $0["id"].idString() == file.id }) else {
                    throw ProviderException.fileNotFound(service: name)
                }
                let row = chosen[at]
                if row["path"].str() != file.path || row["bytes"].long().map(UInt64.init(clamping:)) != file.size {
                    throw ProviderException.fileNotFound(service: name)
                }
                guard let link = links[at].text() else { throw ProviderException.malformed(service: name) }
                let unlocked = try parse(try await send("unrestrict/link", form: [("link", link)]), name)
                if let size = unlocked["filesize"].long(), UInt64(clamping: size) != file.size { throw ProviderException.malformed(service: name) }
                return try mediaUrl(unlocked["download"].text(), name)
            default:
                break
            }
            if attempt < POLLS - 1 { try await pollPause(1) }
        }
        throw ProviderException.service(service: name, detail: "the file isn't ready yet; try again shortly")
    }
}

public final class AllDebrid: DebridClient {
    public let name = "AllDebrid"
    private let token: @Sendable () -> String?
    private let base: String

    public init(token: @escaping @Sendable () -> String?, base: String) {
        self.token = token
        self.base = base.hasSuffix("/") ? base : base + "/"
    }

    private func send(_ path: String, form: [(String, String)]? = nil) async throws -> String {
        try await KinemaServices.send(name, token, base, path, form: form)
    }

    private func envelope(_ body: String) throws -> JSON {
        let root: JSON? = try parse(body, name)
        switch root["status"].str() {
        case "success":
            guard let data = root["data"] else { throw ProviderException.malformed(service: name) }
            return data
        case "error":
            guard let code = root["error"]["code"].str() else { throw ProviderException.malformed(service: name) }
            if code.hasPrefix("AUTH_") { throw ProviderException.credentialRejected(service: name) }
            throw ProviderException.service(service: name, detail: "request failed (\(code))")
        default:
            throw ProviderException.malformed(service: name)
        }
    }

    public func check() async throws {
        let user = try envelope(try await send("v4/user"))["user"]
        if user["username"].text() == nil || user["isPremium"].bool() == nil { throw ProviderException.malformed(service: name) }
    }

    public func ready() async throws -> Set<String> {
        let data = try envelope(try await send("v4.1/magnet/status", form: [("status", "ready")]))
        // A list, or (as the service sends it) an object keyed by magnet ID; none when the account is empty.
        let rows: [JSON]
        switch data["magnets"] {
        case nil: rows = []
        case .object(let d)?: rows = Array(d.values)
        case let other:
            guard let a = other.arr() else { throw ProviderException.malformed(service: name) }
            rows = a
        }
        return Set(rows.prefix(ACCOUNT_ROWS)
            .filter { $0["statusCode"].long() == 4 }
            .compactMap { r in r["hash"].str().flatMap { isInfoHash($0) ? $0.lowercased() : nil } })
    }

    private func row(_ magnets: JSON?, _ job: String) throws -> JSON {
        if magnets["id"] != nil {
            if magnets["id"].idString() == job, let m = magnets { return m }
            throw ProviderException.malformed(service: name)
        }
        guard let rows = magnets.arr() else { throw ProviderException.malformed(service: name) }
        if rows.count > 4096 { throw ProviderException.tooLarge(service: name) }
        guard let found = rows.first(where: { $0["id"].idString() == job }) else { throw ProviderException.malformed(service: name) }
        return found
    }

    private func files(_ job: String) async throws -> [(DebridFile, String)] {
        let data = try envelope(try await send("v4/magnet/files", form: [("id[]", job)]))
        guard let nodes = try row(data["magnets"], job)["files"].arr() else { throw ProviderException.malformed(service: name) }
        var out: [(DebridFile, String)] = []
        func walk(_ list: [JSON], _ parent: String, _ depth: Int) throws {
            if depth > 32 { throw ProviderException.tooLarge(service: name) }
            for node in list {
                guard let n = node["n"].str(), !n.isEmpty else { throw ProviderException.malformed(service: name) }
                let path = parent.isEmpty ? n : "\(parent)/\(n)"
                if path.count > 4096 { throw ProviderException.tooLarge(service: name) }
                if let children = node["e"] {
                    guard let list = children.arr() else { throw ProviderException.malformed(service: name) }
                    try walk(list, path, depth + 1)
                } else {
                    guard let size = node["s"].long(), size >= 0, let link = node["l"].text() else { throw ProviderException.malformed(service: name) }
                    if out.count >= 4096 { throw ProviderException.tooLarge(service: name) }
                    // Synthetic local IDs; links never serve as IDs.
                    out.append((DebridFile(id: String(out.count), path: path, size: UInt64(size)), link))
                }
            }
        }
        try walk(nodes, "", 1)
        if out.isEmpty || Set(out.map(\.0.path)).count != out.count { throw ProviderException.malformed(service: name) }
        return out
    }

    public func prepare(_ hash: String) async throws -> Prepared {
        let data = try envelope(try await send("v4/magnet/upload", form: [("magnets[]", magnet(hash))]))
        guard let list = data["magnets"].arr(), list.count == 1 else { throw ProviderException.malformed(service: name) }
        let uploaded = list[0]
        if uploaded["error"] != nil { throw ProviderException.service(service: name, detail: "couldn't add this torrent") }
        guard let job = uploaded["id"].idString() else { throw ProviderException.malformed(service: name) }
        for attempt in 0..<POLLS {
            let status = try envelope(try await send("v4.1/magnet/status", form: [("id", job)]))
            switch try row(status["magnets"], job)["statusCode"].long() {
            case 4?:
                return Prepared(service: name, hash: hash, jobId: job, files: try await files(job).map(\.0))
            case 0?, 1?, 2?, 3?:
                if attempt < POLLS - 1 { try await pollPause(1) }
            case let code? where (5...15).contains(code):
                throw ProviderException.service(service: name, detail: "this torrent failed")
            default:
                throw ProviderException.malformed(service: name)
            }
        }
        throw ProviderException.service(service: name, detail: "still preparing this torrent; try again shortly")
    }

    public func resolve(_ prepared: Prepared, file: DebridFile) async throws -> String {
        // Matched by path and size, never by the synthetic ID.
        guard let link = try await files(prepared.jobId).first(where: { $0.0.path == file.path && $0.0.size == file.size })?.1 else {
            throw ProviderException.fileNotFound(service: name)
        }
        let data = try envelope(try await send("v4/link/unlock", form: [("link", link)]))
        if let size = data["filesize"].long(), UInt64(clamping: size) != file.size { throw ProviderException.malformed(service: name) }
        if let direct = data["link"].text() { return try mediaUrl(direct, name) }
        guard let delayed = data["delayed"].idString() else { throw ProviderException.malformed(service: name) }
        for _ in 0..<POLLS {
            try await pollPause(5)
            let d = try envelope(try await send("v4/link/delayed", form: [("id", delayed)]))
            switch d["status"].long() {
            case 1?: break
            case 2?: return try mediaUrl(d["link"].text(), name)
            case 3?: throw ProviderException.service(service: name, detail: "couldn't generate the link")
            default: throw ProviderException.malformed(service: name)
            }
        }
        throw ProviderException.service(service: name, detail: "the link isn't ready yet; try again shortly")
    }
}

/**
 * TorBox (api.torbox.app/v1/api). Every reply is an envelope:
 * `{"success", "error": CODE, "detail", "data"}`. A torrent's files are listed
 * once it is on TorBox's servers, so preparing waits for that.
 */
public final class TorBox: DebridClient {
    public let name = "TorBox"
    private let token: @Sendable () -> String?
    private let base: String

    public init(token: @escaping @Sendable () -> String?, base: String) {
        self.token = token
        self.base = base.hasSuffix("/") ? base : base + "/"
    }

    private static let authCodes: Set<String> = ["BAD_TOKEN", "NO_AUTH", "AUTH_ERROR"]
    private static let limitCodes: Set<String> = ["MONTHLY_LIMIT", "COOLDOWN_LIMIT", "DOWNLOAD_LIMIT_REACHED", "DAILY_BANDWIDTH_LIMIT_EXCEEDED"]

    private func exchange(_ path: String, body: DebridBody? = nil) async throws -> Http.Reply {
        try await KinemaServices.exchange(name, token, base, path, body: body)
    }

    private func send(_ path: String, body: DebridBody? = nil) async throws -> String {
        let reply = try await exchange(path, body: body)
        if (200...299).contains(reply.code) { return reply.body }
        throw failure(reply.code, code(reply.body))
    }

    /** A plain error code (capital letters and underscores), else nil. */
    private static func plain(_ code: String?) -> String? {
        guard let code, (1...48).contains(code.utf8.count),
              code.utf8.allSatisfy({ (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains($0) || $0 == UInt8(ascii: "_") }) else { return nil }
        return code
    }

    /** The service's error code when it is a plain code, else nil. */
    private func code(_ body: String) -> String? {
        let root: JSON? = try? JSON.parse(body)
        return Self.plain(root["error"].str())
    }

    private func failure(_ status: Int?, _ code: String?) -> ProviderException {
        if let code, Self.authCodes.contains(code) { return .credentialRejected(service: name) }
        if status == 401 || (status == 403 && code == nil) { return .credentialRejected(service: name) }
        if code == "RATE_LIMIT_EXCEEDED" || (status == 429 && code == nil) { return .rateLimited(service: name) }
        guard let code else { return .service(service: name, detail: "error \(status ?? 0)") }
        if Self.limitCodes.contains(code) { return .service(service: name, detail: "your plan's download limit is reached for now") }
        switch code {
        case "ACTIVE_LIMIT": return .service(service: name, detail: "too many active downloads in your account")
        case "PLAN_RESTRICTED_FEATURE": return .service(service: name, detail: "your plan doesn't include this")
        case "AUTH_UNAVAILABLE": return .service(service: name, detail: "can't check the key right now; try again shortly")
        default: return .service(service: name, detail: "request failed (\(code))")
        }
    }

    /** The envelope's `data` (nil when it sends none); an unsuccessful envelope throws. */
    private func data(_ body: String) throws -> JSON? {
        let root: JSON? = try parse(body, name)
        guard case .object? = root else { throw ProviderException.malformed(service: name) }
        switch root["success"].bool() {
        case true?:
            if case .null? = root["data"] { return nil }
            return root["data"]
        case false?:
            throw failure(nil, Self.plain(root["error"].str()))
        case nil:
            throw ProviderException.malformed(service: name)
        }
    }

    public func check() async throws {
        let user = try data(try await send("user/me"))
        if (user["id"].long() ?? 0) <= 0 { throw ProviderException.malformed(service: name) }
    }

    public func ready() async throws -> Set<String> {
        // None (with an ITEM_NOT_FOUND note) when the account is empty.
        guard let list = try data(try await send("torrents/mylist?files=false&limit=\(ACCOUNT_ROWS)")) else { return [] }
        guard let rows = list.arr() else { throw ProviderException.malformed(service: name) }
        return Set(rows.prefix(ACCOUNT_ROWS)
            .filter { $0["download_finished"].bool() == true && $0["download_present"].bool() == true }
            .compactMap { r in r["hash"].str().flatMap { isInfoHash($0) ? $0.lowercased() : nil } })
    }

    /** The account's torrent with this hash, read fresh, or nil. */
    private func find(_ hash: String) async throws -> String? {
        guard let rows = try data(try await send("torrents/mylist?files=false&bypass_cache=true&limit=\(ACCOUNT_ROWS)")).arr() else { return nil }
        return rows.first { $0["hash"].str()?.lowercased() == hash.lowercased() }?["id"].idString()
    }

    /** The files of a torrent on TorBox's servers; nil while it isn't there yet. */
    private func files(_ torrent: JSON?) throws -> [DebridFile]? {
        guard torrent["download_finished"].bool() == true, torrent["download_present"].bool() == true,
              let rows = torrent["files"].arr() else { return nil }
        if rows.count > 4096 { throw ProviderException.tooLarge(service: name) }
        let files = try rows.map { r -> DebridFile in
            guard let id = r["id"].idString(), (Int(id) ?? -1) >= 0 else { throw ProviderException.malformed(service: name) }
            guard let path = r["name"].str(), !path.isEmpty, path.count <= 4096 else { throw ProviderException.malformed(service: name) }
            guard let size = r["size"].long(), size >= 0 else { throw ProviderException.malformed(service: name) }
            return DebridFile(id: id, path: path, size: UInt64(size))
        }
        if files.isEmpty { return nil }
        if Set(files.map(\.id)).count != files.count { throw ProviderException.malformed(service: name) }
        return files
    }

    private func torrent(_ job: String) async throws -> JSON {
        guard let info = try data(try await send("torrents/myitem?id=\(job)&bypass_cache=true")) else {
            throw ProviderException.fileNotFound(service: name)
        }
        return info
    }

    private func failed(_ torrent: JSON) -> Bool {
        guard let state = torrent["download_state"].str()?.lowercased() else { return false }
        return state.hasPrefix("failed") || state == "error" || state == "missingfiles"
    }

    public func prepare(_ hash: String) async throws -> Prepared {
        // Zipped torrents (100 files or more) would hide the files to pick from.
        let added = try await exchange("torrents/createtorrent", body: .multipart([("magnet", magnet(hash)), ("allow_zip", "false")]))
        let job: String?
        if code(added.body) == "DUPLICATE_ITEM" {
            // Already in the account: use that one.
            job = try await find(hash)
        } else {
            if !(200...299).contains(added.code) { throw failure(added.code, code(added.body)) }
            job = try data(added.body)["torrent_id"].idString()
        }
        // The job ID goes into request paths, so only a plain ID is accepted.
        guard let job, isJobId(job) else { throw ProviderException.malformed(service: name) }
        var stalled = false
        for attempt in 0..<POLLS {
            let info = try await torrent(job)
            if failed(info) { throw ProviderException.service(service: name, detail: "this torrent failed") }
            if let files = try files(info) { return Prepared(service: name, hash: hash, jobId: job, files: files) }
            stalled = info["download_state"].str()?.lowercased().hasPrefix("stalled") == true
            if attempt < POLLS - 1 { try await pollPause(1) }
        }
        throw ProviderException.service(
            service: name,
            detail: stalled ? "no one is sharing this torrent right now; try another source" : "still downloading this torrent; try again shortly"
        )
    }

    public func resolve(_ prepared: Prepared, file: DebridFile) async throws -> String {
        let info = try await torrent(prepared.jobId)
        if failed(info) { throw ProviderException.service(service: name, detail: "this torrent failed") }
        // Same ID, path and size as when it was prepared, or it is gone.
        guard try files(info)?.contains(file) == true else { throw ProviderException.fileNotFound(service: name) }
        // The service asks for the key as a query parameter here, not only in the header.
        let link = try data(try await send("torrents/requestdl?torrent_id=\(prepared.jobId)&file_id=\(file.id)"))
        return try mediaUrl(link.text(), name)
    }
}

/**
 * Memory-only validity cache (never on disk). Cleared whenever a debrid
 * token changes or is rejected, by moving to a new scope.
 */
public final class DebridCache: @unchecked Sendable {
    private final class Entry<T> {
        let value: T
        let deadline: Int
        var used: Int
        init(_ value: T, _ deadline: Int, _ used: Int) {
            self.value = value
            self.deadline = deadline
            self.used = used
        }
    }

    private let now: @Sendable () -> Int
    private let lock = NSLock()
    private var scopeValue = 0
    private var jobs: [String: Entry<Prepared>] = [:]
    private var urls: [String: Entry<String>] = [:]
    private var readySets: [String: Entry<Set<String>>] = [:]

    public init(now: @escaping @Sendable () -> Int = { Int(Date().timeIntervalSince1970 * 1000) }) {
        self.now = now
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    public func scope() -> Int { locked { scopeValue } }

    public func reset() {
        locked {
            scopeValue += 1
            jobs.removeAll()
            urls.removeAll()
            readySets.removeAll()
        }
    }

    private func fileKey(_ service: String, _ hash: String, _ file: DebridFile) -> String { "\(service)|\(hash)|\(file.path)|\(file.size)" }

    public func job(_ service: String, _ hash: String, at: Int) -> Prepared? {
        locked {
            guard at == scopeValue, let e = jobs["\(service)|\(hash)"], e.deadline > now() else { return nil }
            e.used = now()
            return e.value
        }
    }

    public func putJob(_ prepared: Prepared, at: Int) {
        locked {
            guard at == scopeValue else { return }
            put(&jobs, "\(prepared.service)|\(prepared.hash)", prepared, 5 * 60_000, 32)
        }
    }

    public func url(_ service: String, _ hash: String, _ file: DebridFile, at: Int) -> String? {
        locked {
            guard at == scopeValue, let e = urls[fileKey(service, hash, file)], e.deadline > now() else { return nil }
            e.used = now()
            return e.value
        }
    }

    public func putUrl(_ service: String, _ hash: String, _ file: DebridFile, _ url: String, at: Int) {
        locked {
            guard at == scopeValue else { return }
            put(&urls, fileKey(service, hash, file), url, 4 * 60_000, 64)
        }
    }

    /** The account's ready torrents, read again after two minutes. */
    public func ready(_ service: String, at: Int) -> Set<String>? {
        locked {
            guard at == scopeValue, let e = readySets[service], e.deadline > now() else { return nil }
            return e.value
        }
    }

    public func putReady(_ service: String, _ hashes: Set<String>, at: Int) {
        locked {
            guard at == scopeValue else { return }
            put(&readySets, service, hashes, 2 * 60_000, 4)
        }
    }

    public func forget(_ service: String, _ hash: String) {
        locked {
            jobs["\(service)|\(hash)"] = nil
            let prefix = "\(service)|\(hash)|"
            for key in urls.keys where key.hasPrefix(prefix) { urls[key] = nil }
        }
    }

    private func put<T>(_ map: inout [String: Entry<T>], _ key: String, _ value: T, _ ttl: Int, _ max: Int) {
        let t = now()
        map = map.filter { $0.value.deadline > t }
        while map.count >= max, let oldest = map.min(by: { $0.value.used < $1.value.used }) {
            map[oldest.key] = nil
        }
        map[key] = Entry(value, t + ttl, t)
    }
}

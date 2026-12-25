// What is in the viewer's folder, as titles: each file matched to a movie or episode.
import Foundation
import DenCore
import Perception

/** One movie or show in the folder, with its files. */
public struct FolderTitle: Codable, Sendable, Equatable {
    public struct Item: Codable, Sendable, Equatable {
        public var file: FolderFile
        public var season: Int?
        public var episode: Int?

        public init(file: FolderFile, season: Int? = nil, episode: Int? = nil) {
            self.file = file
            self.season = season
            self.episode = episode
        }
    }

    public var ref: TitleRef
    public var items: [Item]

    public init(ref: TitleRef, items: [Item]) {
        self.ref = ref
        self.items = items
    }

    public var addedAt: Int { items.map(\.file.modified).max() ?? 0 }
}

/**
 * The paired folder server and its titles, kept on the device so Home draws at
 * once. Names are looked up in the catalog; a file that can't be matched for
 * certain keeps its own name rather than a guessed title.
 */
public final class FolderLibrary: Perceptible, @unchecked Sendable {
    public struct State: Codable, Sendable, Equatable {
        public var address: FolderAddress?
        public var titles: [FolderTitle] = []
        /** The catalog's answer per name, so a title is looked up once. */
        var matches: [String: TitleRef] = [:]
        /** What the computer said last; nil until it answers, and in a file from an earlier version. */
        var server: ServerSettings?
        /** The profile the titles were read for: another may not see all of them. Nil in a file from an earlier version. */
        var viewer: String?

        /** Asked for before each profile kept its own [RequestList], as is [arrived]. */
        var requested: [TitleRef]?
        var arrived: [TitleRef]?

        public var settings: ServerSettings { server ?? ServerSettings() }

        public init() {}
    }

    private let file: URL?
    private let secrets: SecretStore
    private let storage: Locked<State>
    private let registrar = PerceptionRegistrar()
    private let refreshing = AsyncMutex()
    /** Names the catalog doesn't have: not asked for again until the app restarts. */
    private let missed = Locked<Set<String>>([])
    /** Finds a paired server again when its address changed (Bonjour, in the app). */
    private let locate: Locked<(@Sendable (String) async -> (host: String, port: Int)?)?> = Locked(nil)

    /** This device and app, as the admin page lists them. */
    private let device: String
    private let app: String
    /** The computer's settings, each time they are read. */
    private let onSettings: Locked<(@Sendable (ServerSettings) async -> Void)?> = Locked(nil)

    /** Who is watching, and what their private account's password opened. */
    private struct Watching {
        var viewer = ""
        var token: String?
        var downloads = true
        var adult = false
        /** Goes up with each change, so an answer meant for whoever watched before is dropped. */
        var turn = 0
        /** What each profile sees without a password, to change between them at once. */
        var closed: [String: [FolderTitle]] = [:]
        /** The names known before the account was opened: those found since are forgotten with it, and never saved. */
        var matches: [String: TitleRef]?

        /** Opens the library too, unless its downloads stay hidden. */
        var pass: String? { downloads ? token : nil }
    }
    private let watching = Locked(Watching())

    /** What the computer said to an open private account. */
    public struct Seen: Sendable, Equatable {
        /** False when its time is up, or its password was changed. */
        public let open: Bool
        public let adult: Bool
    }

    public init(dir: URL?, secrets: SecretStore, device: String = "", app: String = "") {
        self.device = device
        self.app = app
        file = dir?.appendingPathComponent("folder.json")
        self.secrets = secrets
        let saved = file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(State.self, from: $0) } ?? State()
        storage = Locked(saved)
        if let viewer = saved.viewer { watching.withLock { $0.closed[viewer] = saved.titles } }
    }

    /**
     * Another profile watches, or their private account was opened or closed. What they may not see goes at once.
     * [again]: what they may see changed on the computer. True when the folder has to be read again.
     */
    @discardableResult
    public func watch(_ viewer: String, token: String? = nil, downloads: Bool = true, again: Bool = false) -> Bool {
        var next = watching.current
        let same = next.viewer == viewer, before = next
        next.viewer = viewer
        next.token = token
        next.downloads = downloads
        if same, before.pass == next.pass, !again {
            // Only what the account may ask of TMDB can have changed.
            if before.token != token { next.adult = false }
            watching.withLock { $0 = next }
            return before.token != token
        }
        next.adult = same && before.token == token && before.adult
        next.turn += 1
        if again { next.closed[viewer] = nil }
        let opening = next.pass != nil
        // The names an open account found go when it is closed, and when another one is opened.
        let forget = before.pass != nil && !(same && opening) ? next.matches : nil
        if forget != nil { next.matches = nil }
        if opening, next.matches == nil { next.matches = forget ?? storage.current.matches }
        watching.withLock { $0 = next }
        // The profile the app starts with keeps the list it saved, also one saved before profiles mattered.
        let kept = storage.current.viewer
        let first = before.viewer.isEmpty && !again && (kept == nil || kept == viewer)
        if !first, !(same && opening) {
            let titles = next.closed[viewer] ?? []
            update { s in
                s.titles = titles
                s.viewer = viewer
                if let forget { s.matches = forget }
            }
        }
        return true
    }

    /** The way to TMDB for an open private account that may have its adult titles. */
    public func openTmdb() -> Via? {
        let now = watching.current
        guard now.adult, let open = now.token, let way = via(Self.tmdb) else { return nil }
        return Via(base: way.base, token: way.token, open: open)
    }

    /**
     * This device's own profiles become the computer's, each with what it kept, which goes there first. Gives everyone's profiles;
     * nothing on this device has moved yet. `shelf` gives what a profile keeps here.
     */
    public func join(_ profiles: [Profile], locked: Set<String>, shelf: @Sendable (String) async -> KeptStore) async throws -> (ids: [String: String], aside: Set<String>, everyone: Everyone) {
        let (at, token) = try pass()
        let joined = try await FolderServer.join(at, token: token, profiles, locked: locked)
        // First, as until then an ID can still mean the one this device had by it. Asking to join again gives the same.
        let everyone = try await FolderServer.moved(at, token: token)
        var aside: Set<String> = []
        for p in profiles {
            guard let id = joined.ids[p.id] else { continue }
            // What was hidden here isn't sent to where nothing hides it.
            if locked.contains(p.id), joined.accounts[p.id]?.private != true { aside.insert(p.id); continue }
            let its = await shelf(p.id)
            its.belong(to: at.id)
            while try await share(its, as: id, pass: nil).more {}
        }
        return (joined.ids, aside, everyone)
    }

    /** What a profile keeps, to the computer and back. */
    public func share(_ shelf: KeptStore, as viewer: String, pass open: String?) async throws -> (everyone: Everyone, more: Bool) {
        let (at, token) = try pass()
        return try await shelf.exchange(viewer) { try await FolderServer.sync(at, token: token, viewer: viewer, pass: open, cursor: $0, $1) }
    }

    /** Tells the computer of a profile that was added, changed or removed here. Nil when it won't have it. */
    public func send(_ one: ProfileStore.Unsent) async throws -> Everyone? {
        let (at, token) = try pass()
        return try await FolderServer.send(at, token: token, one)
    }

    /** Opens [viewer]'s private account. Gives what goes with each call until it is closed. */
    public func open(_ viewer: String, password: String) async throws -> String {
        let (at, token) = try pass()
        return try await FolderServer.open(at, token: token, viewer: viewer, password: password)
    }

    public func close(_ viewer: String, _ open: String) async throws {
        let (at, token) = try pass()
        try await FolderServer.close(at, token: token, viewer: viewer, pass: open)
    }

    public var state: State {
        registrar.access(self, keyPath: \.state)
        return storage.current
    }

    public var connected: Bool { state.address != nil && secrets.has(.folderToken) }

    public func setLocator(_ find: @escaping @Sendable (String) async -> (host: String, port: Int)?) {
        locate.withLock { $0 = find }
    }

    public func setSettingsListener(_ told: @escaping @Sendable (ServerSettings) async -> Void) {
        onSettings.withLock { $0 = told }
    }

    /** The way to [service] through the computer, or nil when it has no key for it. */
    public func via(_ service: String) -> Via? {
        let s = state
        let has = switch service {
        case Self.tmdb: s.settings.keys.tmdb
        case Self.openSubtitles: s.settings.keys.opensubtitles
        default: s.settings.keys.debrid == service
        }
        guard has, let at = s.address, let token = secrets.get(.folderToken) else { return nil }
        return FolderServer.via(at, token: token, service)
    }

    public static let tmdb = "tmdb"
    public static let openSubtitles = "opensubtitles"

    /** The debrid account the computer holds, if any: what isn't in the folder plays through it. */
    public var debrid: DebridService? { connected ? state.settings.service : nil }

    private func update(_ change: (inout State) -> Void) {
        // The folder is read every few seconds while something is on its way: the same list redraws nothing.
        let old = storage.current
        var tried = old
        change(&tried)
        guard tried != old else { return }
        let next = registrar.withMutation(of: self, keyPath: \.state) {
            storage.withLock { s -> State in change(&s); return s }
        }
        // What a password opened is never written down.
        var disk = next
        let now = watching.current
        if now.pass != nil {
            disk.titles = now.closed[now.viewer] ?? []
            disk.matches = now.matches ?? [:]
        }
        if let file, let data = try? JSONEncoder().encode(disk) {
            try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    // MARK: Connecting

    public func pair(host: String, port: Int, code: String) async throws {
        let (address, token) = try await FolderServer.pair(host: host, port: port, code: code, device: device, app: app)
        secrets.set(.folderToken, token)
        if storage.current.address?.id != address.id { forget() }
        update { s in
            if s.address?.id != address.id {
                s.titles = []
                s.requested = nil
                s.arrived = nil
            }
            s.address = address
        }
    }

    public func disconnect() {
        secrets.set(.folderToken, nil)
        forget()
        update { $0 = State() }
    }

    private func forget() {
        watching.withLock {
            $0.turn += 1
            $0.closed = [:]
            $0.matches = $0.matches.map { _ in [:] }
        }
    }

    // MARK: Refreshing

    /** Reads the folder again and matches what is new with [match]. Gives what an open private account was told, if one asked. */
    @discardableResult
    public func refresh(_ match: @escaping @Sendable (FolderName) async throws -> TitleRef?) async throws -> Seen? {
        await refreshing.lock()
        do {
            let seen = try await load(match)
            await refreshing.unlock()
            return seen
        } catch {
            await refreshing.unlock()
            throw error
        }
    }

    private func load(_ match: @escaping @Sendable (FolderName) async throws -> TitleRef?) async throws -> Seen? {
        guard var at = storage.current.address, let token = secrets.get(.folderToken) else { return nil }
        let now = watching.current
        let answer: (items: [FolderFile], open: Bool)
        do {
            answer = try await FolderServer.files(at, token: token, viewer: now.viewer, pass: now.pass)
        } catch ProviderException.network {
            // The router may have given the computer a new address.
            guard let find = locate.current, let moved = await find(at.id) else { throw ProviderException.network }
            at.host = moved.host
            at.port = moved.port
            answer = try await FolderServer.files(at, token: token, viewer: now.viewer, pass: now.pass)
        }
        let files = answer.items
        // Before any name is looked up: a key on the computer makes better matches.
        var settings = try await FolderServer.settings(at, token: token, pass: now.token) ?? ServerSettings()
        let adult = settings.adult == true
        settings.adult = nil
        // Someone else watches by now: this answer isn't for them.
        guard watching.withLock({ w in
            guard w.turn == now.turn, w.token == now.token else { return false }
            w.adult = adult
            return true
        }) else { return nil }
        let seen = now.token == nil ? nil : Seen(open: now.pass == nil || answer.open, adult: adult)
        // Another catalog may know the names that the last one didn't.
        if settings.keys.tmdb, !storage.current.settings.keys.tmdb { missed.withLock { $0 = [] } }
        let moved = at
        update { s in
            guard s.address?.id == moved.id else { return }
            s.address = moved
            s.server = settings
        }
        if storage.current.address?.id == at.id { await onSettings.current?(settings) }
        let parsed = files.map { f -> (FolderFile, FolderName) in
            var name = FolderName.parse(f.path)
            if let match = f.match {
                name.imdbId = match
                if let chosen = f.matchName {
                    name.title = chosen
                    name.year = f.matchYear
                }
            }
            return (f, name)
        }
        var known = storage.current.matches
        // A title chosen on the computer goes by its own name, whatever the file is called.
        for (f, n) in parsed where f.matchName != nil {
            if let id = n.imdbId { known[Self.matchKey(n)] = Self.byId(n, id) }
        }
        var wanted: [String: FolderName] = [:]
        for (_, n) in parsed where known[Self.matchKey(n)] == nil && !missed.current.contains(Self.matchKey(n)) { wanted[Self.matchKey(n)] = n }

        // What is known shows at once; the rest takes its poster as the catalog answers.
        let place = at
        let show = { (matches: [String: TitleRef]) in
            let titles = Self.group(parsed, matches)
            if now.pass == nil { self.watching.withLock { if $0.turn == now.turn { $0.closed[now.viewer] = titles } } }
            self.update { s in
                // Disconnected, or paired with another computer, while this was loading.
                guard s.address?.id == place.id, self.watching.current.turn == now.turn else { return }
                s.address = place
                s.viewer = now.viewer
                s.matches.merge(matches) { $1 }
                s.titles = titles
            }
        }
        show(known)
        guard !wanted.isEmpty else { return seen }

        var found = known
        await withTaskGroup(of: (String, TitleRef?).self) { group in
            var queue = Array(wanted)
            func next() {
                guard let (key, name) = queue.popLast() else { return }
                group.addTask {
                    if let id = name.imdbId {
                        return (key, Self.byId(name, id))
                    }
                    // Offline or an error: asked again next time.
                    let ref: TitleRef?
                    do { ref = try await match(name) } catch { return (key, nil) }
                    if ref == nil { self.missed.withLock { _ = $0.insert(key) } }
                    return (key, ref)
                }
            }
            for _ in 0..<4 { next() }
            for await (key, ref) in group {
                if let ref { found[key] = ref }
                next()
            }
        }
        try Task.checkCancellation()
        show(found)
        return seen
    }

    // MARK: Requests

    /** What an earlier version kept as asked for; it goes to the first profile's [RequestList], once. */
    public func takeEarlierRequests() -> [TitleRef] {
        let s = storage.current
        let all = (s.requested ?? []) + (s.arrived ?? [])
        if s.requested != nil || s.arrived != nil {
            update { $0.requested = nil; $0.arrived = nil }
        }
        return all
    }

    private func pass() throws -> (FolderAddress, String) {
        guard let at = storage.current.address, let token = secrets.get(.folderToken) else { throw ProviderException.network }
        return (at, token)
    }

    /** Asks for a title that isn't in the folder: it goes on the computer's list. */
    public func request(_ ref: TitleRef, _ part: Part = Part(), profile: String = "") async throws -> RequestAnswer {
        let (at, token) = try pass()
        let now = watching.current
        return try await FolderServer.request(at, token: token, ref, part, profile: profile, viewer: now.viewer, pass: now.pass)
    }

    /** These are here now, so [profile] waits for them no more. */
    public func ready(_ ids: [String], profile: String) async throws {
        let (at, token) = try pass()
        try await FolderServer.ready(at, token: token, ids, profile: profile, viewer: watching.current.viewer)
    }

    /** The computer's request list, or nil when nothing works through it. */
    public func queue() async throws -> [QueuedRequest]? {
        let (at, token) = try pass()
        let now = watching.current
        return try await FolderServer.queue(at, token: token, viewer: now.viewer, pass: now.pass)
    }

    /** Says which of several to get for a title. */
    public func choose(_ id: String, _ key: String) async throws {
        let (at, token) = try pass()
        let now = watching.current
        try await FolderServer.choose(at, token: token, id, key, viewer: now.viewer, pass: now.pass)
    }

    /** One title, though the catalogs gave it two IDs. */
    public static func same(_ a: TitleRef, _ b: TitleRef) -> Bool {
        a.id == b.id || (a.kind == b.kind && FolderName.key(a.name) == FolderName.key(b.name) && a.year != nil && a.year?.prefix(4) == b.year?.prefix(4))
    }

    /** True when a search result is in the folder already. */
    public func has(_ ref: TitleRef) -> Bool { state.titles.contains { Self.same($0.ref, ref) } }

    private static func byId(_ n: FolderName, _ id: String) -> TitleRef {
        TitleRef(id: id, kind: n.kind, name: n.title, poster: Artwork.poster(id), year: n.year.map(String.init))
    }

    static func matchKey(_ n: FolderName) -> String {
        n.imdbId ?? "\(n.kind.rawValue)|\(FolderName.key(n.title))|\(n.year.map(String.init) ?? "")"
    }

    /** Files under their titles: newest first, episodes in order. */
    static func group(_ files: [(FolderFile, FolderName)], _ matches: [String: TitleRef]) -> [FolderTitle] {
        var titles: [String: FolderTitle] = [:]
        for (file, name) in files {
            let ref = matches[matchKey(name)] ?? unmatched(name)
            titles[ref.id, default: FolderTitle(ref: ref, items: [])].items.append(.init(file: file, season: name.season, episode: name.episode))
        }
        return titles.values.map { t in
            var t = t
            t.items.sort { ($0.season ?? 0, $0.episode ?? 0, -$0.file.size, $0.file.path) < ($1.season ?? 0, $1.episode ?? 0, -$1.file.size, $1.file.path) }
            return t
        }.sorted { $0.addedAt != $1.addedAt ? $0.addedAt > $1.addedAt : $0.ref.name < $1.ref.name }
    }

    /** A title only this folder knows. Its ID comes from its name, so progress survives a moved file. */
    private static func unmatched(_ n: FolderName) -> TitleRef {
        let key = matchKey(n).utf8.map { String(format: "%02x", $0) }.joined()
        return TitleRef(id: idPrefix + key, kind: n.kind, name: n.title, year: n.year.map(String.init))
    }

    static let idPrefix = "folder-"

    /** True for a title the catalog doesn't know. */
    public static func isUnmatched(_ ref: TitleRef) -> Bool { ref.id.hasPrefix(idPrefix) }

    // MARK: Reading

    public func title(_ id: String) -> FolderTitle? { state.titles.first { $0.ref.id == id } }

    public func titles(_ kind: Kind? = nil) -> [TitleRef] {
        state.titles.map(\.ref).filter { kind == nil || $0.kind == kind }
    }

    /** The file for a movie or episode: the largest, when there are several. */
    public func file(_ target: PlayTarget) -> FolderFile? {
        title(target.title.id)?.items.first { $0.season == target.season && $0.episode == target.episode }?.file
    }

    /** The page of a title the catalog doesn't know, from its files alone. */
    public func detail(_ ref: TitleRef) -> TitleDetail? {
        guard let t = title(ref.id) else { return nil }
        var seen = Set<[Int]>()
        let episodes = t.items.compactMap { i -> EpisodeInfo? in
            guard let s = i.season, let e = i.episode, seen.insert([s, e]).inserted else { return nil }
            return EpisodeInfo(season: s, episode: e, title: "Episode \(e)")
        }
        return TitleDetail(ref: t.ref, episodes: episodes)
    }

    /** [detail] with only the episodes that are in the folder, adding any the catalog lacks. */
    public func narrowed(_ detail: TitleDetail) -> TitleDetail {
        guard detail.ref.kind == .series, let own = self.detail(detail.ref)?.episodes, !own.isEmpty else { return detail }
        var d = detail
        d.episodes = own.map { mine in detail.episodes.first { $0.season == mine.season && $0.episode == mine.episode } ?? mine }
        return d
    }

    /** [detail] with the folder's episodes and every other one that is out, which can be asked for. */
    public func withMissing(_ detail: TitleDetail, today: String = Release.today()) -> TitleDetail {
        guard title(detail.ref.id) != nil else { return detail }
        var d = narrowed(detail)
        guard detail.ref.imdbId != nil, d.ref.kind == .series else { return d }
        let here = Set(d.episodes.map { Part(season: $0.season, episode: $0.episode) })
        d.episodes += detail.episodes.filter { e in !here.contains(Part(season: e.season, episode: e.episode)) && Release.date(e.released).map { $0 <= today } ?? true }
        return d
    }

    /** What the player needs: the link and the header that opens it. */
    public func link(_ id: String, ext: String) -> (url: URL, headers: [String: String])? {
        guard let at = storage.current.address, let token = secrets.get(.folderToken), let url = FolderServer.link(at, id, ext: ext) else { return nil }
        return (url, FolderServer.headers(token))
    }
}

@available(iOS 17, macOS 14, *)
extension FolderLibrary: Observable {}

// What is in the viewer's folder, as titles: each file matched to a movie or episode.
import Foundation
import KinemaCore
import Observation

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
public final class FolderLibrary: Observable, @unchecked Sendable {
    public struct State: Codable, Sendable, Equatable {
        public var address: FolderAddress?
        public var titles: [FolderTitle] = []
        /** The catalog's answer per name, so a title is looked up once. */
        var matches: [String: TitleRef] = [:]

        public init() {}
    }

    private let file: URL?
    private let secrets: SecretStore
    private let storage: Locked<State>
    private let registrar = ObservationRegistrar()
    private let refreshing = AsyncMutex()
    /** Names the catalog doesn't have: not asked for again until the app restarts. */
    private let missed = Locked<Set<String>>([])
    /** Finds a paired server again when its address changed (Bonjour, in the app). */
    private let locate: Locked<(@Sendable (String) async -> (host: String, port: Int)?)?> = Locked(nil)

    public init(dir: URL?, secrets: SecretStore) {
        file = dir?.appendingPathComponent("folder.json")
        self.secrets = secrets
        storage = Locked(file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(State.self, from: $0) } ?? State())
    }

    public var state: State {
        registrar.access(self, keyPath: \.state)
        return storage.current
    }

    public var connected: Bool { state.address != nil && secrets.has(.folderToken) }

    public func setLocator(_ find: @escaping @Sendable (String) async -> (host: String, port: Int)?) {
        locate.withLock { $0 = find }
    }

    private func update(_ change: (inout State) -> Void) {
        let next = registrar.withMutation(of: self, keyPath: \.state) {
            storage.withLock { s -> State in change(&s); return s }
        }
        if let file, let data = try? JSONEncoder().encode(next) {
            try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    // MARK: Connecting

    public func pair(host: String, port: Int, code: String) async throws {
        let (address, token) = try await FolderServer.pair(host: host, port: port, code: code)
        secrets.set(.folderToken, token)
        update { s in
            if s.address?.id != address.id { s.titles = [] }
            s.address = address
        }
    }

    /** Asks again for names nobody knew, as after another catalog was added. */
    public func retryMissed() { missed.withLock { $0 = [] } }

    public func disconnect() {
        secrets.set(.folderToken, nil)
        update { $0 = State() }
    }

    // MARK: Refreshing

    /** Reads the folder again and matches what is new with [match]. */
    public func refresh(_ match: @escaping @Sendable (FolderName) async throws -> TitleRef?) async throws {
        await refreshing.lock()
        do {
            try await load(match)
            await refreshing.unlock()
        } catch {
            await refreshing.unlock()
            throw error
        }
    }

    private func load(_ match: @escaping @Sendable (FolderName) async throws -> TitleRef?) async throws {
        guard var at = storage.current.address, let token = secrets.get(.folderToken) else { return }
        let files: [FolderFile]
        do {
            files = try await FolderServer.files(at, token: token)
        } catch ProviderException.network {
            // The router may have given the computer a new address.
            guard let find = locate.current, let moved = await find(at.id) else { throw ProviderException.network }
            at.host = moved.host
            at.port = moved.port
            files = try await FolderServer.files(at, token: token)
        }
        let parsed = files.map { ($0, FolderName.parse($0.path)) }
        let known = storage.current.matches
        var wanted: [String: FolderName] = [:]
        for (_, n) in parsed where known[Self.matchKey(n)] == nil && !missed.current.contains(Self.matchKey(n)) { wanted[Self.matchKey(n)] = n }

        // What is known shows at once; the rest takes its poster as the catalog answers.
        let place = at
        let show = { (matches: [String: TitleRef]) in
            let titles = Self.group(parsed, matches)
            self.update { s in
                // Disconnected, or paired with another computer, while this was loading.
                guard s.address?.id == place.id else { return }
                s.address = place
                s.matches.merge(matches) { $1 }
                s.titles = titles
            }
        }
        show(known)
        guard !wanted.isEmpty else { return }

        var found = known
        await withTaskGroup(of: (String, TitleRef?).self) { group in
            var queue = Array(wanted)
            func next() {
                guard let (key, name) = queue.popLast() else { return }
                group.addTask {
                    if let id = name.imdbId {
                        return (key, TitleRef(id: id, kind: name.kind, name: name.title, poster: Artwork.poster(id), year: name.year.map(String.init)))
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

    /** What the player needs: the link and the header that opens it. */
    public func link(_ id: String, ext: String) -> (url: URL, headers: [String: String])? {
        guard let at = storage.current.address, let token = secrets.get(.folderToken), let url = FolderServer.link(at, id, ext: ext) else { return nil }
        return (url, FolderServer.headers(token))
    }
}

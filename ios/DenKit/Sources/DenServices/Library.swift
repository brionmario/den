// Ported from android/app/src/main/java/com/brionmario/den/data/Library.kt at 5570daf.
//
// Kotlin's `Progress` is `WatchProgress` here: Foundation has a `Progress` of its own,
// and a screen that imports both would have to spell the module out each time.
import Foundation
import DenCore
import Perception

public struct SavedTitle: Codable, Sendable, Equatable {
    public var title: TitleRef
    public var addedAt: Int

    public init(title: TitleRef, addedAt: Int) {
        self.title = title
        self.addedAt = addedAt
    }
}

/** A confirmed player position. Only real observations are stored. */
public struct WatchProgress: Codable, Sendable, Equatable {
    public var positionMs: Int
    public var durationMs: Int?
    public var watched: Bool
    public var updatedAt: Int

    public init(positionMs: Int, durationMs: Int? = nil, watched: Bool = false, updatedAt: Int) {
        self.positionMs = positionMs
        self.durationMs = durationMs
        self.watched = watched
        self.updatedAt = updatedAt
    }

    enum CodingKeys: String, CodingKey { case positionMs, durationMs, watched, updatedAt }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        positionMs = try c.decode(Int.self, forKey: .positionMs)
        durationMs = try c.decodeIfPresent(Int.self, forKey: .durationMs)
        watched = try c.decodeIfPresent(Bool.self, forKey: .watched) ?? false
        updatedAt = try c.decode(Int.self, forKey: .updatedAt)
    }
}

/** The release last played of a title, kept raw, to pick a like one for the next episode or when resuming. */
public struct SavedRelease: Codable, Sendable, Equatable {
    public var name: String
    public var fileName: String?
    public var size: Int?

    public init(name: String, fileName: String? = nil, size: Int? = nil) {
        self.name = name
        self.fileName = fileName
        self.size = size
    }
}

/** One movie or episode in the watch history, with when it was last played. */
public struct HistoryEntry: Codable, Sendable, Equatable {
    public var title: TitleRef
    public var season: Int?
    public var episode: Int?
    public var at: Int

    public init(title: TitleRef, season: Int? = nil, episode: Int? = nil, at: Int) {
        self.title = title
        self.season = season
        self.episode = episode
        self.at = at
    }
}

public struct LibraryData: Codable, Sendable, Equatable {
    public var titles: [SavedTitle] = [] { didSet { index = TitleIndex() } }
    /** Key: [progressKey]. */
    public var progress: [String: WatchProgress] = [:] { didSet { index = TitleIndex() } }
    /** Last title touched, for "Continue watching" when it is not in the library. */
    public var recent: [TitleRef] = []
    public var lastRelease: [String: SavedRelease] = [:]
    /** Titles taken off Continue watching by ID. Playing one again puts it back. */
    public var hiddenFromContinue: Set<String> = []
    /** What was played and when, newest first: one entry per movie or episode. */
    public var history: [HistoryEntry] = []
    /** False until the history was first filled from the progress saved before it existed. */
    public var historyStarted = false
    /** Our genres ([Genre] names) of titles in the history, by title ID, for Home's rows. */
    public var genres: [String: [String]] = [:]

    /** [progress] by title ID, so a poster's lookup doesn't scan every saved episode. Built once per state, when read. */
    private var index = TitleIndex()

    public init(
        titles: [SavedTitle] = [],
        progress: [String: WatchProgress] = [:],
        recent: [TitleRef] = [],
        lastRelease: [String: SavedRelease] = [:],
        hiddenFromContinue: Set<String> = [],
        history: [HistoryEntry] = [],
        historyStarted: Bool = false,
        genres: [String: [String]] = [:]
    ) {
        self.titles = titles
        self.progress = progress
        self.recent = recent
        self.lastRelease = lastRelease
        self.hiddenFromContinue = hiddenFromContinue
        self.history = history
        self.historyStarted = historyStarted
        self.genres = genres
    }

    enum CodingKeys: String, CodingKey {
        case titles, progress, recent, lastRelease, hiddenFromContinue, history, historyStarted, genres
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        titles = try c.decodeIfPresent([SavedTitle].self, forKey: .titles) ?? []
        progress = try c.decodeIfPresent([String: WatchProgress].self, forKey: .progress) ?? [:]
        recent = try c.decodeIfPresent([TitleRef].self, forKey: .recent) ?? []
        lastRelease = try c.decodeIfPresent([String: SavedRelease].self, forKey: .lastRelease) ?? [:]
        hiddenFromContinue = try c.decodeIfPresent(Set<String>.self, forKey: .hiddenFromContinue) ?? []
        history = try c.decodeIfPresent([HistoryEntry].self, forKey: .history) ?? []
        historyStarted = try c.decodeIfPresent(Bool.self, forKey: .historyStarted) ?? false
        genres = try c.decodeIfPresent([String: [String]].self, forKey: .genres) ?? [:]
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(titles, forKey: .titles)
        try c.encode(progress, forKey: .progress)
        try c.encode(recent, forKey: .recent)
        try c.encode(lastRelease, forKey: .lastRelease)
        try c.encode(hiddenFromContinue.sorted(), forKey: .hiddenFromContinue)
        try c.encode(history, forKey: .history)
        try c.encode(historyStarted, forKey: .historyStarted)
        try c.encode(genres, forKey: .genres)
    }

    public static func == (a: LibraryData, b: LibraryData) -> Bool {
        a.titles == b.titles && a.progress == b.progress && a.recent == b.recent && a.lastRelease == b.lastRelease &&
            a.hiddenFromContinue == b.hiddenFromContinue && a.history == b.history && a.historyStarted == b.historyStarted && a.genres == b.genres
    }

    /** One saved playback by progress key, for [byTitle]. */
    public struct KeyedProgress: Sendable {
        public let key: String
        public let value: WatchProgress
    }

    var byTitle: [String: [KeyedProgress]] {
        index.get(progress)
    }

    /** The saved progress of one movie or episode. */
    public func entry(_ id: String, season: Int? = nil, episode: Int? = nil) -> WatchProgress? {
        progress[progressKey(id, season: season, episode: episode)]
    }
}

/** Lazily built [LibraryData.byTitle]; a fresh one for every changed state. */
final class TitleIndex: @unchecked Sendable {
    private var built: [String: [LibraryData.KeyedProgress]]?
    private let lock = NSLock()

    func get(_ progress: [String: WatchProgress]) -> [String: [LibraryData.KeyedProgress]] {
        lock.lock()
        defer { lock.unlock() }
        if let built { return built }
        var map: [String: [LibraryData.KeyedProgress]] = [:]
        for (key, value) in progress {
            map[parseProgressKey(key).id, default: []].append(LibraryData.KeyedProgress(key: key, value: value))
        }
        built = map
        return map
    }
}

public func progressKey(_ id: String, season: Int? = nil, episode: Int? = nil) -> String {
    if let season, let episode { return "\(id):\(season):\(episode)" }
    return id
}

/** A [progressKey] split back into its title ID, season and episode. */
public struct ProgressKeyParts: Sendable, Equatable {
    public let id: String
    public let season: Int?
    public let episode: Int?

    public init(_ id: String, _ season: Int? = nil, _ episode: Int? = nil) {
        self.id = id
        self.season = season
        self.episode = episode
    }
}

/**
 * The parts of a [progressKey]. Only a trailing `:<season>:<episode>` is
 * taken off, so a title ID with colons of its own (`tmdb:series:123`) stays
 * whole.
 */
public func parseProgressKey(_ key: String) -> ProgressKeyParts {
    // ":(\d+):(\d+)$"
    let chars = Array(key.utf8)
    var i = chars.count
    func digitsBack() -> Int? {
        let end = i
        while i > 0, chars[i - 1] >= 48, chars[i - 1] <= 57 { i -= 1 }
        return i < end ? end : nil
    }
    guard let eEnd = digitsBack() else { return ProgressKeyParts(key) }
    let eStart = i
    guard i > 0, chars[i - 1] == UInt8(ascii: ":") else { return ProgressKeyParts(key) }
    i -= 1
    guard let sEnd = digitsBack() else { return ProgressKeyParts(key) }
    let sStart = i
    guard i > 0, chars[i - 1] == UInt8(ascii: ":") else { return ProgressKeyParts(key) }
    let start = i - 1
    // The match must not start the key: the ID can't be empty.
    guard start > 0 else { return ProgressKeyParts(key) }
    guard let season = Int(String(decoding: chars[sStart..<sEnd], as: UTF8.self)),
          let episode = Int(String(decoding: chars[eStart..<eEnd], as: UTF8.self)) else { return ProgressKeyParts(key) }
    return ProgressKeyParts(String(decoding: chars[0..<start], as: UTF8.self), season, episode)
}

/** What of a profile's library is kept and shown: the owner's switches, and whether a private account is open. */
public struct LibraryLimits: Sendable, Equatable {
    /** The place in a video and what was watched are kept. */
    public var keep = true
    /** They show. */
    public var history = true
    /** Titles TMDB marks as adult show, on the watchlist too. */
    public var adult = false

    public init(keep: Bool = true, history: Bool = true, adult: Bool = false) {
        self.keep = keep
        self.history = history
        self.adult = adult
    }

    func shown(_ all: LibraryData) -> LibraryData {
        var d = keep && history ? all : LibraryData(titles: all.titles, historyStarted: all.historyStarted)
        guard !adult else { return d }
        let hidden = Set((d.titles.map(\.title) + d.recent + d.history.map(\.title)).filter { $0.adult == true }.map(\.id))
        guard !hidden.isEmpty else { return d }
        d.titles.removeAll { hidden.contains($0.title.id) }
        d.recent.removeAll { hidden.contains($0.id) }
        d.history.removeAll { hidden.contains($0.title.id) }
        return d
    }
}

/**
 * The personal library: membership, watched state and resume points, in one
 * JSON file in Application Support. Writes are serialized and atomic, off the main thread.
 */
public final class Library: Perceptible, @unchecked Sendable {
    private let file: URL?
    /** What is kept, and what of it shows. */
    private struct Both {
        var data: LibraryData { didSet { shown = limits.shown(data) } }
        var limits = LibraryLimits() { didSet { if limits != oldValue { shown = limits.shown(data) } } }
        private(set) var shown: LibraryData

        init(_ data: LibraryData) {
            self.data = data
            shown = LibraryLimits().shown(data)
        }
    }
    private let storage: Locked<Both>
    private let registrar = PerceptionRegistrar()
    private let writes = DispatchQueue(label: "com.brionmario.den.library", qos: .utility)
    private let pendingWrite = Locked(false)
    private let changed = Locked(0)
    /** False when there was no file, or it couldn't be read. */
    let wasRead: Bool

    /** [dir] nil keeps the library in memory only. */
    public init(dir: URL?) {
        file = dir?.appendingPathComponent("library.json")
        let saved = Self.load(file)
        wasRead = saved != nil
        var data = saved ?? LibraryData()
        if !data.historyStarted {
            data.history = data.seededHistory()
            data.historyStarted = true
        }
        storage = Locked(Both(data))
    }

    public var state: LibraryData {
        registrar.access(self, keyPath: \.state)
        return storage.current.shown
    }

    /** What the owner lets this profile keep, and what of it shows now. Nothing kept is deleted by it. */
    public func limit(_ limits: LibraryLimits) {
        guard storage.current.limits != limits else { return }
        registrar.withMutation(of: self, keyPath: \.state) { storage.withLock { $0.limits = limits } }
    }

    private var keeps: Bool { storage.current.limits.keep }

    /** All that is kept, also what doesn't show. */
    var everything: LibraryData { storage.current.data }
    /** Goes up with each change. */
    var revision: Int { changed.current }

    /** What the computer had joined this. */
    func take(_ data: LibraryData) { change { $0 = data } }

    private static func load(_ file: URL?) -> LibraryData? {
        guard let file, let bytes = try? Data(contentsOf: file) else { return nil }
        do {
            return try JSONDecoder().decode(LibraryData.self, from: bytes)
        } catch {
            // Unreadable: keep a copy before the next save replaces it, so nothing is lost for good.
            let copy = file.appendingPathExtension("unreadable")
            try? FileManager.default.removeItem(at: copy)
            try? FileManager.default.copyItem(at: file, to: copy)
            return nil
        }
    }

    private func change(_ transform: (inout LibraryData) -> Void) {
        registrar.withMutation(of: self, keyPath: \.state) {
            storage.withLock { transform(&$0.data) }
        }
        changed.withLock { $0 += 1 }
        guard let file else { return }
        // Several changes in a row are written once, with the latest state.
        let scheduled = pendingWrite.withLock { pending -> Bool in
            if pending { return false }
            pending = true
            return true
        }
        guard scheduled else { return }
        writes.async { [storage, pendingWrite] in
            pendingWrite.withLock { $0 = false }
            let snapshot = storage.current.data
            guard let bytes = try? JSONEncoder().encode(snapshot) else { return }
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? bytes.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    /** Waits for saves already started, for tests and before the app is suspended. */
    public func flush() {
        writes.sync {}
    }

    public func contains(_ id: String) -> Bool { state.titles.contains { $0.title.id == id } }

    public func toggle(_ title: TitleRef) {
        change { data in
            if data.titles.contains(where: { $0.title.id == title.id }) {
                data.titles.removeAll { $0.title.id == title.id }
            } else {
                data.titles.insert(SavedTitle(title: title, addedAt: wallMs()), at: 0)
            }
        }
    }

    public func touch(_ title: TitleRef) {
        guard keeps else { return }
        change { data in
            data.recent = Array(([title] + data.recent.filter { $0.id != title.id }).prefix(30))
        }
    }

    public func record(_ title: TitleRef, season: Int?, episode: Int?, positionMs: Int, durationMs: Int?, watched: Bool) {
        guard keeps else { return }
        change { data in
            let key = progressKey(title.id, season: season, episode: episode)
            let before = data.progress[key]
            let wasWatched = before?.watched == true
            let now = wallMs()
            // A save made before the player knows the length keeps the length saved before.
            let entry = WatchProgress(positionMs: positionMs, durationMs: durationMs ?? before?.durationMs, watched: watched || wasWatched, updatedAt: now)
            let history = data.historyAfterPlaying(title, season: season, episode: episode, positionMs: positionMs, watched: watched, now: now)
            data.progress[key] = entry
            data.hiddenFromContinue.remove(title.id)
            data.history = history
        }
    }

    /** Takes a title off Continue watching. Its progress and watched episodes stay. */
    public func hideFromContinue(_ id: String) {
        change { $0.hiddenFromContinue.insert(id) }
    }

    public func clearHistory() {
        change {
            $0.history = []
            $0.genres = [:]
        }
    }

    /** Keeps a history title's genres, so Home can pick rows from what was watched. */
    public func noteGenres(_ id: String, _ genres: [Genre]) {
        change { data in
            // Only titles still in the history, so the map doesn't grow without end.
            let kept = Set(data.history.map(\.title.id))
            var map = data.genres
            map[id] = genres.map(\.name)
            data.genres = map.filter { kept.contains($0.key) }
        }
    }

    public func setWatched(_ id: String, season: Int?, episode: Int?, watched: Bool) {
        guard keeps else { return }
        change { data in
            data.progress[progressKey(id, season: season, episode: episode)] = WatchProgress(positionMs: 0, durationMs: nil, watched: watched, updatedAt: wallMs())
        }
    }

    public func rememberRelease(_ titleId: String, _ release: SavedRelease) {
        guard keeps else { return }
        change { $0.lastRelease[titleId] = release }
    }

    public func progress(_ id: String, season: Int? = nil, episode: Int? = nil) -> WatchProgress? {
        state.entry(id, season: season, episode: episode)
    }

    /** Titles with an unfinished position, newest first. */
    public func continueWatching(_ data: LibraryData? = nil) -> [TitleRef] {
        (data ?? state).continueWatching()
    }

    public func titles(_ kind: Kind? = nil) -> [TitleRef] {
        state.titles.map(\.title).filter { kind == nil || $0.kind == kind }
    }
}

@available(iOS 17, macOS 14, *)
extension Library: Observable {}

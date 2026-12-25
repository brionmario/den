// What a profile keeps, and how it stays the same on every device: records with a time each, of which the newest wins.
// server/den_kept.py stores them. web/lib/kept.ts and Kept.kt make the same records: change the three together.
import Foundation
import DenCore

/** A title as every app writes it. */
struct SharedTitle: Codable, Sendable, Equatable {
    var id: String
    var kind: String
    var name: String
    var year: String?
    var poster: String?
    var released: String?
    var adult: Bool?
    /** Only the browser has it: the title came from TMDB, so it shows only while the account that found it is open. */
    var tmdb: Int?

    init(_ t: TitleRef) {
        id = Self.shared(t.id)
        kind = t.kind == .movie ? "movie" : "series"
        name = t.name
        year = t.year
        poster = t.poster
        released = t.released
        adult = t.adult
    }

    var ref: TitleRef? {
        guard kind == "movie" || kind == "series" else { return nil }
        var t = TitleRef(id: Self.own(id), kind: kind == "movie" ? .movie : .series, name: name, poster: poster, year: year, released: released)
        if adult == true || tmdb != nil { t.adult = true }
        return t
    }

    private static let prefix = "folder|"

    /** A title only the folder knows goes by its name. Each app has its own ID for one, with an episode after it in a place. */
    static func shared(_ id: String) -> String {
        guard id.hasPrefix(FolderLibrary.idPrefix) else { return id }
        let rest = id.dropFirst(FolderLibrary.idPrefix.count), hex = rest.prefix { $0 != ":" }
        var bytes: [UInt8] = []
        var i = hex.startIndex
        while let j = hex.index(i, offsetBy: 2, limitedBy: hex.endIndex), j > i {
            guard let b = UInt8(hex[i..<j], radix: 16) else { return id }
            bytes.append(b)
            i = j
        }
        guard let name = String(bytes: bytes, encoding: .utf8), let first = name.first else { return id }
        return prefix + first.lowercased() + name.dropFirst() + rest.dropFirst(hex.count)
    }

    static func own(_ id: String) -> String {
        guard id.hasPrefix(prefix) else { return id }
        let rest = String(id.dropFirst(prefix.count)), name = rest.prefix { $0 != ":" }
        guard let first = name.first else { return id }
        return FolderLibrary.idPrefix + (first.uppercased() + name.dropFirst()).utf8.map { String(format: "%02x", $0) }.joined() + rest.dropFirst(name.count)
    }
}

/** What a record holds: only the parts its kind has. */
struct SharedValue: Codable, Sendable, Equatable {
    var title: SharedTitle?
    var season: Int?
    var episode: Int?
    var ms: Int?
    var of: Int?
    var done: Bool?
    var at: Int?
    var seen: Bool?
    var `as`: String?
    var list: [String]?
    /** How many episodes the folder had when it was asked for. */
    var had: Int?

    /** Short, so what was sent isn't kept twice. */
    var mark: String {
        let coder = JSONEncoder()
        coder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in (try? coder.encode(self)) ?? Data() { hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01b3 }
        return String(hash, radix: 36)
    }
}

/** A nil value is one that was taken away. */
struct SharedRecord: Codable, Sendable, Equatable {
    var key: String
    var at: Int
    var value: SharedValue?

    var kind: String { String(key.prefix { $0 != ":" }) }
    /** This app's own ID, or progress key. */
    var id: String { SharedTitle.own(String(key.drop { $0 != ":" }.dropFirst())) }
}

/** All that one profile keeps. */
struct Kept: Equatable {
    var library = LibraryData()
    var searches: [String] = []
    var asked: [RequestList.Asked] = []
    var news: [RequestList.News] = []

    fileprivate typealias Entry = (value: SharedValue, at: Int?)

    fileprivate func records() -> [String: Entry] {
        var all: [String: Entry] = [:]
        var known: [String: TitleRef] = [:]
        for t in (library.history.map(\.title) + library.recent + library.titles.map(\.title)).reversed() { known[t.id] = t }
        for t in library.titles { all["list:" + SharedTitle.shared(t.title.id)] = (SharedValue(title: SharedTitle(t.title)), t.addedAt) }
        for (key, p) in library.progress {
            let k = parseProgressKey(key)
            let value = SharedValue(title: known[k.id].map(SharedTitle.init), season: k.season, episode: k.episode, ms: p.positionMs, of: p.durationMs, done: p.watched)
            all["place:" + SharedTitle.shared(key)] = (value, p.updatedAt)
        }
        for h in library.history {
            let key = SharedTitle.shared(progressKey(h.title.id, season: h.season, episode: h.episode))
            all["seen:" + key] = (SharedValue(title: SharedTitle(h.title), season: h.season, episode: h.episode, at: h.at), h.at)
        }
        for id in library.hiddenFromContinue { all["hidden:" + SharedTitle.shared(id)] = (SharedValue(), nil) }
        for a in asked { all["asked:" + SharedTitle.shared(a.key)] = (SharedValue(title: SharedTitle(a.ref), season: a.season, episode: a.episode, as: a.by, had: a.had), nil) }
        for n in news {
            let at = Int(n.at.timeIntervalSince1970 * 1000)
            all["news:" + SharedTitle.shared(n.key)] = (SharedValue(title: SharedTitle(n.ref), season: n.season, episode: n.episode, at: at, seen: n.seen), at)
        }
        if !searches.isEmpty { all["searches"] = (SharedValue(list: searches), nil) }
        return all
    }

    fileprivate mutating func take(_ r: SharedRecord, joining: Bool) {
        let id = r.id, title = r.value?.title?.ref
        switch r.kind {
        case "list":
            library.titles.removeAll { $0.title.id == id }
            if let title { library.titles = (library.titles + [SavedTitle(title: title, addedAt: r.at)]).sorted { $0.addedAt > $1.addedAt } }
        case "place":
            guard let v = r.value, let ms = v.ms else { library.progress[id] = nil; return }
            library.progress[id] = WatchProgress(positionMs: max(0, ms), durationMs: v.of, watched: v.done == true, updatedAt: r.at)
            // So Continue watching has its name, before it has run long enough for the history.
            if let title, !(library.history.map(\.title) + library.recent + library.titles.map(\.title)).contains(where: { $0.id == title.id }) { library.recent.append(title) }
        case "seen":
            let k = parseProgressKey(id)
            library.history.removeAll { $0.title.id == k.id && $0.season == k.season && $0.episode == k.episode }
            if let title {
                library.history = Array((library.history + [HistoryEntry(title: title, season: k.season, episode: k.episode, at: r.at)]).sorted { $0.at > $1.at }.prefix(HISTORY_MAX))
            }
        case "hidden":
            if r.value == nil { library.hiddenFromContinue.remove(id) } else { library.hiddenFromContinue.insert(id) }
        case "searches":
            let list = r.value?.list ?? []
            searches = Array((joining ? searches + list.filter { !searches.contains($0) } : list).prefix(RecentSearches.MAX))
        case "asked":
            asked.removeAll { $0.key == id }
            if let title { asked.append(.init(ref: title, by: r.value?.as ?? "", season: r.value?.season, episode: r.value?.episode, had: r.value?.had)) }
        case "news":
            news.removeAll { $0.key == id }
            if let title {
                let at = Date(timeIntervalSince1970: Double(r.value?.at ?? r.at) / 1000)
                news = Array((news + [.init(ref: title, at: at, seen: r.value?.seen == true, season: r.value?.season, episode: r.value?.episode)]).sorted { $0.at > $1.at }.prefix(RequestList.most))
            }
        default: break
        }
    }
}

/** What this device knows the computer has of one profile, and how far it has read. */
struct KeptState: Codable, Equatable {
    struct Sent: Codable, Equatable {
        var at: Int
        /** Nil for one taken away. */
        var mark: String?
    }

    var computer: String?
    var cursor = ""
    var sent: [String: Sent] = [:]

    /** What the computer hasn't heard of yet, up to what it takes at once. */
    func changes(_ kept: Kept, now: Int) -> [SharedRecord] {
        let all = kept.records()
        var found: [SharedRecord] = []
        for (key, entry) in all {
            guard let last = sent[key] else {
                // Searches here from before join the others, in `follow`.
                found.append(SharedRecord(key: key, at: key == "searches" ? 1 : entry.at ?? now, value: entry.value))
                continue
            }
            // These say when they happened, so a record is new only when that is later.
            let timed = key.hasPrefix("place:") || key.hasPrefix("seen:")
            if timed, (entry.at ?? 0) <= last.at || entry.value.mark == last.mark { continue }
            if !timed, entry.value.mark == last.mark { continue }
            found.append(SharedRecord(key: key, at: timed ? entry.at ?? now : max(now, last.at + 1), value: entry.value))
        }
        for (key, last) in sent where last.mark != nil && all[key] == nil && !key.hasPrefix("place:") {
            // The oldest leave a full history by themselves. Only one that was cleared goes everywhere.
            if key.hasPrefix("seen:"), kept.library.history.count >= HISTORY_MAX { continue }
            found.append(SharedRecord(key: key, at: max(now, last.at + 1), value: nil))
        }
        return found
    }

    /** After the computer took `pushed` and answered with `given`. Something changed here meanwhile stays, and goes next. */
    mutating func follow(_ kept: inout Kept, pushed: [SharedRecord], given: [SharedRecord], cursor: String, now: Int) {
        let joining = sent["searches"] == nil
        for p in pushed { sent[p.key] = Sent(at: p.at, mark: p.value?.mark) }
        self.cursor = cursor
        let newer = Dictionary(uniqueKeysWithValues: changes(kept, now: now).map { ($0.key, $0.at) })
        let taken = given.filter { newer[$0.key] ?? 0 <= $0.at }
        for r in taken { kept.take(r, joining: joining) }
        let all = kept.records()
        for r in taken {
            // What was joined of the searches goes back as something new.
            let value = r.key == "searches" && joining ? r.value : all[r.key]?.value
            sent[r.key] = Sent(at: r.at, mark: value?.mark)
        }
    }
}

/** One profile's things on this device, and how they stay the same as the computer's. */
public final class KeptStore: @unchecked Sendable {
    /** All that is kept for a profile, in its folder. */
    static let files = ["library.json", "recent_searches.json", "requests.json", "account.json", "sync.json"]
    static let mostAtOnce = 500

    public let library: Library
    public let searches: RecentSearches
    public let requests: RequestList
    public let account: Account
    private let file: URL?
    private let state: Locked<KeptState>

    public init(dir: URL?) {
        library = Library(dir: dir)
        searches = RecentSearches(dir: dir)
        requests = RequestList(dir: dir)
        account = Account(dir: dir)
        file = dir?.appendingPathComponent("sync.json")
        let saved = file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(KeptState.self, from: $0) } ?? KeptState()
        // Without the file it says what of, nothing here was taken away: it has to come back.
        state = Locked(library.wasRead ? saved : KeptState())
    }

    /** Another computer knows nothing of these yet. Nil: none is connected, and what was asked of the last one is gone. */
    public func belong(to computer: String?) {
        requests.belong(to: computer)
        if state.current.computer != computer { state.withLock { $0 = KeptState(computer: computer) }; save() }
    }

    /** Goes up with each change to what is kept. */
    private var revision: Int { library.revision + searches.revision + requests.revision }

    private var kept: Kept {
        let list = requests.everything
        return Kept(library: library.everything, searches: searches.everything, asked: list.asked, news: list.news)
    }

    /** One round to the computer and back. Gives the profiles there are, and whether there is more to send. */
    func exchange(_ id: String, now: Int = wallMs(), with ask: (_ cursor: String, _ records: [SharedRecord]) async throws -> FolderServer.Shared) async throws -> (everyone: Everyone, more: Bool) {
        let all = state.current.changes(kept, now: now), pushed = Array(all.prefix(Self.mostAtOnce))
        let answer = try await ask(state.current.cursor, pushed)
        // One that was removed gives no cursor, and nothing to follow.
        guard !answer.cursor.isEmpty else { return (answer.everyone, false) }
        await take(answer, pushed)
        return (answer.everyone, all.count > pushed.count)
    }

    /** On the main thread, where the rest of the app changes these: nothing comes between reading them and putting them back. */
    @MainActor private func take(_ answer: FolderServer.Shared, _ pushed: [SharedRecord]) {
        let before = kept
        var after = before
        state.withLock { $0.follow(&after, pushed: pushed, given: answer.records, cursor: answer.cursor, now: wallMs()) }
        if after.library != before.library { library.take(after.library) }
        if after.searches != before.searches { searches.take(after.searches) }
        if after.asked != before.asked || after.news != before.news { requests.take(asked: after.asked, news: after.news) }
        // Last: a stop before it only sends some of it again, where one the other way round would take things away.
        library.flush()
        save()
    }

    /** Something was changed here that the computer hasn't heard of. */
    public var waiting: Bool {
        let now = revision
        if looked.current != now {
            guard state.current.changes(kept, now: wallMs()).isEmpty else { return true }
            looked.withLock { $0 = now }
        }
        return false
    }
    private let looked = Locked(-1)

    private func save() {
        guard let file, let data = try? JSONEncoder().encode(state.current) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

// Ported from android/app/src/main/java/com/brionmario/den/data/WatchState.kt at 5570daf.
import Foundation
import DenCore

/** One saved playback of a title: which episode (none for a movie) and how far it got. */
public struct TitleProgress: Sendable, Equatable {
    public let season: Int?
    public let episode: Int?
    public let positionMs: Int
    public let durationMs: Int?
    public let watched: Bool

    public init(season: Int?, episode: Int?, positionMs: Int, durationMs: Int?, watched: Bool) {
        self.season = season
        self.episode = episode
        self.positionMs = positionMs
        self.durationMs = durationMs
        self.watched = watched
    }

    public var unfinished: Bool { !watched && positionMs > 0 }

    /** How far in, 0...1, for an unfinished playback with a known length. */
    public var fraction: Double? {
        guard unfinished, let d = durationMs, d > 0 else { return nil }
        return min(1, max(0, Double(positionMs) / Double(d)))
    }

    public var leftMs: Int? {
        guard unfinished, let d = durationMs, d > 0 else { return nil }
        return max(0, d - positionMs)
    }

    /** "S1 E3", or nil for a movie. */
    public var episodeLabel: String? { DenServices.episodeLabel(season, episode) }
}

public func episodeLabel(_ season: Int?, _ episode: Int?) -> String? {
    guard let season, let episode else { return nil }
    return "S\(season) E\(episode)"
}

public extension LibraryData {
    private func playbacks(_ id: String) -> [(TitleProgress, Int)] {
        (byTitle[id] ?? []).map { kp in
            let k = parseProgressKey(kp.key)
            let p = kp.value
            return (TitleProgress(season: k.season, episode: k.episode, positionMs: p.positionMs, durationMs: p.durationMs, watched: p.watched), p.updatedAt)
        }
    }

    /** When a movie or episode of the title was last finished (played to the end or marked); nil if never. */
    func lastFinishedAt(_ id: String) -> Int? {
        (byTitle[id] ?? []).filter { $0.value.watched }.map(\.value.updatedAt).max()
    }

    /**
     * True for a playback that stopped partway and still resumes. One left before a later
     * episode was finished does not: that series carries on after the finished one instead.
     */
    func resumable(_ id: String, _ p: WatchProgress) -> Bool {
        !p.watched && p.positionMs > 0 && p.updatedAt > (lastFinishedAt(id) ?? Int.min)
    }

    /** The resumable playback of a title (any episode) touched last: where Continue watching resumes. */
    func resumePoint(_ id: String) -> TitleProgress? {
        let finishedAt = lastFinishedAt(id) ?? Int.min
        return lastBy(playbacks(id).filter { $0.0.unfinished && $0.1 > finishedAt })
    }

    /** The playback of a title touched last, finished or not; nil when it was never played. */
    func lastPlayed(_ id: String) -> TitleProgress? {
        lastBy(playbacks(id).filter { $0.0.unfinished || $0.0.watched })
    }

    /** Kotlin's maxByOrNull: the first of the latest. */
    private func lastBy(_ list: [(TitleProgress, Int)]) -> TitleProgress? {
        var best: (TitleProgress, Int)?
        for item in list where best == nil || item.1 > best!.1 { best = item }
        return best?.0
    }

    /** Titles with a resumable position, newest first, without the ones taken off the row. */
    func continueWatching() -> [TitleRef] {
        var latest: [String: Int] = [:]
        for (id, entries) in byTitle {
            if hiddenFromContinue.contains(id) { continue }
            let finishedAt = entries.filter { $0.value.watched }.map(\.value.updatedAt).max() ?? Int.min
            if let at = entries.filter({ !$0.value.watched && $0.value.positionMs > 0 && $0.value.updatedAt > finishedAt }).map(\.value.updatedAt).max() {
                latest[id] = at
            }
        }
        // Later entries win, so the first copy of a title in history counts most.
        var known: [String: TitleRef] = [:]
        for t in (history.map(\.title) + recent + titles.map(\.title)).reversed() { known[t.id] = t }
        return latest.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.compactMap { known[$0.key] }
    }

    /**
     * The history after a save from the player: the movie or episode moves to the
     * top with the time. A playback joins only once it has run a minute or
     * finished, so opening one by mistake leaves no entry.
     */
    func historyAfterPlaying(_ title: TitleRef, season: Int?, episode: Int?, positionMs: Int, watched: Bool, now: Int) -> [HistoryEntry] {
        let same = { (e: HistoryEntry) in e.title.id == title.id && e.season == season && e.episode == episode }
        if !history.contains(where: same) && !watched && positionMs < HISTORY_AFTER_MS { return history }
        return Array(([HistoryEntry(title: title, season: season, episode: episode, at: now)] + history.filter { !same($0) }).prefix(HISTORY_MAX))
    }

    /**
     * A first history from the progress saved before there was one: each movie or
     * episode played for a minute or to the end, newest first. Episodes only
     * marked watched (no position or length) and titles with no saved name are
     * left out.
     */
    func seededHistory() -> [HistoryEntry] {
        var known: [String: TitleRef] = [:]
        for t in (recent + titles.map(\.title)).reversed() { known[t.id] = t }
        let entries = progress.compactMap { key, p -> HistoryEntry? in
            let played = p.positionMs >= HISTORY_AFTER_MS || (p.watched && p.durationMs != nil)
            guard played else { return nil }
            let k = parseProgressKey(key)
            guard let title = known[k.id] else { return nil }
            return HistoryEntry(title: title, season: k.season, episode: k.episode, at: p.updatedAt)
        }
        return Array(entries.sorted { $0.at > $1.at }.prefix(HISTORY_MAX))
    }

    /** Where a history entry stands now: "Watched", or the time left. */
    func historyStatus(_ e: HistoryEntry) -> String? {
        guard let p = entry(e.title.id, season: e.season, episode: e.episode) else { return nil }
        if p.watched { return "Watched" }
        guard let d = p.durationMs, d > 0 else { return nil }
        return timeLeft(max(0, d - p.positionMs))
    }
}

public let HISTORY_AFTER_MS = 60_000
public let HISTORY_MAX = 300

/** A day heading for the history: "Today", "Yesterday", "Wednesday 3 December", or with the year when it isn't this one. */
public func historyDay(_ at: Int, now: Int, zone: TimeZone = .current) -> String {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = zone
    let a = Date(timeIntervalSince1970: Double(at) / 1000)
    let n = Date(timeIntervalSince1970: Double(now) / 1000)
    if cal.isDate(a, inSameDayAs: n) { return "Today" }
    if let y = cal.date(byAdding: .day, value: -1, to: n), cal.isDate(a, inSameDayAs: y) { return "Yesterday" }
    let sameYear = cal.component(.year, from: a) == cal.component(.year, from: n)
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_GB")
    f.timeZone = zone
    f.dateFormat = sameYear ? "EEEE d MMMM" : "d MMMM yyyy"
    return f.string(from: a)
}

/** The time of day in the device's own style: "21:40" or "9:40 PM". */
public func historyTime(_ at: Int, zone: TimeZone = .current, locale: Locale = .current) -> String {
    let f = DateFormatter()
    f.locale = locale
    f.timeZone = zone
    f.dateStyle = .none
    f.timeStyle = .short
    return f.string(from: Date(timeIntervalSince1970: Double(at) / 1000))
}

/** "19 min left", "1 h 48 min left", "Under a minute left". */
public func timeLeft(_ ms: Int) -> String {
    let minutes = (ms + 59_999) / 60_000
    if ms < 60_000 { return "Under a minute left" }
    let h = minutes / 60
    let m = minutes % 60
    if h == 0 { return "\(m) min left" }
    if m == 0 { return "\(h) h left" }
    return "\(h) h \(m) min left"
}

/** Whether an episode's release date (date first, as the catalog gives it) falls within the [days] days up to [nowMs]. */
public func releasedRecently(_ released: String?, nowMs: Int, days: Int = 14) -> Bool {
    guard let released, released.count >= 10 else { return false }
    let date = String(released.prefix(10))
    guard date.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil else { return false }
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone(identifier: "UTC")
    f.dateFormat = "yyyy-MM-dd"
    let today = f.string(from: Date(timeIntervalSince1970: Double(nowMs) / 1000))
    let from = f.string(from: Date(timeIntervalSince1970: Double(nowMs - days * 86_400_000) / 1000))
    return date >= from && date <= today
}

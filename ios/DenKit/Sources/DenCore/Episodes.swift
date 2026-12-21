// Ported from android/.../core/Episodes.kt at 5570daf.
// Ported from Kinema (Apache-2.0); see NOTICE.

import Foundation

/// Regular episodes either side of `current` (specials have none).
///
/// A season holds episodes `1...count`, so the episode after a season's last is
/// the first of the next regular season with episodes, matching [nextUp]. Order
/// is by (season, episode) and does not depend on the order of [seasons] or on
/// duplicates; [current] need not be one of the episodes. Takes the closest
/// episode each season offers instead of listing every episode.
public func neighbours(_ seasons: [SeasonCount], _ current: Episode) -> Neighbours {
    if current.season == 0 { return Neighbours(previous: nil, next: nil) }
    var previous: Episode?
    var next: Episode?
    for s in seasons {
        let season = s.season
        let count = s.episodes
        if season == 0 || count == 0 { continue }
        var before: Episode?
        if season < current.season {
            before = Episode(season: season, episode: count)
        } else if season == current.season && current.episode > 1 {
            before = Episode(season: season, episode: min(count, current.episode - 1))
        }
        var after: Episode?
        if season > current.season {
            after = Episode(season: season, episode: 1)
        } else if season == current.season && current.episode < count {
            after = Episode(season: season, episode: current.episode + 1)
        }
        if let b = before, previous.map({ b > $0 }) ?? true { previous = b }
        if let a = after, next.map({ a < $0 }) ?? true { next = a }
    }
    return Neighbours(previous: previous, next: next)
}

/// Neighbours of [current] among known episodes (upstream `neighbours`).
/// Specials neither are neighbours nor have them. Order is by (season, episode)
/// and does not depend on input order or duplicates.
func neighboursAmong(_ episodes: [Episode], _ current: Episode) -> Neighbours {
    if current.season == 0 { return Neighbours(previous: nil, next: nil) }
    let regular = episodes.filter { $0.season > 0 }
    return Neighbours(
        previous: regular.filter { $0 < current }.max(),
        next: regular.filter { $0 > current }.min()
    )
}

/// The episode to offer on a series page: the latest unfinished one if any,
/// otherwise the first unwatched after the latest watched one.
public func continueEpisode(_ marks: [Mark], _ checkpoints: [Checkpoint], _ seasons: [SeasonCount]) -> Episode? {
    latestResume(checkpoints) ?? nextUp(marks, seasons)
}

/// Season to open: an explicit choice, else the continue season, else the first.
/// A season is available only when it has episodes. Without a usable choice or
/// continue season it is the first regular season, else the first season at all
/// (specials only).
public func defaultSeason(_ chosen: Int?, _ continueAt: Episode?, _ seasons: [SeasonCount]) -> Int? {
    func available(_ n: Int) -> Bool { seasons.contains { $0.season == n && $0.episodes > 0 } }
    if let c = chosen, available(c) { return c }
    if let c = continueAt?.season, available(c) { return c }
    return seasons.filter { $0.season > 0 && $0.episodes > 0 }.map(\.season).min()
        ?? seasons.filter { $0.episodes > 0 }.map(\.season).min()
}

/// True at 90% of a known duration.
public func qualifiesWatched(_ positionMs: Int, _ durationMs: Int?) -> Bool {
    PlaybackObservation.of(positionMs, durationMs)?.qualifiesWatched(false) ?? false
}

/// True at 80% of a known duration: time to resolve the next episode.
public func prefetchDue(_ positionMs: Int, _ durationMs: Int?) -> Bool {
    PlaybackObservation.of(positionMs, durationMs).map { prefetchDue($0) } ?? false
}

/// Percent of a known duration after which the next episode may be resolved ahead of time.
let PREFETCH_PERCENT = 80

/// At or past [PREFETCH_PERCENT] of a known duration; an unknown one never triggers it.
func prefetchDue(_ observation: PlaybackObservation) -> Bool {
    guard let duration = observation.durationMs else { return false }
    return wideAtLeast(observation.positionMs, 100, duration, PREFETCH_PERCENT)
}

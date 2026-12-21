// Ported from android/.../core/Progress.kt at 5570daf.
// Ported from Kinema (Apache-2.0); see NOTICE.

import Foundation

// Watched-progress rules for series (upstream `watch_progress`). Inputs are only
// what the caller actually knows: an episode whose state is unknown must be
// left out of the marks, never reported as unwatched.

/// The first unwatched regular episode after the latest watched one, ordered by
/// (season, episode). Specials (season 0) are ignored. When the latest watched
/// episode is the last of its season, next-up is the next regular season's first
/// episode. Nil when nothing is tracked as watched, or when everything is
/// watched (the latest watched episode ends the final season).
func nextUp(_ marks: [Mark], _ seasons: [SeasonCount]) -> Episode? {
    // A later mark for the same episode replaces an earlier one, as in a BTreeMap.
    var states = [Episode: Bool]()
    for m in marks where m.season > 0 { states[Episode(season: m.season, episode: m.episode)] = m.watched }
    let ordered = states.keys.sorted()
    guard let latest = ordered.last(where: { states[$0] == true }) else { return nil }
    if let knownAfter = ordered.first(where: { $0 > latest && states[$0] == false }) { return knownAfter }
    // The first entry for a season counts; a missing season has no episodes.
    let count = seasons.first(where: { $0.season == latest.season })?.episodes ?? 0
    if latest.episode < count || count == 0 {
        // More episodes follow in this season but their state is not known.
        return nil
    }
    return seasons
        .filter { $0.season > latest.season && $0.episodes > 0 }
        .map(\.season)
        .min()
        .map { Episode(season: $0, episode: 1) }
}

/// The most recently resumed incomplete regular episode, preferred over
/// [nextUp]. Callers supply only known-unwatched, positive-position checkpoints.
/// Specials never displace next-up. Timestamp ties prefer later coordinates,
/// independent of input order. Nil means fall back to [nextUp].
func latestResume(_ checkpoints: [Checkpoint]) -> Episode? {
    checkpoints
        .filter { $0.season > 0 }
        .max { ($0.updatedAt, $0.season, $0.episode) < ($1.updatedAt, $1.season, $1.episode) }
        .map { Episode(season: $0.season, episode: $0.episode) }
}

/// A confirmed observation in integer milliseconds: a position of at least zero
/// and a positive duration, or none when the duration is unknown.
struct PlaybackObservation: Sendable, Hashable {
    let positionMs: Int
    let durationMs: Int?

    private init(positionMs: Int, durationMs: Int?) {
        self.positionMs = positionMs
        self.durationMs = durationMs
    }

    /// At or past 90% of a known duration, unless [suppressed].
    func qualifiesWatched(_ suppressed: Bool) -> Bool {
        guard let duration = durationMs else { return false }
        return !suppressed && wideAtLeast(positionMs, 10, duration, 9)
    }

    /// Nil for a negative position or a duration that is not positive.
    static func of(_ positionMs: Int, _ durationMs: Int?) -> PlaybackObservation? {
        if positionMs >= 0 && (durationMs.map { $0 > 0 } ?? true) {
            return PlaybackObservation(positionMs: positionMs, durationMs: durationMs)
        }
        return nil
    }
}

/// `a * m >= b * n` for non-negative `a` and `b`, without overflow (upstream uses i128).
func wideAtLeast(_ a: Int, _ m: Int, _ b: Int, _ n: Int) -> Bool {
    let left = a.multipliedFullWidth(by: m)
    let right = b.multipliedFullWidth(by: n)
    return left.high != right.high ? left.high > right.high : left.low >= right.low
}

import DenCore
import DenServices

/// Where a series continues, from the shared rules: the latest resumable episode, else the next unwatched. Nil for a movie.
func continuePoint(_ d: TitleDetail, _ library: LibraryData) -> Episode? {
    let title = d.ref
    let counts = d.seasons.map { SeasonCount(season: $0, episodes: d.episodesIn($0).count) }
    guard title.kind == .series, !counts.isEmpty else { return nil }
    // Every known episode, so the one after the latest watched counts as unwatched, not unknown.
    let marks = d.episodes.map { e in
        Mark(season: e.season, episode: e.episode, watched: library.entry(title.id, season: e.season, episode: e.episode)?.watched == true)
    }
    // Only episodes that still resume: one paused before a later episode was finished is left behind.
    let checkpoints = d.episodes.compactMap { e -> Checkpoint? in
        guard let p = library.entry(title.id, season: e.season, episode: e.episode), library.resumable(title.id, p) else { return nil }
        return Checkpoint(season: e.season, episode: e.episode, updatedAt: p.updatedAt)
    }
    guard let point = continueEpisode(marks, checkpoints, counts) else { return nil }
    // The shared rules count episodes as 1..N per season. When a season is numbered otherwise
    // (absolute numbering, gaps), continue from the real list after the latest watched episode.
    if d.episodes.contains(where: { $0.season == point.season && $0.episode == point.episode }) { return point }
    func watched(_ e: EpisodeInfo) -> Bool { library.entry(title.id, season: e.season, episode: e.episode)?.watched == true }
    let regular = d.episodes.filter { $0.season > 0 }.sorted { ($0.season, $0.episode) < ($1.season, $1.episode) }
    let last = regular.last(where: watched)
    guard let next = last == nil ? regular.first : d.episodeAfter(last!.season, last!.episode) else { return nil }
    return Episode(season: next.season, episode: next.episode)
}

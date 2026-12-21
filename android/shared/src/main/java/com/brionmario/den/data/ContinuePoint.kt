package com.brionmario.den.data

import com.brionmario.den.core.Checkpoint
import com.brionmario.den.core.Episode
import com.brionmario.den.core.Mark
import com.brionmario.den.core.SeasonCount
import com.brionmario.den.core.continueEpisode
import com.brionmario.den.model.EpisodeInfo
import com.brionmario.den.model.Kind
import com.brionmario.den.model.TitleDetail

/** Where a series continues, from the shared rules: the latest resumable episode, else the next unwatched. Null for a movie. */
fun continuePoint(d: TitleDetail, library: LibraryData): Episode? {
    val title = d.ref
    val counts = d.seasons.map { s -> SeasonCount(s.toUInt(), d.episodesIn(s).size.toUInt()) }
    if (title.kind != Kind.Series || counts.isEmpty()) return null
    // Every known episode, so the one after the latest watched counts as unwatched, not unknown.
    val marks = d.episodes.map { e ->
        Mark(e.season.toUInt(), e.episode.toUInt(), library.entry(title.id, e.season, e.episode)?.watched == true)
    }
    // Only episodes that still resume: one paused before a later episode was finished is left behind.
    val checkpoints = d.episodes.mapNotNull { e ->
        library.entry(title.id, e.season, e.episode)
            ?.takeIf { library.resumable(title.id, it) }
            ?.let { Checkpoint(e.season.toUInt(), e.episode.toUInt(), it.updatedAt) }
    }
    val point = continueEpisode(marks, checkpoints, counts) ?: return null
    // The shared rules count episodes as 1..N per season. When a season is numbered otherwise
    // (absolute numbering, gaps), it can name one that doesn't exist: continue from the
    // real list instead, after the latest watched episode.
    if (d.episodes.any { it.season == point.season.toInt() && it.episode == point.episode.toInt() }) return point
    fun watched(e: EpisodeInfo) = library.entry(title.id, e.season, e.episode)?.watched == true
    val regular = d.episodes.filter { it.season > 0 }.sortedWith(compareBy({ it.season }, { it.episode }))
    val last = regular.lastOrNull(::watched)
    val next = (if (last == null) regular.firstOrNull() else d.episodeAfter(last.season, last.episode)) ?: return null
    return Episode(next.season.toUInt(), next.episode.toUInt())
}

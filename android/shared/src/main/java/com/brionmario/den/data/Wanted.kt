package com.brionmario.den.data

import com.brionmario.den.model.EpisodeInfo
import com.brionmario.den.model.PlayTarget
import com.brionmario.den.model.TitleRef

// How much of a show is asked for: all of it, a season or an episode.
// web/lib/wanted.ts and Wanted.swift have the same rules: change the three together.

/** Neither for a movie or a whole show, and only a season for all of that season. */
data class Part(val season: Int? = null, val episode: Int? = null) {
    /** What the computer's request list calls it: "tt1", "tt1:4" or "tt1:4:2". */
    fun key(id: String): String = listOfNotNull(id, season, episode).joinToString(":")

    /** "Season 4, episode 1"; null for a movie or a whole show. */
    val words: String? get() {
        val of = if (season == 0) "Specials" else "Season ${season ?: return null}"
        return if (episode == null) of else "$of, episode $episode"
    }

    /** "From: Season 4, episode 1", or only the title. */
    fun named(title: String): String = words?.let { "$title: $it" } ?: title

    /** Whether [part] is all or some of what this asks for. */
    fun covers(part: Part): Boolean = season == null || (season == part.season && (episode == null || episode == part.episode))

    /** The choices for a show, the smallest first. Without an episode in mind it is the first one. */
    val choices: List<Part> get() = (season ?: 1).let { listOf(Part(it, episode ?: 1), Part(it), Part()) }

    /** What a choice is called in the popup. */
    val choiceName: String get() = when {
        season == null -> "The full show"
        episode != null -> "One episode"
        season == 0 -> "All the specials"
        else -> "The whole season"
    }

    /** Episodes of it that the folder has, each once. */
    fun countIn(title: FolderTitle?): Int = title?.items.orEmpty().map { Part(it.season, it.episode) }.filter(::covers).distinct().size
}

/** A title, or a part of a show. */
data class Wanted(val ref: TitleRef, val part: Part = Part()) {
    val key: String get() = part.key(ref.id)
    val name: String get() = part.named(ref.name)
}

/** The folder has other episodes of this show but not this one, so its card is dimmed. */
fun isMissing(folder: FolderLibrary, title: TitleRef, e: EpisodeInfo): Boolean =
    folder.asksInstead && folder.title(title.id) != null && folder.file(PlayTarget(title, e.season, e.episode)) == null

/** What the card of an episode that isn't in the folder says: how it is coming along, else that it isn't there. Null when there is nothing to say. */
fun missingWords(folder: FolderLibrary, requests: RequestList.State, title: TitleRef, e: EpisodeInfo): String? {
    if (!folder.asksInstead || folder.file(PlayTarget(title, e.season, e.episode)) != null) return null
    return requests.coming(title, Part(e.season, e.episode))?.let { requests.stage(it.key).line(", ") } ?: "Not in your folder".takeIf { folder.title(title.id) != null }
}

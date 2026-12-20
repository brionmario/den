package com.yeshandev.kinematv.model

import java.text.Normalizer
import kotlin.math.abs

/**
 * The movie or episode a path in the viewer's folder names: "Dune (2021)/Dune.mkv",
 * "Show/Season 1/Show S01E02.mkv". The same rules as FolderName.swift on iOS.
 */
data class FolderName(
    val title: String,
    val year: Int? = null,
    val season: Int? = null,
    val episode: Int? = null,
    /** An IMDb ID written in the path ("Film {imdb-tt0111161}.mkv"): it settles which title it is. */
    val imdbId: String? = null,
) {
    val kind: Kind get() = if (season != null && episode != null) Kind.Series else Kind.Movie

    companion object {
        private val IMDB = Regex("""\b(tt\d{7,})\b""")
        private val SEASON_FOLDER = Regex("""(?i)^(?:season|series|s)[ ._\-]*(\d{1,2})$|^specials$""")
        private val EPISODES = listOf(
            Regex("""(?i)(?:^|[ ._\-\[(])S(\d{1,2})[ ._\-]?E(\d{1,3})(?!\d)"""),
            Regex("""(?i)(?:^|[ ._\-\[(])(\d{1,2})x(\d{2,3})(?!\d)"""),
        )
        private val EPISODE_IN_SEASON = Regex("""(?i)^(?:episode|ep|e)?[ ._\-]*(\d{1,3})(?:[ ._\-]|$)""")
        private val IMDB_TAG = Regex("""(?i)[\[\{(]?(?:imdb(?:id)?[-=:])?tt\d{7,}[\]\})]?""")
        private val YEARS = listOf(
            Regex("""[(\[]((?:19|20)\d{2})[)\]]"""),
            Regex("""(?<=[ ._\-])((?:19|20)\d{2})(?=[ ._\-]|$)(?!.*[ ._\-](?:19|20)\d{2}(?:[ ._\-]|$))"""),
        )
        private val TAGS = Regex(
            """(?i)[ ._\-\[(](?:2160p|1080[pi]|720p|576p|480p|4k|uhd|hdr(?:10)?|blu-?ray|b[dr]rip|web-?dl|web-?rip|hdtv|dvd-?rip|dvd|remux|x26[45]|h[ .]?26[45]|hevc|extended|unrated|remastered)(?=[ ._\-\])]|$)""",
        )

        fun parse(path: String): FolderName {
            val folders = path.split('/').filter { it.isNotEmpty() }.toMutableList()
            val file = folders.removeLastOrNull() ?: path
            val stem = file.substringBeforeLast('.', file).ifEmpty { file }
            val imdb = (listOf(stem) + folders.reversed()).firstNotNullOfOrNull { IMDB.find(it)?.groupValues?.get(1) }

            // The nearest folder that names something: not "Season 1" or "Specials".
            val named = folders.lastOrNull { !SEASON_FOLDER.containsMatchIn(it) }
            fun show(before: String): Pair<String, Int?> =
                titled(before).takeIf { it.first.isNotEmpty() } ?: named?.let(::titled) ?: ("" to null)

            // "Show S01E02", "Show.1x02".
            for (pattern in EPISODES) {
                val m = pattern.find(stem) ?: continue
                val (title, year) = show(stem.substring(0, m.range.first))
                return FolderName(title.ifEmpty { clean(stem) }, year, m.groupValues[1].toInt(), m.groupValues[2].toInt(), imdb)
            }
            // "Show/Season 1/02 - Name", "Show/Season 1/Episode 2".
            val season = folders.lastOrNull()?.let(SEASON_FOLDER::find)
            val episode = EPISODE_IN_SEASON.find(stem)
            if (season != null && named != null && episode != null) {
                val (title, year) = titled(named)
                return FolderName(title, year, season.groupValues[1].toIntOrNull() ?: 0, episode.groupValues[1].toInt(), imdb)
            }
            val own = titled(stem)
            // A folder with a year says more than a file without one: "Heat (1995)/heat-disc1.mkv".
            if (own.second == null) folders.lastOrNull()?.let(::titled)?.let { (title, year) ->
                if (year != null && title.isNotEmpty()) return FolderName(title, year, imdbId = imdb)
            }
            return FolderName(own.first.ifEmpty { clean(stem) }, own.second, imdbId = imdb)
        }

        /** The name and year before any release words: "Blade.Runner.2049.2017.1080p" is Blade Runner 2049, 2017. */
        private fun titled(text: String): Pair<String, Int?> {
            val name = text.replace(IMDB_TAG, " ")
            // A year in brackets is always the year; else the last one that has a name before it.
            for (pattern in YEARS) {
                val m = pattern.find(name) ?: continue
                val before = clean(name.substring(0, m.range.first))
                if (before.isNotEmpty()) return before to m.groupValues[1].toInt()
            }
            return clean(TAGS.find(name)?.let { name.substring(0, it.range.first) } ?: name) to null
        }

        private fun clean(text: String): String {
            // Dots and underscores stand for spaces in a name that has none of its own.
            val spaced = if (' ' in text.trim()) text else text.replace('.', ' ')
            return spaced.replace('_', ' ')
                .replace(Regex("""^\s*\[[^\]]*\]"""), "")
                .replace(Regex("""\s+"""), " ")
                .trim { it in " -–([{" }
        }

        /** Two names for the same title: case, accents, punctuation and "&" or "and" don't count. */
        fun key(name: String): String =
            Normalizer.normalize(name.replace("&", " and "), Normalizer.Form.NFKD)
                .replace(Regex("""\p{M}+"""), "").replace(Regex("['’`]"), "")
                .lowercase(java.util.Locale.ROOT)
                .split(Regex("""[^\p{L}\p{N}]+""")).filter { it.isNotEmpty() }.joinToString(" ")

        /**
         * The one title these names can be, or null. Never a guess: the name must be the
         * same, the year within one of the file's, and with no year there must be only one.
         */
        fun pick(name: FolderName, found: List<TitleRef>): TitleRef? {
            val wanted = key(name.title).ifEmpty { return null }
            val same = found.filter { it.kind == name.kind && key(it.name) == wanted }
            val year = name.year ?: return same.singleOrNull()
            fun off(t: TitleRef) = t.year?.take(4)?.toIntOrNull()?.let { abs(it - year) } ?: Int.MAX_VALUE
            val exact = same.filter { off(it) == 0 }
            if (exact.isNotEmpty()) return exact.singleOrNull()
            return same.filter { off(it) <= 1 }.singleOrNull()
        }
    }
}

package com.brionmario.den.providers

import com.brionmario.den.data.Http
import com.brionmario.den.data.ProviderException
import com.brionmario.den.data.get
import com.brionmario.den.data.long
import com.brionmario.den.model.Segment
import com.brionmario.den.model.SegmentKind
import com.brionmario.den.model.TitleRef
import kotlinx.serialization.json.JsonElement
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.Request
import java.util.concurrent.TimeUnit

/**
 * Intro, recap and end-credit times from IntroDB (introdb.app), a shared list
 * kept by viewers. Reading needs no account or key. Each episode is asked for
 * once per app run; answers, empty ones included, are kept in memory. A failed
 * request is not an answer: it is asked again the next time.
 */
class IntroDb(private val base: HttpUrl = "https://api.introdb.app/".toHttpUrl()) {
    /** Small answers: a slow service must never hold up the player. */
    private val client by lazy {
        Http.client.newBuilder()
            .connectTimeout(3, TimeUnit.SECONDS)
            .callTimeout(4, TimeUnit.SECONDS)
            .build()
    }

    private val cache = object : LinkedHashMap<String, List<Segment>>(16, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, List<Segment>>) = size > 64
    }

    /** The skip times for a film or an episode, or none when it has no IMDb ID or nobody timed it. */
    suspend fun segments(title: TitleRef, season: Int?, episode: Int?): List<Segment> {
        val imdb = title.imdbId ?: return emptyList()
        val movie = season == null || episode == null
        val key = if (movie) imdb else "$imdb:$season:$episode"
        synchronized(cache) { cache[key] }?.let { return it }
        val url = base.newBuilder().addPathSegment("segments").addQueryParameter("imdb_id", imdb).apply {
            if (movie) {
                addQueryParameter("is_movie", "true")
            } else {
                addQueryParameter("season", season.toString())
                addQueryParameter("episode", episode.toString())
            }
        }.build()
        val found = try {
            parse(Http.getJson(Request.Builder().url(url).build(), SERVICE, maxBytes = 64 * 1024, using = client))
        } catch (e: ProviderException.NotFound) {
            // Nobody has added this title yet.
            emptyList()
        } catch (e: ProviderException.Service) {
            // The service is in trouble: no times for now, and it is asked again next time.
            return emptyList()
        }
        synchronized(cache) { cache[key] = found }
        return found
    }

    companion object {
        private const val SERVICE = "IntroDB"

        fun parse(body: JsonElement): List<Segment> = listOfNotNull(
            segment(body["intro"], SegmentKind.Intro),
            segment(body["recap"], SegmentKind.Recap),
            segment(body["outro"], SegmentKind.Credits),
        )

        private fun segment(value: JsonElement?, kind: SegmentKind): Segment? {
            val start = value["start_ms"].long() ?: return null
            val end = value["end_ms"].long() ?: return null
            return if (start in 0 until end) Segment(kind, start, end) else null
        }
    }
}

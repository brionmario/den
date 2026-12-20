package com.yeshandev.kinematv.providers

import com.yeshandev.kinematv.data.ProviderException
import com.yeshandev.kinematv.data.Via
import com.yeshandev.kinematv.model.Category
import com.yeshandev.kinematv.model.Genre
import com.yeshandev.kinematv.model.Kind
import com.yeshandev.kinematv.model.Listing
import com.yeshandev.kinematv.model.Region
import com.yeshandev.kinematv.model.Sort
import kotlinx.coroutines.runBlocking
import mockwebserver3.MockResponse
import mockwebserver3.MockWebServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Test

class TmdbBrowseTest {
    private lateinit var server: MockWebServer

    @Before fun start() {
        server = MockWebServer()
        server.start()
    }

    @After fun stop() = server.close()

    private fun reply(body: String) = server.enqueue(MockResponse.Builder().code(200).body(body).build())

    private val page = """{"page":2,"total_pages":3,"results":[{"id":1,"name":"One","first_air_date":"2020-01-01","poster_path":"/a.jpg"}]}"""

    @Test
    fun aKeyTmdbTurnsDownLeavesItsRowsOutUntilTheComputerIsAskedAgain() = runBlocking {
        var has = true
        val tmdb = Tmdb({ if (has) Via(server.url("/"), "pass") else null })
        assertTrue(tmdb.active && tmdb.offers(Listing.Trending))
        server.enqueue(MockResponse.Builder().code(401).body("""{"success":false,"status_code":7}""").build())
        try {
            tmdb.popular(Kind.Movie, 1)
            fail("expected CredentialRejected")
        } catch (_: ProviderException.CredentialRejected) {
        }
        assertFalse(tmdb.active || tmdb.offers(Listing.Trending))
        assertEquals(KeyState.Refused, tmdb.state.value)
        tmdb.retry()
        assertTrue(tmdb.active)
        has = false
        tmdb.retry()
        assertEquals(KeyState.None, tmdb.state.value)
    }

    @Test
    fun aGenrePageAsksDiscoverWithItsGenreOrderAndPage() = runBlocking {
        val tmdb = Tmdb({ Via(server.url("/"), "token") })
        reply(page)
        val result = tmdb.browse(Category.OfGenre(Genre.Crime), Kind.Series, Sort.TopRated, 2)
        assertEquals(listOf("tmdb:tv:1"), result.items.map { it.id })
        assertTrue(result.more)
        val url = server.takeRequest().url
        assertEquals("/discover/tv", url.encodedPath)
        assertEquals("80", url.queryParameter("with_genres"))
        assertEquals("vote_average.desc", url.queryParameter("sort_by"))
        assertEquals("200", url.queryParameter("vote_count.gte"))
        assertEquals("2", url.queryParameter("page"))
    }

    @Test
    fun regionsFilterByLanguageOrCountryAndNewestIsOutAlready() = runBlocking {
        val tmdb = Tmdb({ Via(server.url("/"), "token") })
        reply("""{"total_pages":1,"results":[]}""")
        val last = tmdb.browse(Category.OfRegion(Region.Indian), Kind.Movie, Sort.Newest, 1)
        assertFalse(last.more)
        val indian = server.takeRequest().url
        assertEquals("IN", indian.queryParameter("with_origin_country"))
        assertEquals("primary_release_date.desc", indian.queryParameter("sort_by"))
        assertTrue(indian.queryParameter("primary_release_date.lte")!!.matches(Regex("\\d{4}-\\d{2}-\\d{2}")))

        reply("""{"total_pages":1,"results":[]}""")
        tmdb.browse(Category.OfRegion(Region.Anime), Kind.Series, Sort.Popular, 1)
        val anime = server.takeRequest().url
        assertEquals("ja", anime.queryParameter("with_original_language"))
        assertEquals("16", anime.queryParameter("with_genres"))
    }

    @Test
    fun whatItCanListDependsOnTheGenreAndTheToken() {
        val tmdb = Tmdb({ Via(server.url("/"), "token") })
        assertEquals(Sort.entries, tmdb.sorts(Category.OfGenre(Genre.Thriller), Kind.Movie))
        // TMDB has no Thriller genre for TV.
        assertTrue(tmdb.sorts(Category.OfGenre(Genre.Thriller), Kind.Series).isEmpty())
        assertEquals(listOf(Sort.Popular), tmdb.sorts(Category.Person(1, "Someone"), Kind.Movie))
        assertTrue(Tmdb({ null }).sorts(Category.OfGenre(Genre.Crime), Kind.Movie).isEmpty())
    }

    @Test
    fun aPersonsShowsPutRealRolesFirstAndLeaveOutTalkShowsAndPlayingThemselves() = runBlocking {
        val tmdb = Tmdb({ Via(server.url("/"), "token") })
        reply(
            """{"cast":[
              {"id":1,"media_type":"tv","name":"Guest Spot","episode_count":1,"popularity":900,"poster_path":"/1.jpg"},
              {"id":2,"media_type":"tv","name":"Main Role","episode_count":8,"popularity":50,"poster_path":"/2.jpg"},
              {"id":3,"media_type":"tv","name":"Late Show","episode_count":4,"popularity":500,"genre_ids":[10767]},
              {"id":4,"media_type":"tv","name":"Awards","episode_count":3,"popularity":400,"character":"Self - Presenter"},
              {"id":5,"media_type":"movie","title":"A Film","order":0,"popularity":100}
            ],"crew":[]}""",
        )
        val shows = tmdb.browse(Category.Person(9, "Someone"), Kind.Series, Sort.Popular, 1)
        assertEquals(listOf("Main Role", "Guest Spot"), shows.items.map { it.name })
        assertFalse(shows.more)
        assertEquals("/person/9/combined_credits", server.takeRequest().url.encodedPath)
    }
}

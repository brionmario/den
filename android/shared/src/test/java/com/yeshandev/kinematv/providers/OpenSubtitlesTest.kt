package com.yeshandev.kinematv.providers

import com.yeshandev.kinematv.data.ProviderException
import com.yeshandev.kinematv.data.Via
import com.yeshandev.kinematv.data.json
import kotlinx.coroutines.runBlocking
import mockwebserver3.MockResponse
import mockwebserver3.MockWebServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Test

class OpenSubtitlesQueryTest {
    @Test
    fun episodeQueryIsCanonical() {
        val q = SubtitleQuery(imdb = 903747u, season = 1u, episode = 2u, languages = listOf("PT-BR", "en", "en", "x!"), movieHash = 0xabcu)
        assertEquals(
            "episode_number=2&languages=en,pt-br&moviehash=0000000000000abc&parent_imdb_id=903747&season_number=1",
            OpenSubtitles.canonicalQuery(q),
        )
    }

    @Test
    fun textQueryIsLowercasedAndEncoded() {
        val q = SubtitleQuery(imdb = null, text = "  The   Matrix: Reloaded ", languages = listOf("en"))
        assertEquals("languages=en&query=the+matrix%3A+reloaded", OpenSubtitles.canonicalQuery(q))
    }

    @Test
    fun emptyQueryIsRefused() {
        try {
            OpenSubtitles.canonicalQuery(SubtitleQuery(imdb = null))
            fail()
        } catch (e: ProviderException.Service) {
        }
    }

    @Test
    fun parsesEveryFileAndSkipsBadItems() {
        val body = json.parseToJsonElement(
            """
            {"data":[
              {"attributes":{"language":"EN","release":"Show.S01E02.1080p","download_count":12,
                "hearing_impaired":true,"moviehash_match":true,
                "files":[{"file_id":7,"file_name":"Show.S01E02.srt"},{"file_id":8},{"file_name":"no-id.srt"}]}},
              {"attributes":{"files":[{"file_id":9}]}},
              {"nothing":true}]}
            """,
        )
        val r = OpenSubtitles.parseResults(body)
        assertEquals(listOf(7uL, 8uL), r.map { it.fileId })
        assertEquals("en", r[0].language)
        assertEquals("srt", r[0].format)
        assertTrue(r[0].hearingImpaired && r[0].moviehashMatch)
        assertNull(r[1].fileName)
    }

}

class OpenSubtitlesFlowTest {
    private lateinit var server: MockWebServer

    @Before
    fun start() {
        server = MockWebServer()
        server.start()
    }

    @After
    fun stop() = server.close()

    private fun reply(code: Int, body: String = "") = server.enqueue(MockResponse.Builder().code(code).body(body).build())

    private fun client() = OpenSubtitles(
        via = { Via(server.url("/via/opensubtitles/"), "pass") },
        linkHost = server.hostName,
        linkHttps = false,
        spacingMs = 0,
        userAgent = "KinemaTV v2.0.0",
    )

    @Test
    fun searchesAndDownloadsThroughTheComputer() = runBlocking {
        val os = client()
        reply(200, """{"data":[{"attributes":{"language":"en","files":[{"file_id":5,"file_name":"a.srt"}]}}]}""")
        reply(200, """{"link":"${server.url("/file/a.srt")}","file_name":"a.srt","remaining":18}""")
        reply(200, "1\n00:00:01,000 --> 00:00:02,000\nHi\n")
        assertEquals(1, os.search(SubtitleQuery(imdb = 1u, languages = listOf("en"))).size)
        val file = os.download(5u)
        assertEquals(18, file.remaining)
        assertTrue(String(file.bytes).contains("Hi"))

        val search = server.takeRequest()
        assertEquals("/via/opensubtitles/subtitles", search.url.encodedPath)
        assertEquals("imdb_id=1&languages=en", search.url.encodedQuery)
        assertEquals("Bearer pass", search.headers["Authorization"])
        assertTrue(search.headers["User-Agent"]!!.startsWith("KinemaTV v"))
        assertEquals("/via/opensubtitles/download", server.takeRequest().url.encodedPath)
        // The file host gets no pass.
        assertNull(server.takeRequest().headers["Authorization"])
    }

    @Test
    fun saysWhyItCannot() = runBlocking {
        suspend fun words(): String = try { client().download(1u); fail(); "" } catch (e: ProviderException) { e.message!! }
        reply(406, """{"reset_time_utc":"2026-12-04T00:00:00Z"}""")
        assertTrue(words().contains("2026-12-04"))
        // The computer's own words come through; the same code from the service doesn't.
        reply(502, """{"error":"OpenSubtitles refused the user name or password.","from":"den"}""")
        assertEquals("OpenSubtitles refused the user name or password.", words())
        reply(502, """{"error":"upstream"}""")
        assertTrue(words().contains("error 502"))
        reply(401)
        assertTrue(words().contains("admin page"))
        assertFalse(OpenSubtitles({ null }).ready)
    }

    @Test
    fun aDownloadLinkToAnotherHostIsRefused() = runBlocking {
        val os = client()
        reply(200, """{"link":"https://example.invalid/a.srt"}""")
        try {
            os.download(1u)
            fail()
        } catch (e: ProviderException.Malformed) {
        }
        assertFalse(server.requestCount > 1)
    }
}

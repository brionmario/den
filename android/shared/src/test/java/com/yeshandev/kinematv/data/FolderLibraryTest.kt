package com.yeshandev.kinematv.data

import com.yeshandev.kinematv.model.EpisodeInfo
import com.yeshandev.kinematv.model.Kind
import com.yeshandev.kinematv.model.PlayTarget
import com.yeshandev.kinematv.model.TitleDetail
import com.yeshandev.kinematv.model.TitleRef
import kotlinx.coroutines.runBlocking
import mockwebserver3.MockResponse
import mockwebserver3.MockWebServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.net.InetAddress

class FolderLibraryTest {
    @get:Rule val dir = TemporaryFolder()
    private val server = MockWebServer()
    private var token: String? = null

    @Before fun start() = server.start()
    @After fun stop() = server.close()

    private fun reply(body: String, code: Int = 200, to: MockWebServer = server) = to.enqueue(MockResponse(code = code, body = body))
    private fun library(locate: suspend (String) -> Pair<String, Int>? = { null }) = FolderLibrary(dir.root, { token }, { token = it }, locate)

    private suspend fun paired(locate: suspend (String) -> Pair<String, Int>? = { null }): FolderLibrary {
        reply("""{"app":"filora-server","id":"abc","name":"My Mac","token":"t0ken"}""")
        return library(locate).also { it.pair(server.hostName, server.port, "123456") }
    }

    private val show = TitleRef("tt0000001", Kind.Series, "Show")

    @Test fun pairsListsAndLinksWithTheToken() = runBlocking {
        val folder = paired()
        assertTrue(folder.connected && token == "t0ken")
        assertEquals("""{"code":"123456"}""", server.takeRequest().body?.utf8())
        reply(
            """{"items":[{"id":"a","path":"Dune (2021).MKV","size":1,"modified":1,"subtitles":[{"id":"s","name":"Dune (2021).en.srt","tag":"en"}]},
            {"id":"b","path":"Show/Season 1/S01E02.mkv","size":1,"modified":9,"subtitles":[]},
            {"id":"c","path":"Show/Season 1/S01E01.mkv","size":1,"modified":1,"subtitles":[]},
            {"id":"d","path":"Holiday.mp4","size":1,"modified":1,"subtitles":[]}]}""",
        )
        folder.refresh { n ->
            when (n.title) {
                "Dune" -> TitleRef("tt1160419", Kind.Movie, "Dune", year = "2021")
                "Show" -> show
                else -> null
            }
        }
        assertEquals("Bearer t0ken", server.takeRequest().headers["Authorization"])
        assertEquals(FolderStatus.Idle, folder.status.value)
        assertEquals(listOf("Dune", "Holiday"), folder.titles(Kind.Movie).map { it.name }.sorted())
        assertEquals(listOf(1, 2), folder.title(show.id)?.items?.map { it.episode })
        assertEquals("b", folder.file(PlayTarget(show, 1, 2))?.id)
        assertNull(folder.file(PlayTarget(show, 1, 3)))
        val holiday = folder.titles().first { it.name == "Holiday" }
        assertTrue(FolderLibrary.isUnmatched(holiday) && holiday.imdbId == null)
        val play = folder.play(PlayTarget(folder.titles().first { it.name == "Dune" }))!!
        assertTrue(play.url.endsWith("/file/a/video.mkv") && "t0ken" !in play.url)
        assertEquals("Bearer t0ken", play.headers["Authorization"])
        assertTrue(play.subtitles.single().second.endsWith("/file/s/video.srt"))
        // Kept for the next start.
        assertEquals(folder.state.value, library().state.value)
    }

    @Test fun aWrongCodeConnectsNothing() = runBlocking {
        val folder = library()
        reply("{}", 403)
        val failure = runCatching { folder.pair(server.hostName, server.port, "1") }.exceptionOrNull()
        assertTrue(failure is PlaybackException)
        assertFalse(folder.connected)
    }

    @Test fun anotherAddressIsTriedWhenTheComputerMoved() = runBlocking {
        val new = MockWebServer().apply { start() }
        val folder = paired { if (it == "abc") new.hostName to new.port else null }
        server.close()
        reply("""{"items":[]}""", to = new)
        folder.refresh { null }
        assertEquals(new.port, folder.state.value.address?.port)
        new.close()
    }

    @Test fun aRefusedTokenAsksToPairAgain() = runBlocking {
        val folder = paired()
        reply("{}", 401)
        folder.refresh { null }
        assertTrue((folder.status.value as FolderStatus.Failed).message.contains("pairing again"))
    }

    @Test fun disconnectingForgetsEverything() = runBlocking {
        val folder = paired()
        folder.disconnect()
        assertTrue(!folder.connected && token == null && folder.state.value == FolderState())
    }

    @Test fun aShowListsOnlyTheEpisodesInTheFolder() = runBlocking {
        val folder = paired()
        reply("""{"items":[{"id":"b","path":"Show S01E02.mkv","size":1,"modified":1,"subtitles":[]}]}""")
        folder.refresh { show }
        val all = TitleDetail(show, episodes = (1..3).map { EpisodeInfo(1, it, "Name $it") })
        assertEquals(listOf("Name 2"), folder.narrowed(all).episodes.map { it.title })
    }

    @Test fun readsAddresses() {
        assertEquals("192.168.1.20" to 9000, FolderAddress.parse(" 192.168.1.20:9000 "))
        assertEquals("my-mac.local" to 8642, FolderAddress.parse("http://my-mac.local/"))
        assertNull(FolderAddress.parse(""))
        assertNull(FolderAddress.parse("ftp://host"))
        assertEquals("http://[fe80::1]:8642/", FolderAddress.url("fe80::1", 8642).toString())
    }

    @Test fun subtitleNamesGiveTheLanguage() {
        val forced = FolderSubtitle("a", "Film.en.forced.srt", "en.forced")
        assertTrue(forced.language == "en" && forced.forced)
        assertNull(FolderSubtitle("a", "Film.srt").language)
    }

    @Test fun onlyTheHomeNetworkIsReachedOverPlainHttp() {
        fun home(a: String) = Http.onHomeNetwork(InetAddress.getByName(a))
        assertTrue(listOf("192.168.1.2", "10.0.2.2", "172.16.0.9", "169.254.1.1", "127.0.0.1", "fd00::1", "fe80::1").all(::home))
        assertFalse(listOf("8.8.8.8", "172.32.0.1", "2001:db8::1").any(::home))
    }
}

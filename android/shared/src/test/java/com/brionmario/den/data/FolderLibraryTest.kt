package com.brionmario.den.data

import com.brionmario.den.model.EpisodeInfo
import com.brionmario.den.model.Kind
import com.brionmario.den.model.PlayTarget
import com.brionmario.den.model.TitleDetail
import com.brionmario.den.model.TitleRef
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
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
        reply("""{"app":"den-server","id":"abc","name":"My Mac","token":"t0ken"}""")
        return library(locate).also { it.pair(server.hostName, server.port, "123456") }
    }

    private val show = TitleRef("tt0000001", Kind.Series, "Show")

    @Test fun pairsListsAndLinksWithTheToken() = runBlocking {
        val folder = paired()
        assertTrue(folder.connected && token == "t0ken")
        assertEquals("""{"code":"123456","name":"","app":""}""", server.takeRequest().body?.utf8())
        reply(
            """{"items":[{"id":"a","path":"Dune (2021).MKV","size":1,"modified":1,"subtitles":[{"id":"s","name":"Dune (2021).en.srt","tag":"en"}]},
            {"id":"b","path":"Show/Season 1/S01E02.mkv","size":1,"modified":9,"subtitles":[]},
            {"id":"c","path":"Show/Season 1/S01E01.mkv","size":1,"modified":1,"subtitles":[]},
            {"id":"d","path":"Holiday.mp4","size":1,"modified":1,"subtitles":[]}]}""",
        )
        reply("{}", 404) // A server too old to hold keys.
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

    @Test fun theComputerSaysWhatItHasKeysForAndWhichTitleAFileIs() = runBlocking {
        reply("""{"app":"den-server","id":"abc","name":"My Mac","token":"t0ken"}""")
        val told = mutableListOf<ServerSettings>()
        val folder = FolderLibrary(dir.root, { token }, { token = it }, device = "Living room", app = "Den", onSettings = { told += it })
        folder.pair(server.hostName, server.port, "123456")
        assertTrue(server.takeRequest().body!!.utf8().contains(""""name":"Living room","app":"Den""""))
        assertNull(folder.via(FolderLibrary.TMDB))
        reply("""{"items":[{"id":"a","path":"Odd name.mp4","size":1,"modified":1,"subtitles":[],"match":"tt1160419","matchName":"Dune","matchYear":2021}]}""")
        reply("""{"keys":{"tmdb":true,"debrid":"torbox","opensubtitles":false},"folderOnly":false}""")
        folder.refresh { fail("looked up a chosen title"); null }
        assertEquals(listOf("tt1160419", "Dune", "2021"), folder.titles().single().let { listOf(it.id, it.name, it.year) })
        assertEquals(DebridService.TorBox, folder.debrid)
        assertEquals(listOf(false), told.map { it.folderOnly })
        val via = folder.via("torbox")!!
        assertTrue(via.base.toString().endsWith("/via/torbox/") && via.token == "t0ken")
        assertTrue(folder.via(FolderLibrary.TMDB) != null && folder.via(FolderLibrary.OPEN_SUBTITLES) == null && folder.via("real_debrid") == null)
        folder.disconnect()
        assertTrue(folder.debrid == null && folder.via("torbox") == null)
    }

    @Test fun aRequestIsSentFollowedAndSaidToBeReadyWhenTheFileArrives() = runBlocking {
        val folder = paired()
        server.takeRequest()
        val list = RequestList(null)
        val dune = TitleRef("tt1160419", Kind.Movie, "Dune", year = "2021")
        val jobs = CoroutineScope(Dispatchers.IO)
        val asks = Asks(folder, { list }, by = { "Ana" }, imdb = { null }, look = {}, scope = jobs)
        assertTrue(folder.asksInstead)
        reply("""{"added":true}""")
        asks.ask(Wanted(dune))
        val sent = server.takeRequest()
        assertEquals("""{"id":"tt1160419","kind":"movie","name":"Dune","year":2021,"profile":"Ana","account":""}""", sent.body?.utf8())
        assertEquals("Bearer t0ken", sent.headers["Authorization"])
        assertEquals("We've added Dune (2021) to the request list on My Mac.", asks.notice.value?.message)
        assertEquals(Wanted(dune), asks.notice.value?.asked)
        reply("""{"added":false}""")
        asks.ask(Wanted(dune))
        assertTrue(asks.notice.value!!.message.contains("already on the request list"))
        reply("""{"error":"The request list is full."}""", 400)
        asks.ask(Wanted(TitleRef("tt0000002", Kind.Movie, "Other")))
        assertTrue(asks.notice.value!!.message.contains("couldn't be added") && list.state.value.waiting.size == 1)
        asks.close()
        // A video isn't disturbed: it is said once that has closed.
        asks.playing = true
        reply("""{"items":[{"id":"b","path":"Dune (2021).mkv","size":1,"modified":1,"subtitles":[]}]}""")
        reply("{}", 404)
        folder.refresh(now = true) { dune }
        asks.arrived()
        assertNull(asks.notice.value)
        reply("{}")
        asks.playing = false
        assertEquals("tt1160419", asks.notice.value?.ready?.ref?.id)
        assertTrue(list.state.value.waiting.isEmpty())
        repeat(4) { server.takeRequest() }
        assertEquals("""{"ids":["tt1160419"],"profile":"Ana","account":""}""", server.takeRequest().body?.utf8())
    }

    @Test fun aPrivateProfileAsksOnlyByImdbsId() = runBlocking {
        val folder = paired()
        server.takeRequest()
        val list = RequestList(null)
        val dune = TitleRef("tmdb:movie:438631", Kind.Movie, "Dune", year = "2021")
        var id: String? = null
        val asks = Asks(folder, { list }, alone = { true }, imdb = { id }, look = {}, scope = CoroutineScope(Dispatchers.IO))
        asks.ask(Wanted(dune))
        assertEquals("Dune (2021) can't be asked for, as it isn't on IMDb.", asks.notice.value?.message)
        id = "tt1160419"
        reply("""{"added":false,"here":true}""")
        asks.ask(Wanted(dune))
        assertTrue(server.takeRequest().body!!.utf8().contains("tt1160419"))
        assertEquals("tt1160419", asks.notice.value?.ready?.ref?.id)
        assertTrue(list.state.value.waiting.isEmpty())
    }

    @Test fun whatAnEarlierVersionAskedForIsHandedOverOnce() {
        val dune = TitleRef("tt1160419", Kind.Movie, "Dune")
        dir.newFile("folder.json").writeText(json.encodeToString(FolderState.serializer(), FolderState(requested = listOf(dune), arrived = listOf(show))))
        assertEquals(listOf(dune, show), library().takeEarlierRequests())
        assertTrue(library().takeEarlierRequests().isEmpty())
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
        reply("{}", 404, to = new)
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
        reply("{}", 404)
        folder.refresh { show }
        val all = TitleDetail(show, episodes = (1..3).map { EpisodeInfo(1, it, "Name $it") })
        assertEquals(listOf("Name 2"), folder.narrowed(all).episodes.map { it.title })
        val later = all.copy(episodes = all.episodes + EpisodeInfo(2, 1, "Later", released = "2030-01-01"))
        assertEquals(listOf("Name 2", "Name 1", "Name 3"), folder.withMissing(later, "2026-01-01").episodes.map { it.title })
    }

    @Test fun ofAShowItAsksHowMuchFirst() = runBlocking {
        val folder = paired()
        server.takeRequest()
        val list = RequestList(null)
        val asks = Asks(folder, { list }, imdb = { null }, look = {}, scope = CoroutineScope(Dispatchers.IO))
        asks.want(PlayTarget(show, 4, 2))
        val want = asks.notice.value?.want
        assertEquals(Part(4, 2), want?.part)
        reply("""{"added":true}""")
        asks.ask(Wanted(show, Part(4)))
        assertTrue(server.takeRequest().body!!.utf8().contains(""""season":4,"profile""""))
        assertEquals("${show.id}:4", asks.notice.value?.asked?.key)
        // The season brings this one, so its popup opens instead.
        asks.want(PlayTarget(show, 4, 3))
        assertTrue(asks.notice.value?.want == null && asks.notice.value?.asked?.part == Part(4))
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

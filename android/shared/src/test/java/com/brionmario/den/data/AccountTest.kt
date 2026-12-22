package com.brionmario.den.data

import com.brionmario.den.model.Kind
import com.brionmario.den.model.TitleRef
import com.brionmario.den.providers.Tmdb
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
import java.io.File

/** The same rules as AccountTests.swift. */
class AccountTest {
    @get:Rule val dir = TemporaryFolder()
    private val server = MockWebServer()
    private var token: String? = null
    private val film = TitleRef("tt0113277", Kind.Movie, "Heat", year = "1995")
    private val secret = TitleRef("tt0087182", Kind.Movie, "Dune", year = "1984")

    @Before fun start() = server.start()
    @After fun stop() = server.close()

    private fun reply(body: String, code: Int = 200) = server.enqueue(MockResponse(code = code, body = body))

    private suspend fun paired(): FolderLibrary {
        reply("""{"app":"den-server","id":"abc","name":"My Mac","token":"t0ken"}""")
        return FolderLibrary(dir.root, { token }, { token = it }).also { it.pair(server.hostName, server.port, "123456"); server.takeRequest() }
    }

    private fun library(titles: List<TitleRef>, open: Boolean = true, adult: Boolean = false) {
        val items = titles.joinToString(",") { """{"id":"${it.id}","path":"${it.name}.mkv","size":1,"modified":1,"subtitles":[],"match":"${it.id}","matchName":"${it.name}"}""" }
        reply("""{"open":$open,"items":[$items]}""")
        reply("""{"keys":{"tmdb":true,"opensubtitles":false},"folderOnly":true${if (adult) ",\"adult\":true" else ""}}""")
    }

    private fun FolderLibrary.ids() = titles().map { it.id }.toSet()

    @Test fun showsNothingOfAPrivateProfileUntilItIsOpened() {
        val account = Account(dir.root)
        val all = Account.Showing()
        val none = Account.Showing(history = false, downloads = false, searches = false)
        assertTrue(account.state.value.showing == all && !account.state.value.open)
        account.follow(Account.Rules(private = true))
        assertEquals(none, account.state.value.showing)
        account.unlocked("pass")
        account.allow(true)
        assertTrue(account.state.value.open && account.state.value.showing == all && account.state.value.adult)
        account.show { it.copy(history = false) }
        assertTrue(!account.state.value.showing.history && !account.state.value.marks && account.state.value.showing.downloads)
        assertFalse("pass" in account.state.value.toString())
        // The password is asked for again when the app starts; what was chosen holds.
        assertFalse("pass" in File(dir.root, "account.json").readText())
        val again = Account(dir.root)
        assertTrue(again.state.value.rules.private && !again.state.value.open && !again.state.value.adult)
        again.unlocked("pass")
        assertTrue(!again.state.value.showing.history && again.state.value.showing.searches)
        account.locked()
        assertTrue(account.state.value.showing == none && !account.state.value.adult)
        account.follow(Account.Rules())
        assertEquals(all, account.state.value.showing)
    }

    @Test fun tellsTheComputerOfTheProfilesAndOpensOne() = runBlocking {
        val folder = paired()
        val everyone = """"profiles":[{"id":"main","name":"Guest","avatar":"Bear","theme":"Ink"}],"accounts":{"main":{"history":false,"share":true,"searches":true,"private":true}}"""
        reply("{$everyone}")
        val sam = Profile("s1", "Sam", Avatar.Fox, AppTheme.Ink)
        val answer = folder.send(ProfilesData.Unsent("s1", sam))!!
        assertTrue(answer.accounts == mapOf("main" to Account.Rules(history = false, private = true)) && answer.profiles.single().name == "Guest")
        assertEquals("""/api/profile {"id":"s1","name":"Sam","avatar":"Fox","theme":"Ink"}""", server.takeRequest().let { "${it.target} ${it.body?.utf8()}" })
        reply("""{"error":"That profile can't be removed."}""", 400)
        assertNull(folder.send(ProfilesData.Unsent("s1")))
        assertEquals("/api/profile/remove", server.takeRequest().target)

        val at = folder.state.value.address!!
        reply("""{"ids":{"main":"x"},"accounts":{"main":{"private":true}}}""")
        assertEquals("x", FolderServer.join(at, "t", listOf(sam), setOf("s1")).ids["main"])
        assertTrue(server.takeRequest().body!!.utf8().contains(""""private":true"""))
        reply("""{"cursor":"9","records":[{"key":"hidden:tt1","at":5,"value":{}},{"key":"list:tt1","at":6,"value":null},{"key":7}],$everyone}""")
        val shared = FolderServer.sync(at, "t", "s1", "pass", "8", listOf(SharedRecord("list:tt2", 4)))
        assertEquals("9" to listOf(SharedRecord("hidden:tt1", 5, SharedValue()), SharedRecord("list:tt1", 6)), shared.cursor to shared.records)
        val sent = server.takeRequest()
        assertEquals("pass", sent.headers["X-Den-Open"])
        assertEquals("""{"profile":"s1","cursor":"8","records":[{"key":"list:tt2","at":4}]}""", sent.body?.utf8())
        reply("""{"error":"That password is wrong."}""", 403)
        assertEquals("That password is wrong.", runCatching { folder.open("main", "no") }.exceptionOrNull()?.message)
        reply("""{"token":"opened"}""")
        assertEquals("opened", folder.open("main", "yes"))
    }

    @Test fun whatAPasswordOpensGoesWithItAndIsNeverSaved() = runBlocking {
        val folder = paired()
        folder.watch("main")
        library(listOf(film))
        assertNull(folder.refresh(now = true) { null })
        val plain = server.takeRequest()
        assertTrue(plain.headers["X-Den-Open"] == null && plain.target == "/api/library?profile=main")
        server.takeRequest()

        assertTrue(folder.watch("main", "opened"))
        assertEquals(setOf(film.id), folder.ids())
        library(listOf(film, secret), adult = true)
        assertEquals(FolderLibrary.Seen(open = true, adult = true), folder.refresh(now = true) { null })
        repeat(2) { assertEquals("opened", server.takeRequest().headers["X-Den-Open"]) }
        assertTrue(folder.ids() == setOf(film.id, secret.id) && folder.openTmdb()?.open == "opened")
        assertNull(folder.via(FolderLibrary.TMDB)?.open)
        val saved = File(dir.root, "folder.json").readText()
        assertTrue(film.id in saved && secret.id !in saved && "opened" !in saved)

        // Closed: gone at once, before the computer answers.
        assertTrue(folder.watch("main"))
        assertTrue(folder.ids() == setOf(film.id) && folder.openTmdb() == null && secret.id !in folder.state.value.matches)
        // Someone else sees nothing until the computer says what they may.
        folder.watch("other")
        assertTrue(folder.ids().isEmpty())
        folder.watch("main")
        assertEquals(setOf(film.id), folder.ids())
        folder.watch("main", again = true)
        assertTrue(folder.ids().isEmpty())
    }

    @Test fun aPasswordWhoseTimeIsUpSaysSo() = runBlocking {
        val folder = paired()
        folder.watch("main", "old")
        library(listOf(film), open = false)
        assertEquals(FolderLibrary.Seen(open = false, adult = false), folder.refresh(now = true) { null })
    }

    @Test fun theLibraryShowsWhatItMay() {
        val grown = TitleRef("tmdb:movie:9", Kind.Movie, "Nine", adult = true)
        val all = LibraryData(
            titles = listOf(SavedTitle(film, 1), SavedTitle(grown, 2)), progress = mapOf(film.id to Progress(60_000, 600_000, updatedAt = 1)),
            recent = listOf(film, grown), history = listOf(HistoryEntry(film, at = 1)), historyStarted = true,
        )
        assertEquals(listOf(film), LibraryLimits().shown(all).titles.map { it.title })
        assertEquals(all, LibraryLimits(adult = true).shown(all))
        for (limits in listOf(LibraryLimits(history = false), LibraryLimits(keep = false))) {
            val shown = limits.shown(all)
            assertTrue(shown.progress.isEmpty() && shown.history.isEmpty() && shown.recent.isEmpty() && shown.titles.size == 1)
        }
    }

    @Test fun onlyAnOpenAccountsTmdbHasAdultTitles() = runBlocking {
        val page = """{"results":[{"id":9,"title":"Nine","adult":true},{"id":10,"title":"Ten"}]}"""
        repeat(2) { reply(page) }
        assertEquals(listOf("Ten"), Tmdb({ Via(server.url("/"), "token") }).search(Kind.Movie, "n").map { it.name })
        val open = Tmdb({ Via(server.url("/"), "token", "opened") }, adult = true).search(Kind.Movie, "n")
        assertEquals(listOf("Nine" to true, "Ten" to null), open.map { it.name to it.adult })
        assertNull(server.takeRequest().headers["X-Den-Open"])
        assertEquals("opened", server.takeRequest().headers["X-Den-Open"])
    }
}

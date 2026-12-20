package com.yeshandev.kinematv.providers

import com.yeshandev.kinematv.data.ProviderException
import com.yeshandev.kinematv.data.json
import kotlinx.coroutines.runBlocking
import mockwebserver3.MockResponse
import mockwebserver3.MockWebServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Test

private val H1 = "a".repeat(40)
private val H2 = "B".repeat(40)

class IndexerParseTest {
    @Test
    fun parsesHintsDropsDuplicatesAndDirectLinks() {
        val body = json.parseToJsonElement(
            """
            {"streams":[
              {"infoHash":"$H1","fileIdx":4,"name":"Torrentio\n1080p",
               "description":"Release.Movie.2026.WEB-DL.x265\n👤 99 💾 2 GB",
               "sizebytes":2147483648,"behaviorHints":{"filename":"Release.Movie.2026.mkv"}},
              {"infoHash":"$H1","fileIdx":4,"name":"dup"},
              {"url":"magnet:?xt=urn:btih:$H2&dn=x","fileIdx":1,"title":"Other 👤331 💾18.45 GB"},
              {"infoHash":null,"externalUrl":"https://example.invalid/direct"}]}
            """,
        )
        val r = Indexers.parse(body, "Torrentio")
        assertEquals(2, r.omitted)
        assertEquals(2, r.streams.size)
        val first = r.streams[0]
        assertEquals("1080p", first.quality)
        assertEquals(2147483648L, first.size)
        assertEquals(99, first.seeders)
        assertEquals("Release.Movie.2026.mkv", first.filename)
        val second = r.streams[1]
        assertEquals(H2.lowercase(), second.infoHash)
        assertEquals(331, second.seeders)
        assertEquals(18_450_000_000L, second.size)
    }

    @Test
    fun badHashRejectsTheResponse() {
        val body = json.parseToJsonElement("""{"streams":[{"infoHash":"xyz"}]}""")
        try {
            Indexers.parse(body, "Torrentio")
            fail("expected Malformed")
        } catch (e: ProviderException.Malformed) {
        }
    }

    @Test
    fun linksInLabelsAreRedacted() {
        assertEquals("see [redacted] now", Indexers.redact("see https://x.example/a now"))
    }

    @Test
    fun fourKIsTwentyOneSixty() {
        assertEquals("2160p", Indexers.quality("peerflix 4k remux"))
        assertNull(Indexers.quality("cam"))
    }

    @Test
    fun repeatedMarkerIsIgnored() {
        assertNull(Indexers.markerSeeders("👤 1 👤 2"))
    }
}

class CinemetaEncodeTest {
    @Test
    fun escapesEveryNonAlphanumericByte() {
        assertEquals("a%26genre%3DAction", Cinemeta.strictEncode("a&genre=Action"))
        assertEquals("a%2Fb%3Fc%23%E9%9B%AA%20%25", Cinemeta.strictEncode("a/b?c#雪 %"))
    }
}

class TmdbImageTest {
    @Test
    fun acceptsOnlyPlainImagePaths() {
        assertEquals("https://image.tmdb.org/t/p/w500/abc.jpg", Tmdb.image("/abc.jpg"))
        assertNull(Tmdb.image("/../x.jpg"))
        assertNull(Tmdb.image("/abc.gif"))
        assertNull(Tmdb.image("abc.jpg"))
    }
}

class DebridCacheTest {
    private var now = 0L
    private val cache = DebridCache { now }
    private val prepared = Prepared("RD", H1, "job", listOf(DebridFile("1", "/a.mkv", 10)))

    @Test
    fun entriesExpireAndScopeResetClears() {
        val scope = cache.scope()
        cache.putJob(prepared, scope)
        assertEquals(prepared, cache.job("RD", H1, scope))
        now += 5 * 60_000L
        assertNull(cache.job("RD", H1, scope))
        cache.putUrl("RD", H1, prepared.files[0], "https://x", scope)
        cache.reset()
        assertNull(cache.url("RD", H1, prepared.files[0], cache.scope()))
        // Work from the old scope can't fill the new one.
        cache.putJob(prepared, scope)
        assertNull(cache.job("RD", H1, cache.scope()))
    }
}

class RealDebridFlowTest {
    private lateinit var server: MockWebServer

    @Before fun start() {
        server = MockWebServer()
        server.start()
    }

    @After fun stop() = server.close()

    private fun reply(code: Int, body: String = "") = server.enqueue(MockResponse.Builder().code(code).body(body).build())

    @Test
    fun preparesThenResolvesTheSelectedFileByPosition() = runBlocking {
        // The test server is plain HTTP; the resolved link itself must still be HTTPS.
        val rd = RealDebrid({ "token" }, server.url("/rest/1.0/"))
        reply(201, """{"id":"J1"}""")
        reply(200, """{"status":"waiting_files_selection","files":[{"id":1,"path":"/x.txt","bytes":2},{"id":7,"path":"/s/e.mkv","bytes":123}]}""")
        val prepared = rd.prepare(H1)
        assertEquals(listOf("1", "7"), prepared.files.map { it.id })

        reply(200, """{"status":"waiting_files_selection","files":[{"id":1,"path":"/x.txt","bytes":2},{"id":7,"path":"/s/e.mkv","bytes":123}]}""")
        reply(204)
        reply(200, """{"status":"downloaded","files":[{"id":1,"path":"/x.txt","bytes":2,"selected":0},{"id":7,"path":"/s/e.mkv","bytes":123,"selected":1}],"links":["https://rd.example/l1"]}""")
        reply(200, """{"download":"https://cdn.example/media","filesize":123}""")
        val url = rd.resolve(prepared, prepared.files[1])
        assertEquals("https://cdn.example/media", url)

        assertEquals("POST", server.takeRequest().method) // addMagnet
        server.takeRequest() // info
        server.takeRequest() // info
        val select = server.takeRequest()
        assertTrue(select.url.encodedPath.endsWith("selectFiles/J1"))
        assertEquals("files=7", select.body?.utf8())
        assertEquals("Bearer token", select.headers["Authorization"])
    }

    @Test
    fun aTokenWithCharactersAHeaderCantCarryIsRejectedWithoutSending() = runBlocking {
        val rd = RealDebrid({ "secret42\u200bvalue" }, server.url("/rest/1.0/"))
        try {
            rd.check()
            fail("expected CredentialRejected")
        } catch (e: ProviderException.CredentialRejected) {
            assertTrue("secret42" !in e.message.orEmpty())
        }
        assertEquals(0, server.requestCount)
    }

    @Test
    fun aJobIdThatIsNotAPlainIdIsRefused() = runBlocking {
        val rd = RealDebrid({ "token" }, server.url("/rest/1.0/"))
        reply(201, """{"id":"../user"}""")
        try {
            rd.prepare(H1)
            fail("expected Malformed")
        } catch (e: ProviderException.Malformed) {
        }
        assertEquals(1, server.requestCount)
    }

    @Test
    fun readyListsOnlyDownloadedTorrentsAndAddsNothing() = runBlocking {
        val rd = RealDebrid({ "token" }, server.url("/rest/1.0/"))
        reply(200, """[{"id":"A","hash":"$H2","status":"downloaded"},{"id":"B","hash":"${"c".repeat(40)}","status":"downloading"},{"id":"C","hash":"bad","status":"downloaded"}]""")
        assertEquals(setOf(H2.lowercase()), rd.ready())
        val request = server.takeRequest()
        assertEquals("GET", request.method)
        assertTrue(request.url.encodedPath.endsWith("/torrents"))

        // An account with no torrents answers 204.
        reply(204)
        assertEquals(emptySet<String>(), rd.ready())
    }

    @Test
    fun rejectedTokenIsReported() = runBlocking {
        val rd = RealDebrid({ "bad" }, server.url("/rest/1.0/"))
        reply(401)
        try {
            rd.check()
            fail("expected CredentialRejected")
        } catch (e: ProviderException.CredentialRejected) {
        }
    }
}

class AllDebridFlowTest {
    private lateinit var server: MockWebServer

    @Before fun start() {
        server = MockWebServer()
        server.start()
    }

    @After fun stop() = server.close()

    private fun reply(body: String) = server.enqueue(MockResponse.Builder().code(200).body(body).build())

    @Test
    fun flattensTheTreeAndMatchesByPathAndSize() = runBlocking {
        val ad = AllDebrid({ "key" }, server.url("/"))
        reply("""{"status":"success","data":{"magnets":[{"id":42}]}}""")
        reply("""{"status":"success","data":{"magnets":{"id":42,"statusCode":4}}}""")
        val tree = """{"status":"success","data":{"magnets":[{"id":"42","files":[{"n":"season","e":[{"n":"one.mkv","s":123,"l":"https://ad.example/1"},{"n":"two.mkv","s":456,"l":"https://ad.example/2"}]}]}]}}"""
        reply(tree)
        val prepared = ad.prepare(H1)
        assertEquals(listOf("season/one.mkv", "season/two.mkv"), prepared.files.map { it.path })
        assertEquals(listOf("0", "1"), prepared.files.map { it.id })

        reply(tree)
        reply("""{"status":"success","data":{"link":"https://cdn.example/two","filesize":456}}""")
        assertEquals("https://cdn.example/two", ad.resolve(prepared, prepared.files[1]))
    }

    @Test
    fun readyListsOnlyReadyMagnets() = runBlocking {
        val ad = AllDebrid({ "key" }, server.url("/"))
        reply("""{"status":"success","data":{"magnets":[{"id":1,"hash":"$H1","statusCode":4},{"id":2,"hash":"$H2","statusCode":1}]}}""")
        assertEquals(setOf(H1), ad.ready())
        val request = server.takeRequest()
        assertTrue(request.url.encodedPath.endsWith("v4.1/magnet/status"))
        assertEquals("status=ready", request.body?.utf8())

        // The service also sends them as an object keyed by magnet ID.
        reply("""{"status":"success","data":{"magnets":{"1":{"id":1,"hash":"$H2","statusCode":4},"2":{"id":2,"hash":"bad","statusCode":4}}}}""")
        assertEquals(setOf(H2.lowercase()), ad.ready())

        reply("""{"status":"success","data":{}}""")
        assertEquals(emptySet<String>(), ad.ready())
    }

    @Test
    fun authErrorCodeIsCredentialRejected() = runBlocking {
        val ad = AllDebrid({ "key" }, server.url("/"))
        reply("""{"status":"error","error":{"code":"AUTH_BAD_APIKEY","message":"x"}}""")
        try {
            ad.check()
            fail("expected CredentialRejected")
        } catch (e: ProviderException.CredentialRejected) {
        }
    }
}

class TorBoxFlowTest {
    private lateinit var server: MockWebServer

    @Before fun start() {
        server = MockWebServer()
        server.start()
    }

    @After fun stop() = server.close()

    private fun reply(body: String, code: Int = 200) = server.enqueue(MockResponse.Builder().code(code).body(body).build())

    private fun ok(data: String) = reply("""{"success":true,"error":null,"detail":"ok","data":$data}""")

    private fun tb() = TorBox({ "key+/1" }, server.url("/v1/api/"))

    private val files = """[{"id":0,"name":"Show.S01/Show.S01E01.mkv","short_name":"Show.S01E01.mkv","size":123},{"id":1,"name":"Show.S01/Show.S01E02.mkv","short_name":"Show.S01E02.mkv","size":456}]"""

    private fun finished(id: Int = 9, list: String = files) =
        """{"id":$id,"hash":"$H1","download_state":"cached","download_finished":true,"download_present":true,"files":$list}"""

    private suspend inline fun <reified T : Throwable> fails(block: suspend () -> Unit): T {
        try {
            block()
        } catch (e: Throwable) {
            if (e is T) return e
            throw AssertionError("expected ${T::class.simpleName}, got $e")
        }
        throw AssertionError("expected ${T::class.simpleName}")
    }

    @Test
    fun addsTheMagnetWaitsForItsFilesAndResolvesOne() = runBlocking<Unit> {
        ok("""{"torrent_id":9,"hash":"$H1","auth_id":"u"}""")
        ok("""{"id":9,"hash":"$H1","download_state":"downloading","download_finished":false,"download_present":false,"files":null}""")
        ok(finished())
        val prepared = tb().prepare(H1)
        assertEquals("9", prepared.jobId)
        assertEquals(listOf("Show.S01/Show.S01E01.mkv", "Show.S01/Show.S01E02.mkv"), prepared.files.map { it.path })
        assertEquals(listOf("0", "1"), prepared.files.map { it.id })

        ok(finished())
        ok("\"https://cdn.example/dl/two\"")
        assertEquals("https://cdn.example/dl/two", tb().resolve(prepared, prepared.files[1]))

        val add = server.takeRequest()
        assertEquals("POST", add.method)
        assertTrue(add.url.encodedPath.endsWith("/v1/api/torrents/createtorrent"))
        assertTrue(add.headers["Content-Type"].orEmpty().startsWith("multipart/form-data"))
        val form = add.body?.utf8().orEmpty()
        assertTrue(form.contains("magnet:?xt=urn:btih:$H1"))
        assertTrue(Regex("name=\"allow_zip\"\r\n(?:[^\r\n]+\r\n)*\r\nfalse\r\n").containsMatchIn(form))
        assertEquals("Bearer key+/1", add.headers["Authorization"])
        val poll = server.takeRequest()
        assertEquals("9", poll.url.queryParameter("id"))
        assertEquals("true", poll.url.queryParameter("bypass_cache"))
        server.takeRequest()
        server.takeRequest()
        val link = server.takeRequest()
        assertTrue(link.url.encodedPath.endsWith("/torrents/requestdl"))
        assertEquals("9", link.url.queryParameter("torrent_id"))
        assertEquals("1", link.url.queryParameter("file_id"))
        // The computer adds the key there; the app's own pass stays out of the address.
        assertNull(link.url.queryParameter("token"))
    }

    @Test
    fun aTorrentAlreadyInTheAccountIsReused() = runBlocking<Unit> {
        reply("""{"success":false,"error":"DUPLICATE_ITEM","detail":"This item already exists.","data":null}""", 409)
        ok("""[{"id":3,"hash":"${H2.lowercase()}"},{"id":7,"hash":"${H1.uppercase()}"}]""")
        ok(finished(id = 7))
        assertEquals("7", tb().prepare(H1).jobId)
        server.takeRequest()
        val list = server.takeRequest()
        assertTrue(list.url.encodedPath.endsWith("/torrents/mylist"))
        assertEquals("false", list.url.queryParameter("files"))
    }

    @Test
    fun aFailedTorrentIsReported() = runBlocking<Unit> {
        ok("""{"torrent_id":9}""")
        ok("""{"id":9,"hash":"$H1","download_state":"failed (uploading)","download_finished":false,"download_present":false,"files":null}""")
        val e = fails<ProviderException.Service> { tb().prepare(H1) }
        assertTrue(e.message.orEmpty().contains("failed"))
    }

    @Test
    fun aTorrentIdThatIsNotAPlainIdIsRefused() = runBlocking<Unit> {
        ok("""{"torrent_id":"../user/me"}""")
        fails<ProviderException.Malformed> { tb().prepare(H1) }
        assertEquals(1, server.requestCount)
    }

    @Test
    fun aFileThatChangedIsNotFound() = runBlocking<Unit> {
        val prepared = Prepared("TorBox", H1, "9", listOf(DebridFile("1", "Show.S01/Show.S01E02.mkv", 999)))
        ok(finished())
        fails<ProviderException.FileNotFound> { tb().resolve(prepared, prepared.files[0]) }
        assertEquals(1, server.requestCount)
    }

    @Test
    fun aLinkThatIsNotHttpsIsRefused() = runBlocking<Unit> {
        val prepared = Prepared("TorBox", H1, "9", listOf(DebridFile("0", "Show.S01/Show.S01E01.mkv", 123)))
        ok(finished())
        ok("\"http://cdn.example/dl\"")
        fails<ProviderException.Malformed> { tb().resolve(prepared, prepared.files[0]) }
    }

    @Test
    fun readyListsOnlyTorrentsOnTheServers() = runBlocking<Unit> {
        ok(
            """[{"id":1,"hash":"$H1","download_finished":true,"download_present":true},
               {"id":2,"hash":"$H2","download_finished":true,"download_present":false},
               {"id":3,"hash":"${"c".repeat(40)}","download_finished":false,"download_present":false},
               {"id":4,"hash":"bad","download_finished":true,"download_present":true}]""",
        )
        assertEquals(setOf(H1), tb().ready())
        val request = server.takeRequest()
        assertEquals("GET", request.method)
        assertEquals("false", request.url.queryParameter("files"))

        // An empty account sends no data.
        reply("""{"success":true,"error":"ITEM_NOT_FOUND","detail":"none","data":null}""")
        assertEquals(emptySet<String>(), tb().ready())
    }

    @Test
    fun checkReadsTheUser() = runBlocking<Unit> {
        ok("""{"id":42,"email":"x@example.invalid","plan":2}""")
        tb().check()
        assertTrue(server.takeRequest().url.encodedPath.endsWith("/v1/api/user/me"))
        ok("""{"email":"x@example.invalid"}""")
        fails<ProviderException.Malformed> { tb().check() }
    }

    @Test
    fun errorCodesSayWhatHappened() = runBlocking<Unit> {
        reply("""{"success":false,"error":"BAD_TOKEN","detail":"x","data":null}""", 401)
        fails<ProviderException.CredentialRejected> { tb().check() }
        // Some errors come back with a 200 status.
        reply("""{"success":false,"error":"AUTH_ERROR","detail":"x","data":null}""")
        fails<ProviderException.CredentialRejected> { tb().check() }
        reply("""{"success":false,"error":"RATE_LIMIT_EXCEEDED","detail":"300 per 1 minute","data":null}""", 429)
        fails<ProviderException.RateLimited> { tb().check() }
        // A plan's limit isn't a bad key.
        reply("""{"success":false,"error":"PLAN_RESTRICTED_FEATURE","detail":"x","data":null}""", 403)
        val plan = fails<ProviderException.Service> { tb().check() }
        assertTrue(plan.message.orEmpty().contains("plan"))
        reply("""{"success":false,"error":"MONTHLY_LIMIT","detail":"x","data":{}}""", 429)
        fails<ProviderException.Service> { tb().check() }
        reply("""{"success":false,"error":"AUTH_UNAVAILABLE","detail":"x","data":null}""", 503)
        fails<ProviderException.Service> { tb().check() }
        // A code that isn't a plain code isn't shown.
        reply("""{"success":false,"error":"<b>x</b>","detail":"x","data":null}""", 500)
        val other = fails<ProviderException.Service> { tb().check() }
        assertEquals("TorBox: error 500", other.message)
    }

    @Test
    fun aKeyWithCharactersAHeaderCantCarryIsRejectedWithoutSending() = runBlocking<Unit> {
        fails<ProviderException.CredentialRejected> { TorBox({ "key\u200bvalue" }, server.url("/v1/api/")).check() }
        assertEquals(0, server.requestCount)
    }
}

class ImageUrlTest {
    @Test
    fun plainHttpIsAskedForOverHttpsAndOtherSchemesAreDropped() {
        assertEquals("https://img.example/p.jpg", com.yeshandev.kinematv.data.imageUrl("http://img.example/p.jpg"))
        assertEquals("https://img.example/p.jpg", com.yeshandev.kinematv.data.imageUrl("HTTP://img.example/p.jpg"))
        assertEquals("https://img.example/p.jpg", com.yeshandev.kinematv.data.imageUrl("https://img.example/p.jpg"))
        assertNull(com.yeshandev.kinematv.data.imageUrl("file:///data/x.jpg"))
        assertNull(com.yeshandev.kinematv.data.imageUrl("https://user:pw@img.example/p.jpg"))
    }
}

// Ported from android/app/src/test/java/com/yeshandev/kinematv/providers/ProvidersTest.kt at 5570daf.
import Foundation
import KinemaCore
@testable import KinemaServices
import Testing

private let H1 = String(repeating: "a", count: 40)
private let H2 = String(repeating: "B", count: 40)

@Suite struct IndexerParseTests {
    @Test func parsesHintsDropsDuplicatesAndDirectLinks() throws {
        let body = json(
            """
            {"streams":[
              {"infoHash":"\(H1)","fileIdx":4,"name":"Torrentio\\n1080p",
               "description":"Release.Movie.2026.WEB-DL.x265\\n👤 99 💾 2 GB",
               "sizebytes":2147483648,"behaviorHints":{"filename":"Release.Movie.2026.mkv"}},
              {"infoHash":"\(H1)","fileIdx":4,"name":"dup"},
              {"url":"magnet:?xt=urn:btih:\(H2)&dn=x","fileIdx":1,"title":"Other 👤331 💾18.45 GB"},
              {"infoHash":null,"externalUrl":"https://example.invalid/direct"}]}
            """
        )
        let r = try Indexers.parse(body, service: "Torrentio")
        #expect(r.omitted == 2)
        #expect(r.streams.count == 2)
        let first = r.streams[0]
        #expect(first.quality == "1080p")
        #expect(first.size == 2_147_483_648)
        #expect(first.seeders == 99)
        #expect(first.filename == "Release.Movie.2026.mkv")
        let second = r.streams[1]
        #expect(second.infoHash == H2.lowercased())
        #expect(second.seeders == 331)
        #expect(second.size == 18_450_000_000)
    }

    @Test func badHashRejectsTheResponse() {
        #expect(throws: ProviderException.malformed(service: "Torrentio")) {
            try Indexers.parse(json(#"{"streams":[{"infoHash":"xyz"}]}"#), service: "Torrentio")
        }
    }

    @Test func linksInLabelsAreRedacted() {
        #expect(Indexers.redact("see https://x.example/a now") == "see [redacted] now")
    }

    @Test func fourKIsTwentyOneSixty() {
        #expect(Indexers.quality("peerflix 4k remux") == "2160p")
        #expect(Indexers.quality("cam") == nil)
    }

    @Test func repeatedMarkerIsIgnored() {
        #expect(Indexers.markerSeeders("👤 1 👤 2") == nil)
    }
}

@Suite struct CinemetaEncodeTests {
    @Test func escapesEveryNonAlphanumericByte() {
        #expect(Cinemeta.strictEncode("a&genre=Action") == "a%26genre%3DAction")
        #expect(Cinemeta.strictEncode("a/b?c#雪 %") == "a%2Fb%3Fc%23%E9%9B%AA%20%25")
    }
}

@Suite struct TmdbImageTests {
    @Test func acceptsOnlyPlainImagePaths() {
        #expect(Tmdb.image("/abc.jpg") == "https://image.tmdb.org/t/p/w500/abc.jpg")
        #expect(Tmdb.image("/../x.jpg") == nil)
        #expect(Tmdb.image("/abc.gif") == nil)
        #expect(Tmdb.image("abc.jpg") == nil)
    }
}

@Suite struct DebridCacheTests {
    @Test func entriesExpireAndScopeResetClears() {
        let now = Locked(0)
        let cache = DebridCache { now.current }
        let prepared = Prepared(service: "RD", hash: H1, jobId: "job", files: [DebridFile(id: "1", path: "/a.mkv", size: 10)])
        let scope = cache.scope()
        cache.putJob(prepared, at: scope)
        #expect(cache.job("RD", H1, at: scope) == prepared)
        now.withLock { $0 += 5 * 60_000 }
        #expect(cache.job("RD", H1, at: scope) == nil)
        cache.putUrl("RD", H1, prepared.files[0], "https://x", at: scope)
        cache.reset()
        #expect(cache.url("RD", H1, prepared.files[0], at: cache.scope()) == nil)
        // Work from the old scope can't fill the new one.
        cache.putJob(prepared, at: scope)
        #expect(cache.job("RD", H1, at: cache.scope()) == nil)
    }
}

@Suite struct RealDebridFlowTests {
    let server = StubServer()

    @Test func preparesThenResolvesTheSelectedFileByPosition() async throws {
        let rd = RealDebrid(token: { "token" }, base: server.url("/rest/1.0/"))
        server.reply(201, #"{"id":"J1"}"#)
        server.reply(200, #"{"status":"waiting_files_selection","files":[{"id":1,"path":"/x.txt","bytes":2},{"id":7,"path":"/s/e.mkv","bytes":123}]}"#)
        let prepared = try await rd.prepare(H1)
        #expect(prepared.files.map(\.id) == ["1", "7"])

        server.reply(200, #"{"status":"waiting_files_selection","files":[{"id":1,"path":"/x.txt","bytes":2},{"id":7,"path":"/s/e.mkv","bytes":123}]}"#)
        server.reply(204)
        server.reply(200, #"{"status":"downloaded","files":[{"id":1,"path":"/x.txt","bytes":2,"selected":0},{"id":7,"path":"/s/e.mkv","bytes":123,"selected":1}],"links":["https://rd.example/l1"]}"#)
        server.reply(200, #"{"download":"https://cdn.example/media","filesize":123}"#)
        let url = try await rd.resolve(prepared, file: prepared.files[1])
        #expect(url == "https://cdn.example/media")

        #expect(server.takeRequest().method == "POST") // addMagnet
        _ = server.takeRequest() // info
        _ = server.takeRequest() // info
        let select = server.takeRequest()
        #expect(select.path.hasSuffix("selectFiles/J1"))
        #expect(select.body == "files=7")
        #expect(select.headers["Authorization"] == "Bearer token")
    }

    @Test func aTokenWithCharactersAHeaderCantCarryIsRejectedWithoutSending() async {
        let rd = RealDebrid(token: { "secret42\u{200b}value" }, base: server.url("/rest/1.0/"))
        do {
            try await rd.check()
            Issue.record("expected CredentialRejected")
        } catch let e as ProviderException {
            #expect(e == .credentialRejected(service: "Real-Debrid"))
            #expect(!e.message.contains("secret42"))
        } catch {
            Issue.record("unexpected \(error)")
        }
        #expect(server.requestCount == 0)
    }

    @Test func aJobIdThatIsNotAPlainIdIsRefused() async {
        let rd = RealDebrid(token: { "token" }, base: server.url("/rest/1.0/"))
        server.reply(201, #"{"id":"../user"}"#)
        await #expect(throws: ProviderException.malformed(service: "Real-Debrid")) { try await rd.prepare(H1) }
        #expect(server.requestCount == 1)
    }

    @Test func readyListsOnlyDownloadedTorrentsAndAddsNothing() async throws {
        let rd = RealDebrid(token: { "token" }, base: server.url("/rest/1.0/"))
        let c = String(repeating: "c", count: 40)
        server.reply(200, #"[{"id":"A","hash":"\#(H2)","status":"downloaded"},{"id":"B","hash":"\#(c)","status":"downloading"},{"id":"C","hash":"bad","status":"downloaded"}]"#)
        #expect(try await rd.ready() == [H2.lowercased()])
        let request = server.takeRequest()
        #expect(request.method == "GET")
        #expect(request.path.hasSuffix("/torrents"))

        // An account with no torrents answers 204.
        server.reply(204)
        #expect(try await rd.ready() == [])
    }

    @Test func rejectedTokenIsReported() async {
        let rd = RealDebrid(token: { "bad" }, base: server.url("/rest/1.0/"))
        server.reply(401)
        await #expect(throws: ProviderException.credentialRejected(service: "Real-Debrid")) { try await rd.check() }
    }
}

@Suite struct AllDebridFlowTests {
    let server = StubServer()

    @Test func flattensTheTreeAndMatchesByPathAndSize() async throws {
        let ad = AllDebrid(token: { "key" }, base: server.url("/"))
        server.reply(#"{"status":"success","data":{"magnets":[{"id":42}]}}"#)
        server.reply(#"{"status":"success","data":{"magnets":{"id":42,"statusCode":4}}}"#)
        let tree = #"{"status":"success","data":{"magnets":[{"id":"42","files":[{"n":"season","e":[{"n":"one.mkv","s":123,"l":"https://ad.example/1"},{"n":"two.mkv","s":456,"l":"https://ad.example/2"}]}]}]}}"#
        server.reply(tree)
        let prepared = try await ad.prepare(H1)
        #expect(prepared.files.map(\.path) == ["season/one.mkv", "season/two.mkv"])
        #expect(prepared.files.map(\.id) == ["0", "1"])

        server.reply(tree)
        server.reply(#"{"status":"success","data":{"link":"https://cdn.example/two","filesize":456}}"#)
        #expect(try await ad.resolve(prepared, file: prepared.files[1]) == "https://cdn.example/two")
    }

    @Test func readyListsOnlyReadyMagnets() async throws {
        let ad = AllDebrid(token: { "key" }, base: server.url("/"))
        server.reply(#"{"status":"success","data":{"magnets":[{"id":1,"hash":"\#(H1)","statusCode":4},{"id":2,"hash":"\#(H2)","statusCode":1}]}}"#)
        #expect(try await ad.ready() == [H1])
        let request = server.takeRequest()
        #expect(request.path.hasSuffix("v4.1/magnet/status"))
        #expect(request.body == "status=ready")

        // The service also sends them as an object keyed by magnet ID.
        server.reply(#"{"status":"success","data":{"magnets":{"1":{"id":1,"hash":"\#(H2)","statusCode":4},"2":{"id":2,"hash":"bad","statusCode":4}}}}"#)
        #expect(try await ad.ready() == [H2.lowercased()])

        server.reply(#"{"status":"success","data":{}}"#)
        #expect(try await ad.ready() == [])
    }

    @Test func authErrorCodeIsCredentialRejected() async {
        let ad = AllDebrid(token: { "key" }, base: server.url("/"))
        server.reply(#"{"status":"error","error":{"code":"AUTH_BAD_APIKEY","message":"x"}}"#)
        await #expect(throws: ProviderException.credentialRejected(service: "AllDebrid")) { try await ad.check() }
    }
}

@Suite struct ImageUrlTests {
    @Test func plainHttpIsAskedForOverHttpsAndOtherSchemesAreDropped() {
        #expect(imageUrl("http://img.example/p.jpg") == "https://img.example/p.jpg")
        #expect(imageUrl("HTTP://img.example/p.jpg") == "https://img.example/p.jpg")
        #expect(imageUrl("https://img.example/p.jpg") == "https://img.example/p.jpg")
        #expect(imageUrl("file:///data/x.jpg") == nil)
        #expect(imageUrl("https://user:pw@img.example/p.jpg") == nil)
    }
}

@Suite struct TorBoxFlowTests {
    let server = StubServer()

    private func tb() -> TorBox { TorBox(token: { "key+/1" }, base: server.url("/v1/api/")) }

    private func ok(_ data: String) { server.reply(#"{"success":true,"error":null,"detail":"ok","data":\#(data)}"#) }

    private let files = #"[{"id":0,"name":"Show.S01/Show.S01E01.mkv","short_name":"Show.S01E01.mkv","size":123},{"id":1,"name":"Show.S01/Show.S01E02.mkv","short_name":"Show.S01E02.mkv","size":456}]"#

    private func finished(_ id: Int = 9) -> String {
        #"{"id":\#(id),"hash":"\#(H1)","download_state":"cached","download_finished":true,"download_present":true,"files":\#(files)}"#
    }

    @Test func addsTheMagnetWaitsForItsFilesAndResolvesOne() async throws {
        ok(#"{"torrent_id":9,"hash":"\#(H1)","auth_id":"u"}"#)
        ok(#"{"id":9,"hash":"\#(H1)","download_state":"downloading","download_finished":false,"download_present":false,"files":null}"#)
        ok(finished())
        let prepared = try await tb().prepare(H1)
        #expect(prepared.jobId == "9")
        #expect(prepared.files.map(\.path) == ["Show.S01/Show.S01E01.mkv", "Show.S01/Show.S01E02.mkv"])
        #expect(prepared.files.map(\.id) == ["0", "1"])

        ok(finished())
        ok(#""https://cdn.example/dl/two""#)
        #expect(try await tb().resolve(prepared, file: prepared.files[1]) == "https://cdn.example/dl/two")

        let add = server.takeRequest()
        #expect(add.method == "POST")
        #expect(add.path.hasSuffix("/v1/api/torrents/createtorrent"))
        #expect(add.headers["Content-Type"]?.hasPrefix("multipart/form-data; boundary=") == true)
        let form = add.body ?? ""
        #expect(form.contains("name=\"magnet\"\r\n\r\nmagnet:?xt=urn:btih:\(H1)\r\n"))
        #expect(form.contains("name=\"allow_zip\"\r\n\r\nfalse\r\n"))
        #expect(add.headers["Authorization"] == "Bearer key+/1")
        let poll = server.takeRequest()
        #expect(poll.query("id") == "9")
        #expect(poll.query("bypass_cache") == "true")
        _ = server.takeRequest()
        _ = server.takeRequest()
        let link = server.takeRequest()
        #expect(link.path.hasSuffix("/torrents/requestdl"))
        #expect(link.query("torrent_id") == "9")
        #expect(link.query("file_id") == "1")
        // The key is sent as the service asks, encoded as a query value.
        // The computer adds the key there; the app's own pass stays out of the address.
        #expect(link.query("token") == nil)
    }

    @Test func aTorrentAlreadyInTheAccountIsReused() async throws {
        server.reply(409, #"{"success":false,"error":"DUPLICATE_ITEM","detail":"This item already exists.","data":null}"#)
        ok(#"[{"id":3,"hash":"\#(H2.lowercased())"},{"id":7,"hash":"\#(H1.uppercased())"}]"#)
        ok(finished(7))
        #expect(try await tb().prepare(H1).jobId == "7")
        _ = server.takeRequest()
        let list = server.takeRequest()
        #expect(list.path.hasSuffix("/torrents/mylist"))
        #expect(list.query("files") == "false")
    }

    @Test func aFailedTorrentIsReported() async {
        ok(#"{"torrent_id":9}"#)
        ok(#"{"id":9,"hash":"\#(H1)","download_state":"failed (uploading)","download_finished":false,"download_present":false,"files":null}"#)
        await #expect(throws: ProviderException.service(service: "TorBox", detail: "this torrent failed")) { try await tb().prepare(H1) }
    }

    @Test func aTorrentIdThatIsNotAPlainIdIsRefused() async {
        ok(#"{"torrent_id":"../user/me"}"#)
        await #expect(throws: ProviderException.malformed(service: "TorBox")) { try await tb().prepare(H1) }
        #expect(server.requestCount == 1)
    }

    @Test func aFileThatChangedIsNotFound() async {
        let prepared = Prepared(service: "TorBox", hash: H1, jobId: "9", files: [DebridFile(id: "1", path: "Show.S01/Show.S01E02.mkv", size: 999)])
        ok(finished())
        await #expect(throws: ProviderException.fileNotFound(service: "TorBox")) { try await tb().resolve(prepared, file: prepared.files[0]) }
        #expect(server.requestCount == 1)
    }

    @Test func aLinkThatIsNotHttpsIsRefused() async {
        let prepared = Prepared(service: "TorBox", hash: H1, jobId: "9", files: [DebridFile(id: "0", path: "Show.S01/Show.S01E01.mkv", size: 123)])
        ok(finished())
        ok(#""http://cdn.example/dl""#)
        await #expect(throws: ProviderException.malformed(service: "TorBox")) { try await tb().resolve(prepared, file: prepared.files[0]) }
    }

    @Test func readyListsOnlyTorrentsOnTheServers() async throws {
        ok(
            #"""
            [{"id":1,"hash":"\#(H1)","download_finished":true,"download_present":true},
             {"id":2,"hash":"\#(H2)","download_finished":true,"download_present":false},
             {"id":3,"hash":"\#(String(repeating: "c", count: 40))","download_finished":false,"download_present":false},
             {"id":4,"hash":"bad","download_finished":true,"download_present":true}]
            """#
        )
        #expect(try await tb().ready() == [H1])
        let request = server.takeRequest()
        #expect(request.method == "GET")
        #expect(request.query("files") == "false")

        // An empty account sends no data.
        server.reply(#"{"success":true,"error":"ITEM_NOT_FOUND","detail":"none","data":null}"#)
        #expect(try await tb().ready() == [])
    }

    @Test func checkReadsTheUser() async throws {
        ok(#"{"id":42,"email":"x@example.invalid","plan":2}"#)
        try await tb().check()
        #expect(server.takeRequest().path.hasSuffix("/v1/api/user/me"))
        ok(#"{"email":"x@example.invalid"}"#)
        await #expect(throws: ProviderException.malformed(service: "TorBox")) { try await tb().check() }
    }

    @Test func errorCodesSayWhatHappened() async {
        server.reply(401, #"{"success":false,"error":"BAD_TOKEN","detail":"x","data":null}"#)
        await #expect(throws: ProviderException.credentialRejected(service: "TorBox")) { try await tb().check() }
        // Some errors come back with a 200 status.
        server.reply(#"{"success":false,"error":"AUTH_ERROR","detail":"x","data":null}"#)
        await #expect(throws: ProviderException.credentialRejected(service: "TorBox")) { try await tb().check() }
        server.reply(429, #"{"success":false,"error":"RATE_LIMIT_EXCEEDED","detail":"300 per 1 minute","data":null}"#)
        await #expect(throws: ProviderException.rateLimited(service: "TorBox")) { try await tb().check() }
        // A plan's limit isn't a bad key.
        server.reply(403, #"{"success":false,"error":"PLAN_RESTRICTED_FEATURE","detail":"x","data":null}"#)
        await #expect(throws: ProviderException.service(service: "TorBox", detail: "your plan doesn't include this")) { try await tb().check() }
        server.reply(429, #"{"success":false,"error":"MONTHLY_LIMIT","detail":"x","data":{}}"#)
        await #expect(throws: ProviderException.service(service: "TorBox", detail: "your plan's download limit is reached for now")) { try await tb().check() }
        server.reply(503, #"{"success":false,"error":"AUTH_UNAVAILABLE","detail":"x","data":null}"#)
        await #expect(throws: ProviderException.service(service: "TorBox", detail: "can't check the key right now; try again shortly")) { try await tb().check() }
        // A code that isn't a plain code isn't shown.
        server.reply(500, #"{"success":false,"error":"<b>x</b>","detail":"x","data":null}"#)
        await #expect(throws: ProviderException.service(service: "TorBox", detail: "error 500")) { try await tb().check() }
    }

    @Test func aKeyWithCharactersAHeaderCantCarryIsRejectedWithoutSending() async {
        let tb = TorBox(token: { "key\u{200b}value" }, base: server.url("/v1/api/"))
        await #expect(throws: ProviderException.credentialRejected(service: "TorBox")) { try await tb.check() }
        #expect(server.requestCount == 0)
    }
}

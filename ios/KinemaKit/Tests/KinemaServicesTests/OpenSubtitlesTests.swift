// Ported from android/app/src/test/java/com/yeshandev/kinematv/providers/OpenSubtitlesTest.kt at 5570daf.
import Foundation
import KinemaCore
@testable import KinemaServices
import Testing

@Suite struct OpenSubtitlesQueryTests {
    @Test func episodeQueryIsCanonical() throws {
        let q = SubtitleQuery(imdb: 903747, season: 1, episode: 2, languages: ["PT-BR", "en", "en", "x!"], movieHash: 0xabc)
        #expect(try OpenSubtitles.canonicalQuery(q) == "episode_number=2&languages=en,pt-br&moviehash=0000000000000abc&parent_imdb_id=903747&season_number=1")
    }

    @Test func textQueryIsLowercasedAndEncoded() throws {
        let q = SubtitleQuery(imdb: nil, text: "  The   Matrix: Reloaded ", languages: ["en"])
        #expect(try OpenSubtitles.canonicalQuery(q) == "languages=en&query=the+matrix%3A+reloaded")
    }

    @Test func emptyQueryIsRefused() {
        #expect(throws: ProviderException.service(service: "OpenSubtitles", detail: "nothing to search for.")) {
            try OpenSubtitles.canonicalQuery(SubtitleQuery(imdb: nil))
        }
    }

    @Test func parsesEveryFileAndSkipsBadItems() throws {
        let body = json(
            """
            {"data":[
              {"attributes":{"language":"EN","release":"Show.S01E02.1080p","download_count":12,
                "hearing_impaired":true,"moviehash_match":true,
                "files":[{"file_id":7,"file_name":"Show.S01E02.srt"},{"file_id":8},{"file_name":"no-id.srt"}]}},
              {"attributes":{"files":[{"file_id":9}]}},
              {"nothing":true}]}
            """
        )
        let r = try OpenSubtitles.parseResults(body)
        #expect(r.map(\.fileId) == [7, 8])
        #expect(r[0].language == "en")
        #expect(r[0].format == "srt")
        #expect(r[0].hearingImpaired && r[0].moviehashMatch)
        #expect(r[1].fileName == nil)
    }

}

@Suite struct OpenSubtitlesFlowTests {
    let server = StubServer()

    private func client() -> OpenSubtitles {
        let base = server.url("/via/opensubtitles/")
        return OpenSubtitles(via: { Via(base: base, token: "pass") }, linkHost: server.host, linkHttps: true, spacingMs: 0)
    }

    @Test func searchesAndDownloadsThroughTheComputer() async throws {
        let os = client()
        server.reply(200, #"{"data":[{"attributes":{"language":"en","files":[{"file_id":5,"file_name":"a.srt"}]}}]}"#)
        server.reply(200, #"{"link":"\#(server.url("/file/a.srt"))","file_name":"a.srt","remaining":18}"#)
        server.reply(200, "1\n00:00:01,000 --> 00:00:02,000\nHi\n")
        #expect(try await os.search(SubtitleQuery(imdb: 1, languages: ["en"])).count == 1)
        let file = try await os.download(5)
        #expect(file.remaining == 18)
        #expect(String(decoding: file.bytes, as: UTF8.self).contains("Hi"))

        let search = server.takeRequest()
        #expect(search.path == "/via/opensubtitles/subtitles")
        #expect(search.url.query == "imdb_id=1&languages=en")
        #expect(search.headers["Authorization"] == "Bearer pass")
        #expect(search.headers["User-Agent"]?.hasPrefix("KinemaTV v") == true)
        #expect(server.takeRequest().path == "/via/opensubtitles/download")
        // The file host gets no pass.
        #expect(server.takeRequest().headers["Authorization"] == nil)
    }

    @Test func saysWhyItCannot() async {
        func words() async -> String {
            do { _ = try await client().download(1); return "" } catch { return error.localizedDescription }
        }
        server.reply(406, #"{"reset_time_utc":"2026-12-04T00:00:00Z"}"#)
        #expect(await words().contains("2026-12-04"))
        server.reply(502, #"{"error":"OpenSubtitles refused the user name or password.","from":"den"}"#)
        #expect(await words() == "OpenSubtitles refused the user name or password.")
        server.reply(401)
        #expect(await words().contains("admin page"))
        #expect(!OpenSubtitles(via: { nil }).ready)
    }

    @Test func aDownloadLinkToAnotherHostIsRefused() async {
        let os = client()
        server.reply(200, #"{"link":"https://example.invalid/a.srt"}"#)
        await #expect(throws: ProviderException.malformed(service: "OpenSubtitles")) { try await os.download(1) }
        #expect(server.requestCount <= 1)
    }
}

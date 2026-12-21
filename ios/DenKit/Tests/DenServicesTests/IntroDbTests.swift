// Ported from android/app/src/test/java/com/brionmario/den/providers/IntroDbTest.kt at 5570daf.
import Foundation
import DenCore
@testable import DenServices
import Testing

@Suite struct IntroDbTests {
    let server = StubServer()
    let show = TitleRef(id: "tt0903747", kind: .series, name: "Show")

    @Test func readsIntroRecapAndCreditsOfAnEpisode() async throws {
        server.reply(
            200,
            """
            {"imdb_id":"tt0903747","season":1,"episode":2,
             "intro":{"start_sec":2.5,"end_sec":58,"start_ms":2500,"end_ms":58000,"confidence":0.9},
             "recap":null,
             "outro":{"start_ms":2580000,"end_ms":2700000},
             "no_recap":true}
            """
        )
        let db = IntroDb(base: server.url())
        let found = try await db.segments(show, season: 1, episode: 2)
        #expect(found == [Segment(kind: .intro, startMs: 2500, endMs: 58000), Segment(kind: .credits, startMs: 2_580_000, endMs: 2_700_000)])
        let asked = server.takeRequest()
        #expect(asked.path == "/segments")
        #expect(asked.query("imdb_id") == "tt0903747")
        #expect(asked.query("season") == "1")
        #expect(asked.query("episode") == "2")

        // Asked once: the second call is answered from memory.
        #expect(try await db.segments(show, season: 1, episode: 2) == found)
        #expect(server.requestCount == 1)
    }

    @Test func asksForAFilmWithoutAnEpisode() async throws {
        server.reply(200, #"{"intro":null,"outro":null}"#)
        let found = try await IntroDb(base: server.url()).segments(TitleRef(id: "tt0133093", kind: .movie, name: "Film"), season: nil, episode: nil)
        #expect(found.isEmpty)
        let asked = server.takeRequest()
        #expect(asked.query("is_movie") == "true")
        #expect(asked.query("season") == nil)
    }

    @Test func unknownTitleHasNoTimes() async throws {
        server.reply(404, #"{"error":"not found"}"#)
        #expect(try await IntroDb(base: server.url()).segments(show, season: 3, episode: 1).isEmpty)
    }

    @Test func titleWithoutAnImdbIdIsNotAsked() async throws {
        let found = try await IntroDb(base: server.url()).segments(TitleRef(id: "tmdb:tv:1396", kind: .series, name: "Show"), season: 1, episode: 1)
        #expect(found.isEmpty)
        #expect(server.requestCount == 0)
    }

    @Test func badTimesAreLeftOut() {
        let body = json(#"{"intro":{"start_ms":5000,"end_ms":1000},"recap":{"start_ms":"0","end_ms":"9"},"outro":{"start_ms":-1,"end_ms":10}}"#)
        #expect(IntroDb.parse(body).isEmpty)
    }

    @Test func anAnswerIsKeptButAServerErrorIsAskedAgain() async throws {
        let db = IntroDb(base: server.url())
        server.reply(500)
        #expect(try await db.segments(show, season: 1, episode: 1).isEmpty)
        // The service was in trouble, which is not an answer: the next call asks again.
        server.reply(200, #"{"intro":{"start_ms":1000,"end_ms":9000}}"#)
        let found = try await db.segments(show, season: 1, episode: 1)
        #expect(found == [Segment(kind: .intro, startMs: 1000, endMs: 9000)])
        #expect(server.requestCount == 2)
        #expect(try await db.segments(show, season: 1, episode: 1) == found)
        #expect(server.requestCount == 2)

        // "Nobody timed it" is an answer, and is kept.
        server.reply(404, #"{"error":"not found"}"#)
        #expect(try await db.segments(show, season: 1, episode: 2).isEmpty)
        #expect(try await db.segments(show, season: 1, episode: 2).isEmpty)
        #expect(server.requestCount == 3)
    }

    @Test func serverErrorIsAFailureTheCallerCanIgnore() async throws {
        server.reply(500)
        // A 500 is a "Service" failure, read as "no times" like a 404.
        #expect(try await IntroDb(base: server.url()).segments(show, season: 1, episode: 1).isEmpty)
        server.reply(429)
        await #expect(throws: ProviderException.rateLimited(service: "IntroDB")) {
            try await IntroDb(base: server.url()).segments(show, season: 1, episode: 3)
        }
    }
}

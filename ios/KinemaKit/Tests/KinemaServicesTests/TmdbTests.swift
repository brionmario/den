// Ported from android/app/src/test/java/com/yeshandev/kinematv/providers/FindTest.kt,
// TmdbBrowseTest.kt and TmdbDetailTest.kt at 5570daf.
import Foundation
import KinemaCore
@testable import KinemaServices
import Testing

private struct Pair: Hashable {
    let a: Int
    let b: Int
}

@Suite struct FindTests {
    let server = StubServer()

    @Test func tmdbAsksDiscoverForEveryFilterAndGivesTheCountAndScores() async throws {
        let tmdb = Tmdb(token: { "token" }, base: server.url())
        server.reply(
            """
            {"total_pages":3,"total_results":1240,"results":[
              {"id":1,"title":"One","release_date":"2014-05-01","vote_average":7.6,"vote_count":900},
              {"id":2,"title":"Two","release_date":"2015-01-01","vote_average":0,"vote_count":0}
            ]}
            """
        )
        let filters = Filters(genre: .crime, years: .y2010s, rating: .seven, origin: .korean)
        let page = try await tmdb.find(kind: .movie, filters: filters, sort: .topRated, page: 1)
        #expect(page.total == 1240)
        #expect(page.more)
        #expect(page.items.map { $0.score?.label } == ["TMDB 7.6", nil])
        let url = server.takeRequest()
        #expect(url.path == "/discover/movie")
        #expect(url.query("with_genres") == "80")
        #expect(url.query("with_original_language") == "ko")
        #expect(url.query("with_origin_country") == nil)
        #expect(url.query("primary_release_date.gte") == "2010-01-01")
        #expect(url.query("primary_release_date.lte") == "2019-12-31")
        #expect(url.query("vote_average.gte") == "7")
        #expect(url.query("sort_by") == "vote_average.desc")
        // Top rated asks for more votes than the rating filter does; the larger wins.
        #expect(url.query("vote_count.gte") == "500")
    }

    @Test func eitherKindOfTmdbKeyWorks() async throws {
        let key = "0123456789abcdef0123456789abcdef"
        server.reply(#"{"success":true}"#)
        try await Tmdb(token: { key }, base: server.url()).check()
        let short = server.takeRequest()
        #expect(short.query("api_key") == key && short.headers["Authorization"] == nil)

        server.reply(#"{"success":true}"#)
        try await Tmdb(token: { "long.read.token" }, base: server.url()).check()
        let long = server.takeRequest()
        #expect(long.query("api_key") == nil && long.headers["Authorization"] == "Bearer long.read.token")
    }

    @Test func tmdbNewestNeverListsTitlesNotOutYetAndShowsUseFirstAirDates() async throws {
        let tmdb = Tmdb(token: { "token" }, base: server.url())
        server.reply(#"{"total_pages":1,"results":[]}"#)
        _ = try await tmdb.find(kind: .series, filters: Filters(years: .before1980, origin: .india), sort: .newest, page: 1)
        let url = server.takeRequest()
        #expect(url.path == "/discover/tv")
        #expect(url.query("with_origin_country") == "IN")
        #expect(url.query("first_air_date.gte") == nil)
        #expect(url.query("first_air_date.lte") == "1979-12-31")
        #expect(url.query("vote_count.gte") == "10")
    }

    @Test func aNarrowTopRatedListAsksForFewerVotesAndKeepsThatFloorForLaterPages() async throws {
        let tmdb = Tmdb(token: { "token" }, base: server.url())
        let tamil = Filters(years: .y2020s, origin: .tamil)
        server.reply(#"{"total_pages":0,"total_results":0,"results":[]}"#)
        server.reply(#"{"total_pages":1,"total_results":4,"results":[]}"#)
        server.reply(#"{"total_pages":2,"total_results":31,"results":[{"id":1,"title":"One","vote_average":8.1,"vote_count":40}]}"#)
        let first = try await tmdb.find(kind: .movie, filters: tamil, sort: .topRated, page: 1)
        #expect(first.total == 31)
        #expect((1...3).map { _ in server.takeRequest().query("vote_count.gte") } == ["500", "100", "20"])

        server.reply(#"{"total_pages":2,"total_results":31,"results":[]}"#)
        _ = try await tmdb.find(kind: .movie, filters: tamil, sort: .topRated, page: 2)
        #expect(server.takeRequest().query("vote_count.gte") == "20")
    }

    @Test func tmdbCanFindOnlyWithAKeyAndAGenreItHas() {
        let tmdb = Tmdb(token: { "token" }, base: server.url())
        #expect(tmdb.canFind(kind: .movie, filters: Filters(genre: .thriller, rating: .eight), sort: .newest))
        #expect(!tmdb.canFind(kind: .series, filters: Filters(genre: .thriller), sort: .popular))
        #expect(!Tmdb(token: { nil }, base: server.url()).canFind(kind: .movie, filters: Filters(), sort: .popular))
    }

    @Test func cinemetaListsAGenreOrEverythingByPopularityOnly() {
        let cinemeta = Cinemeta()
        #expect(cinemeta.canFind(kind: .movie, filters: Filters(genre: .crime), sort: .popular))
        #expect(cinemeta.canFind(kind: .series, filters: Filters(), sort: .popular))
        #expect(!cinemeta.canFind(kind: .movie, filters: Filters(years: .y2020s), sort: .popular))
        #expect(!cinemeta.canFind(kind: .movie, filters: Filters(), sort: .topRated))
        #expect(!cinemeta.canFind(kind: .movie, filters: Filters(genre: .reality), sort: .popular))
    }
}

@Suite struct TmdbBrowseTests {
    let server = StubServer()
    let page = #"{"page":2,"total_pages":3,"results":[{"id":1,"name":"One","first_air_date":"2020-01-01","poster_path":"/a.jpg"}]}"#

    @Test func aGenrePageAsksDiscoverWithItsGenreOrderAndPage() async throws {
        let tmdb = Tmdb(token: { "token" }, base: server.url())
        server.reply(page)
        let result = try await tmdb.browse(category: .ofGenre(.crime), kind: .series, sort: .topRated, page: 2)
        #expect(result.items.map(\.id) == ["tmdb:tv:1"])
        #expect(result.more)
        let url = server.takeRequest()
        #expect(url.path == "/discover/tv")
        #expect(url.query("with_genres") == "80")
        #expect(url.query("sort_by") == "vote_average.desc")
        #expect(url.query("vote_count.gte") == "200")
        #expect(url.query("page") == "2")
    }

    @Test func regionsFilterByLanguageOrCountryAndNewestIsOutAlready() async throws {
        let tmdb = Tmdb(token: { "token" }, base: server.url())
        server.reply(#"{"total_pages":1,"results":[]}"#)
        let last = try await tmdb.browse(category: .ofRegion(.indian), kind: .movie, sort: .newest, page: 1)
        #expect(!last.more)
        let indian = server.takeRequest()
        #expect(indian.query("with_origin_country") == "IN")
        #expect(indian.query("sort_by") == "primary_release_date.desc")
        #expect(indian.query("primary_release_date.lte")?.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil)

        server.reply(#"{"total_pages":1,"results":[]}"#)
        _ = try await tmdb.browse(category: .ofRegion(.anime), kind: .series, sort: .popular, page: 1)
        let anime = server.takeRequest()
        #expect(anime.query("with_original_language") == "ja")
        #expect(anime.query("with_genres") == "16")
    }

    @Test func aTokenTmdbTurnsDownLeavesItsRowsOutUntilTheTokenChanges() async throws {
        let current = Locked("0123456789abcdef0123456789abcdef")
        let tmdb = Tmdb(token: { current.current }, base: server.url())
        #expect(tmdb.active && tmdb.offers(.trending))
        server.reply(401, #"{"success":false,"status_code":7}"#)
        await #expect(throws: ProviderException.credentialRejected(service: "TMDB")) { try await tmdb.check() }
        #expect(!tmdb.active && !tmdb.offers(.trending))
        current.withLock { $0 = "eyJ.new.token" }
        #expect(tmdb.active)
        server.reply(#"{"success":true}"#)
        try await tmdb.check()
        #expect(tmdb.active)
    }

    @Test func whatItCanListDependsOnTheGenreAndTheToken() {
        let tmdb = Tmdb(token: { "token" }, base: server.url())
        #expect(tmdb.sorts(category: .ofGenre(.thriller), kind: .movie) == Sort.allCases)
        // TMDB has no Thriller genre for TV.
        #expect(tmdb.sorts(category: .ofGenre(.thriller), kind: .series).isEmpty)
        #expect(tmdb.sorts(category: .person(id: 1, name: "Someone"), kind: .movie) == [.popular])
        #expect(Tmdb(token: { nil }, base: server.url()).sorts(category: .ofGenre(.crime), kind: .movie).isEmpty)
    }

    @Test func aPersonsShowsPutRealRolesFirstAndLeaveOutTalkShowsAndPlayingThemselves() async throws {
        let tmdb = Tmdb(token: { "token" }, base: server.url())
        server.reply(
            """
            {"cast":[
              {"id":1,"media_type":"tv","name":"Guest Spot","episode_count":1,"popularity":900,"poster_path":"/1.jpg"},
              {"id":2,"media_type":"tv","name":"Main Role","episode_count":8,"popularity":50,"poster_path":"/2.jpg"},
              {"id":3,"media_type":"tv","name":"Late Show","episode_count":4,"popularity":500,"genre_ids":[10767]},
              {"id":4,"media_type":"tv","name":"Awards","episode_count":3,"popularity":400,"character":"Self - Presenter"},
              {"id":5,"media_type":"movie","title":"A Film","order":0,"popularity":100}
            ],"crew":[]}
            """
        )
        let shows = try await tmdb.browse(category: .person(id: 9, name: "Someone"), kind: .series, sort: .popular, page: 1)
        #expect(shows.items.map(\.name) == ["Main Role", "Guest Spot"])
        #expect(!shows.more)
        #expect(server.takeRequest().path == "/person/9/combined_credits")
    }
}

@Suite struct TmdbDetailTests {
    let server = StubServer()
    let show = #"""
        {"id":7,"name":"Show","imdb_id":null,"external_ids":{"imdb_id":"tt1234567"},
        "seasons":[{"season_number":1,"episode_count":2},{"season_number":2,"episode_count":1},{"season_number":3,"episode_count":0}]}
        """#

    private static func seasons(_ show: String) -> @Sendable (Recorded) -> (Int, String) {
        { r in
            switch r.path {
            case "/tv/7": return (200, show)
            case "/tv/7/season/1": return (200, #"{"episodes":[{"episode_number":1,"name":"One"},{"episode_number":2,"name":"Two"}]}"#)
            case "/tv/7/season/2": return (200, #"{"episodes":[{"episode_number":1,"name":"Three"}]}"#)
            default: return (200, "{}")
            }
        }
    }

    @Test func detailWithoutEpisodesIsOneRequestAndEpisodesLoadOnlyTheSeasons() async throws {
        let tmdb = Tmdb(token: { "token" }, base: server.url())
        let ref = TitleRef(id: "tmdb:tv:7", kind: .series, name: "Show")
        server.reply(show)
        let d = try #require(try await tmdb.detail(ref, episodes: false))
        #expect(d.ref.id == "tt1234567")
        #expect(d.episodes.isEmpty)
        #expect(server.requestCount == 1)

        // Seasons load in parallel, so each reply goes by path rather than by order.
        server.dispatcher = Self.seasons(show)
        let episodes = try await tmdb.episodes(ref)
        #expect(Set(episodes.map { Pair(a: $0.season, b: $0.episode) }) == [Pair(a: 1, b: 1), Pair(a: 1, b: 2), Pair(a: 2, b: 1)])
        // Two season requests; the title itself isn't asked for again, and the empty season is skipped.
        #expect(server.requestCount == 3)
        let paths = (0..<3).map { _ in server.takeRequest().path }
        #expect(paths[0] == "/tv/7")
        #expect(Set(paths.dropFirst()) == ["/tv/7/season/1", "/tv/7/season/2"])
    }

    @Test func aTitleOpenedByItsTmdbIdNeedsNoLookupForItsCast() async throws {
        let tmdb = Tmdb(token: { "token" }, base: server.url())
        server.reply(show)
        let d = try #require(try await tmdb.detail(TitleRef(id: "tmdb:tv:7", kind: .series, name: "Show"), episodes: false))
        #expect(d.ref.id == "tt1234567")
        // The page goes on under the IMDb ID the detail call learned: no find/ request for it.
        server.reply(#"{"cast":[{"name":"P1","character":"R1","order":0}]}"#)
        #expect(try await tmdb.cast(d.ref).map(\.name) == ["P1"])
        #expect((0..<2).map { _ in server.takeRequest().path } == ["/tv/7", "/tv/7/credits"])
    }

    @Test func oneSeasonIsOneRequestAndTheWholeShowLaterReusesIt() async throws {
        let tmdb = Tmdb(token: { "token" }, base: server.url())
        let ref = TitleRef(id: "tmdb:tv:7", kind: .series, name: "Show")
        server.dispatcher = Self.seasons(show)
        _ = try await tmdb.detail(ref, episodes: false)
        let second = try await tmdb.episodes(ref, seasons: [2])
        #expect(second.map { Pair(a: $0.season, b: $0.episode) } == [Pair(a: 2, b: 1)])
        #expect([server.takeRequest().path, server.takeRequest().path] == ["/tv/7", "/tv/7/season/2"])

        // The whole show asks only for the season it doesn't have yet.
        let all = try await tmdb.episodes(ref)
        #expect(Set(all.map { Pair(a: $0.season, b: $0.episode) }) == [Pair(a: 1, b: 1), Pair(a: 1, b: 2), Pair(a: 2, b: 1)])
        #expect(server.requestCount == 3)
        #expect(server.takeRequest().path == "/tv/7/season/1")
    }

    @Test func theTrailerIsAnOfficialYouTubeTrailerBeforeATeaser() {
        let videos = json(
            #"""
            [{"site":"Vimeo","type":"Trailer","key":"abcdefghijk","official":true},
             {"site":"YouTube","type":"Teaser","key":"teaser00001","official":true},
             {"site":"YouTube","type":"Trailer","key":"fanmade0001","official":false},
             {"site":"YouTube","type":"Trailer","key":"official001","official":true},
             {"site":"YouTube","type":"Trailer","key":"bad key!","official":true}]
            """#
        ).arr()!
        #expect(Tmdb.trailer(videos) == "official001")
        #expect(Tmdb.trailer(videos.filter { Optional($0)["type"].text() == "Teaser" }) == "teaser00001")
        #expect(Tmdb.trailer([]) == nil)
    }

    @Test func castComesInBillingOrderUpToTwelveAndOnlyWhenAsked() async throws {
        let tmdb = Tmdb(token: { "token" }, base: server.url())
        let ref = TitleRef(id: "tmdb:movie:9", kind: .movie, name: "Film")
        let people = (1...15).reversed().map { #"{"name":"P\#($0)","character":"R\#($0)","order":\#($0),"profile_path":"/p\#($0).jpg"}"# }.joined(separator: ",")
        server.reply(#"{"cast":[\#(people)]}"#)
        let cast = try await tmdb.cast(ref)
        #expect(cast.count == 12)
        #expect(cast.first?.name == "P1")
        #expect(cast.first?.role == "R1")
        #expect(cast.first?.photo == "https://image.tmdb.org/t/p/w185/p1.jpg")
        #expect(server.takeRequest().path == "/movie/9/credits")
    }

    @Test func moreLikeThisFallsBackToSimilarWhenThereAreNoRecommendations() async throws {
        let tmdb = Tmdb(token: { "token" }, base: server.url())
        let ref = TitleRef(id: "tmdb:tv:7", kind: .series, name: "Show")
        server.reply(#"{"results":[]}"#)
        server.reply(#"{"results":[{"id":8,"name":"Other","first_air_date":"2020-01-01"}]}"#)
        let similar = try await tmdb.similar(ref)
        #expect(similar.map(\.id) == ["tmdb:tv:8"])
        #expect([server.takeRequest().path, server.takeRequest().path] == ["/tv/7/recommendations", "/tv/7/similar"])
    }

    @Test func detailCarriesTheReleaseDayAndOriginalLanguage() async throws {
        let tmdb = Tmdb(token: { "token" }, base: server.url())
        server.reply(#"{"id":8,"title":"Le Bossu","imdb_id":"tt7654321","release_date":"2027-02-03","original_language":"FR"}"#)
        let d = try #require(try await tmdb.detail(TitleRef(id: "tmdb:movie:8", kind: .movie, name: "Le Bossu"), episodes: false))
        #expect(d.ref.released == "2027-02-03")
        #expect(d.originalLanguage == "fr")
        #expect(d.ownLanguage == "fr")
    }

    @Test func theTokenTravelsAsABearerHeader() async throws {
        let tmdb = Tmdb(token: { "abc" }, base: server.url())
        server.reply(#"{"success":true}"#)
        try await tmdb.check()
        let r = server.takeRequest()
        #expect(r.headers["Authorization"] == "Bearer abc")
        #expect(r.query("language") == "en-US")
    }
}

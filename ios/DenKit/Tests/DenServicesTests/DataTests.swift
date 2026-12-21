// Ported from android/app/src/test/java/com/brionmario/den/data/ BoundedCacheTest.kt,
// ContinueShareTest.kt, MergeDetailTest.kt, RecentSearchesTest.kt, SuggestTest.kt and
// TasteTest.kt at 5570daf.
import Foundation
import DenCore
@testable import DenServices
import Testing

@Suite struct BoundedCacheTests {
    @Test func keepsOnlyTheMostRecentEntries() {
        let cache = BoundedCache<String, Int>(max: 3)
        cache["a"] = 1
        cache["b"] = 2
        cache["c"] = 3
        cache["d"] = 4
        #expect(cache.size == 3)
        #expect(cache["a"] == nil)
        #expect(cache["d"] == 4)
    }

    @Test func readingAnEntryKeepsItLonger() {
        let cache = BoundedCache<String, Int>(max: 2)
        cache["a"] = 1
        cache["b"] = 2
        #expect(cache["a"] == 1)
        cache["c"] = 3
        #expect(cache.containsKey("a"))
        #expect(!cache.containsKey("b"))
    }

    @Test func getOrPutMakesAValueOnce() {
        let cache = BoundedCache<String, Int>(max: 2)
        var made = 0
        #expect(cache.getOrPut("k") { made += 1; return 7 } == 7)
        #expect(cache.getOrPut("k") { made += 1; return 8 } == 7)
        #expect(made == 1)
    }

    @Test func replacingAnEntryDoesNotGrowTheCache() {
        let cache = BoundedCache<String, Int>(max: 2)
        cache["a"] = 1
        cache["a"] = 2
        cache["b"] = 3
        #expect(cache.size == 2)
        #expect(cache["a"] == 2)
    }
}

@Suite struct ContinueShareTests {
    let show = TitleRef(id: "tt0903747", kind: .series, name: "A show", poster: "https://img/p.jpg", year: "2008")
    let movie = TitleRef(id: "tt0017136", kind: .movie, name: "A movie")

    var data: LibraryData {
        LibraryData(
            progress: [
                "tt0903747:2:3": WatchProgress(positionMs: 600_000, durationMs: 2_400_000, watched: false, updatedAt: 50),
                "tt0903747:2:2": WatchProgress(positionMs: 2_300_000, durationMs: 2_400_000, watched: true, updatedAt: 40),
                "tt0017136": WatchProgress(positionMs: 60_000, durationMs: 6_000_000, watched: false, updatedAt: 70),
            ],
            recent: [movie, show]
        )
    }

    @Test func rowsAreNewestFirstWithTheEpisodeToResume() {
        let rows = data.continueRows()
        #expect(rows.map(\.title.id) == ["tt0017136", "tt0903747"])
        let episode = rows[1]
        #expect(episode.season == 2)
        #expect(episode.episode == 3)
        #expect(episode.positionMs == 600_000)
        #expect(episode.durationMs == 2_400_000)
        #expect(episode.updatedAt == 50)
        #expect(episode.link == "den://play/tt0903747?kind=series&s=2&e=3")
    }

    @Test func onlyImdbTitlesGetABackdrop() {
        let rows = data.continueRows()
        #expect(rows[1].backdrop == "https://images.metahub.space/background/medium/tt0903747/img")
        let other = LibraryData(progress: ["kitsu42": WatchProgress(positionMs: 1, durationMs: 10, updatedAt: 1)], recent: [TitleRef(id: "kitsu42", kind: .series, name: "Other")])
        #expect(other.continueRows().count == 1)
        #expect(other.continueRows()[0].backdrop == nil)
    }

    @Test func hiddenTitlesAreLeftOut() {
        var d = data
        d.hiddenFromContinue = ["tt0903747"]
        #expect(d.continueRows().map(\.title.id) == ["tt0017136"])
    }

    @Test func aLinkReadsBackAsItWasWritten() {
        let series = ResumeLink(id: "tt0903747", kind: .series, season: 2, episode: 3)
        #expect(ResumeLink.parse(series.description) == series)
        let film = ResumeLink(id: "tmdb:movie:123", kind: .movie)
        #expect(film.description == "den://play/tmdb%3Amovie%3A123?kind=movie")
        #expect(ResumeLink.parse(film.description) == film)
    }

    @Test func otherLinksAreRefused() {
        #expect(ResumeLink.parse(nil) == nil)
        #expect(ResumeLink.parse("https://play/tt1?kind=movie") == nil)
        #expect(ResumeLink.parse("den://other/tt1?kind=movie") == nil)
        #expect(ResumeLink.parse("den://play/tt1") == nil)
        #expect(ResumeLink.parse("den://play/tt1?kind=game") == nil)
        #expect(ResumeLink.parse("den://play/?kind=movie") == nil)
        #expect(ResumeLink.parse("den://play/a/b?kind=movie") == nil)
    }

    @Test func aSeriesLinkWithoutAnEpisodeOpensTheTitle() {
        #expect(ResumeLink.parse("den://play/tt1?kind=series&s=x") == ResumeLink(id: "tt1", kind: .series))
    }

    @Test func titlesAreFoundAnywhereTheLibraryKnowsThem() {
        #expect(data.knownTitle("tt0903747") == show)
        #expect(data.knownTitle("tt9") == nil)
    }
}

/** A provider that answers from memory; [splitEpisodes] mimics TMDB, which loads them separately. */
private final class Fake: MetadataSource, @unchecked Sendable {
    let name: String
    let active = true
    private let stored: TitleDetail?
    private let splitEpisodes: Bool
    private let fails: Bool
    private let log = Locked<[String]>([])
    var calls: [String] { log.current }

    init(_ name: String, _ detail: TitleDetail?, splitEpisodes: Bool = false, fails: Bool = false) {
        self.name = name
        stored = detail
        self.splitEpisodes = splitEpisodes
        self.fails = fails
    }

    func popular(kind: Kind, page: Int) async throws -> [TitleRef] { [] }
    func genre(kind: Kind, genre: Genre) async throws -> [TitleRef] { [] }
    func search(kind: Kind, query: String) async throws -> [TitleRef] { [] }

    func detail(_ ref: TitleRef, episodes: Bool) async throws -> TitleDetail? {
        log.withLock { $0.append("detail(episodes=\(episodes))") }
        if fails { throw ProviderException.network }
        guard var d = stored else { return nil }
        if splitEpisodes && !episodes { d.episodes = [] }
        return d
    }

    func episodes(_ ref: TitleRef) async throws -> [EpisodeInfo] {
        log.withLock { $0.append("episodes") }
        return stored?.episodes ?? []
    }

    func episodes(_ ref: TitleRef, seasons: Set<Int>) async throws -> [EpisodeInfo] {
        log.withLock { $0.append("episodes(\(seasons.sorted()))") }
        return (stored?.episodes ?? []).filter { seasons.contains($0.season) }
    }
}

@Suite struct MergeDetailTests {
    let ref = TitleRef(id: "tt1234567", kind: .series, name: "Show")
    func ep(_ s: Int, _ e: Int) -> EpisodeInfo { EpisodeInfo(season: s, episode: e, title: "E\(e)") }

    @Test func cinemetaAloneGivesItsPageFirstAndNeedsNoMoreRequests() async throws {
        let cinemeta = Fake("Cinemeta", TitleDetail(ref: ref, description: "story", episodes: [ep(1, 1)], sources: ["Cinemeta"]))
        let firsts = Locked<[TitleDetail]>([])
        let d = try await mergeDetail([cinemeta], ref, primaryName: "Cinemeta") { f in firsts.withLock { $0.append(f) } }
        #expect(firsts.current.count == 1)
        #expect(d.episodes == [ep(1, 1)])
        #expect(d.sources == ["Cinemeta"])
        #expect(cinemeta.calls == ["detail(episodes=false)"])
    }

    @Test func tmdbFillsMissingFieldsWithoutLoadingItsSeasonsWhenCinemetaHasEpisodes() async throws {
        let cinemeta = Fake("Cinemeta", TitleDetail(ref: ref, episodes: [ep(1, 1)], sources: ["Cinemeta"]))
        let tmdb = Fake("TMDB", TitleDetail(ref: ref, background: "b.jpg", rating: "TMDB 8.0", episodes: [ep(1, 1), ep(1, 2)], sources: ["TMDB"]), splitEpisodes: true)
        let d = try await mergeDetail([cinemeta, tmdb], ref, primaryName: "Cinemeta")
        #expect(d.background == "b.jpg")
        #expect(d.rating == "TMDB 8.0")
        #expect(d.episodes == [ep(1, 1)])
        #expect(d.sources == ["Cinemeta", "TMDB"])
        #expect(tmdb.calls == ["detail(episodes=false)"])
    }

    @Test func tmdbFirstShowsItsPageBeforeEpisodesAndKeepsItsOwnEpisodes() async throws {
        let tmdb = Fake("TMDB", TitleDetail(ref: ref, episodes: [ep(1, 1), ep(1, 2)], sources: ["TMDB"]), splitEpisodes: true)
        let cinemeta = Fake("Cinemeta", TitleDetail(ref: ref, episodes: [ep(1, 1)], sources: ["Cinemeta"]))
        let first = Locked<TitleDetail?>(nil)
        let d = try await mergeDetail([tmdb, cinemeta], ref, primaryName: "TMDB") { f in first.withLock { $0 = f } }
        #expect(first.current?.episodes.isEmpty == true)
        #expect(d.episodes == [ep(1, 1), ep(1, 2)])
        #expect(tmdb.calls == ["detail(episodes=false)", "episodes"])
    }

    @Test func askingForOneSeasonLoadsOnlyThatSeason() async throws {
        let tmdb = Fake("TMDB", TitleDetail(ref: ref, episodes: [ep(1, 1), ep(2, 1), ep(2, 2), ep(3, 1)], sources: ["TMDB"]), splitEpisodes: true)
        let d = try await mergeDetail([tmdb], ref, primaryName: "TMDB", seasons: [2])
        #expect(d.episodes == [ep(2, 1), ep(2, 2)])
        #expect(tmdb.calls == ["detail(episodes=false)", "episodes([2])"])
    }

    @Test func aFailingPrimaryFallsBackToTheNextProvider() async throws {
        let tmdb = Fake("TMDB", nil, fails: true)
        let cinemeta = Fake("Cinemeta", TitleDetail(ref: ref, episodes: [ep(1, 1)], sources: ["Cinemeta"]))
        let d = try await mergeDetail([tmdb, cinemeta], ref, primaryName: "TMDB")
        #expect(d.sources == ["Cinemeta"])
        #expect(d.episodes == [ep(1, 1)])
        #expect(d.background == nil)
    }

    @Test func noProviderKnowingTheTitleIsAnError() async {
        await #expect(throws: ProviderException.service(service: "Cinemeta", detail: "this title wasn't found")) {
            try await mergeDetail([Fake("Cinemeta", nil)], ref, primaryName: "Cinemeta")
        }
    }

    @Test func bothRatingsShowWithImdbFirstWhicheverProviderLeads() async throws {
        let tmdb = Fake("TMDB", TitleDetail(ref: ref, rating: "TMDB 7.5", sources: ["TMDB"]))
        let cinemeta = Fake("Cinemeta", TitleDetail(ref: ref, rating: "IMDb 7.8", sources: ["Cinemeta"]))
        #expect(try await mergeDetail([tmdb, cinemeta], ref, primaryName: "TMDB").rating == "IMDb 7.8 · TMDB 7.5")
        #expect(try await mergeDetail([cinemeta, tmdb], ref, primaryName: "Cinemeta").rating == "IMDb 7.8 · TMDB 7.5")
        #expect(joinRatings(nil, "IMDb 7.8", "IMDb 7.8") == "IMDb 7.8")
        #expect(joinRatings(nil, nil) == nil)
    }
}

@Suite struct RecentSearchesTests {
    @Test func newestFirstWithoutRepeatsAndAtMostEight() {
        var list: [String] = []
        for q in ["dune", "from", "Dune"] { list = RecentSearches.remember(list, q) }
        #expect(list == ["Dune", "from"])
        for i in 1...10 { list = RecentSearches.remember(list, "q\(i)") }
        #expect(list.count == RecentSearches.MAX)
        #expect(list.first == "q10")
    }

    @Test func searchesAreSavedAndReadBack() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let recent = RecentSearches(dir: dir)
        recent.add(" dune ")
        recent.add("x")
        #expect(recent.state == ["dune"])
        #expect(RecentSearches(dir: dir).state == ["dune"])
    }
}

@Suite struct SuggestTests {
    func t(_ id: String, _ name: String, _ kind: Kind = .movie) -> TitleRef { TitleRef(id: id, kind: kind, name: name) }
    func p(_ id: String, _ name: String, _ kind: Kind = .movie) -> TitleRef {
        TitleRef(id: id, kind: kind, name: name, poster: "https://image.tmdb.org/t/p/w500/\(id).jpg")
    }

    let both: [Kind] = [.series, .movie]
    var kinds: [(DenCore.Category, [Kind])] {
        [
            (.ofGenre(.crime), both),
            (.ofGenre(.comedy), both),
            (.ofGenre(.drama), both),
            (.ofGenre(.sciFi), both),
            (.ofGenre(.reality), [.series]),
            (.ofRegion(.korean), both),
        ]
    }

    func category(_ s: Suggestion) -> DenCore.Category? {
        if case .ofCategory(let c, _) = s { return c }
        return nil
    }

    @Test func exactThenStartingNamesComeFirstThenShowsAndMoviesTakeTurns() {
        let movies = [p("m1", "El Camino: A Breaking Bad Movie"), p("m2", "Breaking Bad: The Movie"), p("m3", "Bad Boys")]
        let shows = [p("s1", "Breaking Bad", .series), p("s2", "Breaking Point", .series)]
        #expect(mergeResults(movies, shows, query: "breaking bad").map(\.id) == ["s1", "m2", "m1", "s2", "m3"])
        let cri = mergeResults([p("m1", "Criminal")], [p("s1", "Le Cri", .series), p("s2", "Cri Cri", .series)], query: "cri")
        #expect(cri.map(\.id) == ["m1", "s2", "s1"])
    }

    @Test func titlesWithoutAPosterAreLeftOutUnlessTheyAreTheNameSearched() {
        let merged = mergeResults([t("m1", "Le Cri"), t("m2", "Cri"), p("m3", "Criminal")], [], query: "cri")
        #expect(merged.map(\.id) == ["m2", "m3"])
        #expect(matchTier("Breaking Bad", "breaking bad") == 0)
        #expect(matchTier("The Bear", "bear") == 0)
        #expect(matchTier("Breaking Bad", "brea") == 1)
        #expect(matchTier("The Sopranos", "sop") == 1)
        #expect(matchTier("Better Call Saul", "saul") == 2)
        #expect(matchTier("Dune", "bad") == 3)
    }

    @Test func aCategoryWordGivesShowsAndMoviesAndAKindWordPicksOne() {
        #expect(categoriesFor("cri", kinds: kinds) == [.ofCategory(.ofGenre(.crime), .series), .ofCategory(.ofGenre(.crime), .movie)])
        #expect(categoriesFor("crime mov", kinds: kinds) == [.ofCategory(.ofGenre(.crime), .movie)])
        #expect(categoriesFor("comedy series", kinds: kinds) == [.ofCategory(.ofGenre(.comedy), .series)])
        // Reality has only shows.
        #expect(categoriesFor("reality", kinds: kinds) == [.ofCategory(.ofGenre(.reality), .series)])
        // Other words people use.
        #expect(categoriesFor("science fic", kinds: kinds).first.flatMap(category) == .ofGenre(.sciFi))
        #expect(categoriesFor("kdrama", kinds: kinds).first.flatMap(category) == .ofRegion(.korean))
        // "drama" is Drama, not Korean by way of "k-drama".
        #expect(Set(categoriesFor("drama", kinds: kinds).compactMap(category)) == [.ofGenre(.drama)])
        #expect(categoriesFor("c", kinds: kinds).isEmpty)
        #expect(categoriesFor("dune", kinds: kinds).isEmpty)
    }

    @Test func beforeTypingTheRecentSearchesAndWhileTypingRecentCategoriesPeopleThenTitles() {
        let recent = ["criminal", "the bear", "crime"]
        #expect(suggestions("", recent: recent, kinds: kinds, titles: [], people: []) == recent.map { .recent($0) })

        let person = DenCore.Category.person(id: 1, name: "Cristin Milioti")
        let titles = [t("s1", "Criminal Minds", .series), t("m1", "Dune"), t("m2", "Crimson Peak"), t("m3", "Critters"), t("m4", "Crisis")]
        let list = suggestions("cri", recent: recent, kinds: kinds, titles: titles, people: [person, .person(id: 2, name: "Someone Else")])
        #expect(
            list == [
                .recent("criminal"),
                .recent("crime"),
                .ofCategory(.ofGenre(.crime), .series),
                .ofCategory(.ofGenre(.crime), .movie),
                .person(person),
                .title(titles[0]),
                .title(titles[2]),
                .title(titles[3]),
            ]
        )
        // The query itself isn't suggested back.
        #expect(!suggestions("crime", recent: recent, kinds: kinds, titles: [], people: []).contains(.recent("crime")))
    }
}

@Suite struct TasteTests {
    func watched(_ titles: [(TitleRef, [Genre])]) -> LibraryData {
        var genres: [String: [String]] = [:]
        for (t, g) in titles { genres[t.id] = g.map(\.name) }
        return LibraryData(history: titles.enumerated().map { HistoryEntry(title: $0.element.0, at: 1000 - $0.offset) }, genres: genres)
    }

    @Test func withoutHistoryCrimeShowsAndComedyMovies() {
        #expect(LibraryData().genreRows() == [GenreRow(genre: .crime, kind: .series), GenreRow(genre: .comedy, kind: .movie)])
        #expect(GenreRow(genre: .crime, kind: .series).title == "Crime shows")
    }

    @Test func mostWatchedGenresLatelyWithDramaCountingLess() {
        let data = watched([
            (TitleRef(id: "a", kind: .series, name: "A"), [.drama, .mystery]),
            (TitleRef(id: "b", kind: .series, name: "B"), [.drama, .mystery]),
            (TitleRef(id: "c", kind: .movie, name: "C"), [.drama, .action]),
            // Thriller has no TV row, so a thriller show adds nothing.
            (TitleRef(id: "d", kind: .series, name: "D"), [.thriller]),
        ])
        #expect(data.genreRows() == [GenreRow(genre: .mystery, kind: .series), GenreRow(genre: .action, kind: .movie)])
    }

    @Test func oneGenreFilledUpWithADefaultThatIsNotTheSameGenre() {
        let data = watched([(TitleRef(id: "a", kind: .series, name: "A"), [.crime])])
        #expect(data.genreRows() == [GenreRow(genre: .crime, kind: .series), GenreRow(genre: .comedy, kind: .movie)])
    }
}

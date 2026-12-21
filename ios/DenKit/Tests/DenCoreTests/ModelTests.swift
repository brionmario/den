// Ported from android/.../test/.../model/*Test.kt at 5570daf.

import XCTest
@testable import DenCore

final class EpisodeAfterTest: XCTestCase {
    private func detail(_ eps: (Int, Int)...) -> TitleDetail {
        TitleDetail(
            ref: TitleRef(id: "tt0000001", kind: .series, name: "Show"),
            episodes: eps.map { EpisodeInfo(season: $0.0, episode: $0.1, title: "S\($0.0)E\($0.1)") }
        )
    }

    private func pair(_ e: EpisodeInfo?) -> [Int]? { e.map { [$0.season, $0.episode] } }

    func testFollowsTheRealListAcrossGapsAndAbsoluteNumbering() {
        let d = detail((1, 1), (1, 2), (1, 4), (2, 13), (2, 14), (0, 1))
        XCTAssertEqual([1, 4], pair(d.episodeAfter(1, 2)))
        XCTAssertEqual([2, 13], pair(d.episodeAfter(1, 4)))
        XCTAssertEqual([2, 14], pair(d.episodeAfter(2, 13)))
        XCTAssertNil(d.episodeAfter(2, 14))
        XCTAssertNil(d.episodeAfter(0, 1))
    }
}

final class FiltersTest: XCTestCase {
    func testYearsCoverWholeDecadesAndTheYearsBeforeAndNow() {
        XCTAssertTrue(Years.y2010s.range(2026) == ("2010-01-01", "2019-12-31"))
        XCTAssertTrue(Years.thisYear.range(2026) == ("2026-01-01", "2026-12-31"))
        XCTAssertTrue(Years.lastYear.range(2026) == ("2025-01-01", "2025-12-31"))
        XCTAssertTrue(Years.before1980.range(2026) == (nil, "1979-12-31"))
        XCTAssertTrue(Years.all.range(2026) == (nil, nil))
    }

    func testSummaryReadsAsOneLine() {
        XCTAssertEqual("All genres", Filters().summary)
        XCTAssertEqual(
            "Crime, in Korean, from the 2010s, rated 7+",
            Filters(genre: .crime, years: .y2010s, rating: .seven, origin: .korean).summary
        )
        XCTAssertEqual("All genres, made in India", Filters(origin: .india).summary)
    }

    func testKeysRoundTripAndBadOnesAreRefused() {
        let f = Filters(genre: .sciFi, years: .before1980, rating: .eight, origin: .sriLanka)
        XCTAssertEqual(f, Filters.parse(f.key))
        XCTAssertEqual(Filters(), Filters.parse(Filters().key))
        XCTAssertNil(Filters.parse("Nope|All|All|All"))
        XCTAssertNil(Filters.parse("only|three|parts"))
    }

    func testTilesStartWithTheirOwnFilters() {
        XCTAssertEqual(Filters(), Filters.of(.all))
        XCTAssertEqual(Filters(genre: .crime), Filters.of(.ofGenre(.crime)))
        XCTAssertEqual(Filters(genre: .animation, origin: .japanese), Filters.of(.ofRegion(.anime)))
        XCTAssertNil(Filters.of(.person(id: 1, name: "Someone")))
        XCTAssertEqual(Category.tiles.first, .all)
        XCTAssertEqual(Category.all, Category.parse("all"))
    }

    // Swift-only: keys use the Kotlin enum names, so routes and saved filters match the Android app.
    func testKeysUseTheKotlinNames() {
        XCTAssertEqual("SciFi|Before1980|Eight|SriLanka", Filters(genre: .sciFi, years: .before1980, rating: .eight, origin: .sriLanka).key)
        XCTAssertEqual("g:SciFi", Category.ofGenre(.sciFi).key)
        XCTAssertEqual(.ofRegion(.anime), Category.parse("r:Anime"))
        XCTAssertEqual(17, Category.tiles.count)
    }
}

final class ReleaseTest: XCTestCase {
    private func movie(_ released: String? = nil, year: String? = nil) -> TitleRef {
        TitleRef(id: "tt1", kind: .movie, name: "A film", year: year, released: released)
    }

    func testReadsBothProviderDateShapes() {
        XCTAssertEqual("2026-12-18", Release.date("2026-12-18T00:00:00.000Z"))
        XCTAssertEqual("2026-12-18", Release.date("2026-12-18"))
        XCTAssertNil(Release.date("2026"))
        XCTAssertNil(Release.date(""))
        XCTAssertNil(Release.date(nil))
    }

    func testALaterDateIsNotOutYet() {
        XCTAssertTrue(Release.notOutYet(movie("2026-12-18T00:00:00.000Z"), "2026-12-07"))
        XCTAssertFalse(Release.notOutYet(movie("2026-12-07"), "2026-12-07"))
        XCTAssertFalse(Release.notOutYet(movie("2026-03-01"), "2026-12-07"))
    }

    func testWithoutADateOnlyALaterYearCounts() {
        XCTAssertTrue(Release.notOutYet(movie(year: "2027"), "2026-12-07"))
        XCTAssertFalse(Release.notOutYet(movie(year: "2026"), "2026-12-07"))
        // A series' year range starts with the year it began.
        XCTAssertFalse(Release.notOutYet(movie(year: "2019–2024"), "2026-12-07"))
        XCTAssertFalse(Release.notOutYet(movie(), "2026-12-07"))
    }

    func testTheDateWinsOverTheYear() {
        XCTAssertFalse(Release.notOutYet(movie("2026-11-01", year: "2027"), "2026-12-07"))
    }

    func testFormatsDays() {
        XCTAssertEqual("18 Dec", Release.shortDay("2026-12-18T00:00:00.000Z"))
        XCTAssertEqual("18 Dec 2026", Release.fullDay("2026-12-18"))
        XCTAssertNil(Release.fullDay("2026-13-40"))
        XCTAssertNil(Release.shortDay(nil))
    }

    // Swift-only: today is a date and is kept for a minute.
    func testTodayIsADay() {
        let now = 1_765_000_000_000
        XCTAssertNotNil(Release.date(Release.today(now)))
        XCTAssertEqual(Release.today(now), Release.today(now + 1_000))
    }
}

private let MIN = 60_000

final class SkipRuleTest: XCTestCase {
    private let duration = 45 * MIN
    private let intro = Segment(kind: .intro, startMs: 60_000, endMs: 110_000)
    private let credits = Segment(kind: .credits, startMs: 43 * MIN, endMs: 45 * MIN)

    func testKeepsTimesThatFitTheFile() {
        XCTAssertEqual([intro, credits], SkipRule.usable([credits, intro], duration))
    }

    func testDropsTimesThatDoNotFitTheFile() {
        let odd = [
            Segment(kind: .intro, startMs: 50 * MIN, endMs: 51 * MIN), // past the end
            Segment(kind: .intro, startMs: 30 * MIN, endMs: 31 * MIN), // intro in the second half
            Segment(kind: .recap, startMs: 0, endMs: 2_000), // too short
            Segment(kind: .credits, startMs: 20 * MIN, endMs: 45 * MIN), // credits in the first half
            Segment(kind: .credits, startMs: 25 * MIN, endMs: 45 * MIN), // more than 15 minutes from the end
        ]
        XCTAssertEqual([], SkipRule.usable(odd, duration))
        XCTAssertEqual([], SkipRule.usable([intro], 0))
    }

    func testCreditsRunningPastTheFileEndAtItsEnd() {
        let long = Segment(kind: .credits, startMs: 44 * MIN, endMs: 47 * MIN)
        XCTAssertEqual([Segment(kind: .credits, startMs: 44 * MIN, endMs: duration)], SkipRule.usable([long], duration))
    }

    func testIntroAtTheStartOfTheFileIsKept() {
        let atZero = Segment(kind: .intro, startMs: 0, endMs: 30_000)
        XCTAssertEqual(atZero, SkipRule.activeAt(SkipRule.usable([atZero], duration), 0))
    }

    func testButtonShowsDuringTheIntroButNotInItsLastMoment() {
        let usable = [intro, credits]
        XCTAssertNil(SkipRule.activeAt(usable, 59_999))
        XCTAssertEqual(intro, SkipRule.activeAt(usable, 60_000))
        XCTAssertEqual(intro, SkipRule.activeAt(usable, 110_000 - SkipRule.END_MARGIN_MS - 1))
        XCTAssertNil(SkipRule.activeAt(usable, 110_000 - SkipRule.END_MARGIN_MS))
        XCTAssertNil(SkipRule.activeAt(usable, 20 * MIN))
    }

    func testCreditsStayActiveToTheEnd() {
        let usable = [intro, credits]
        XCTAssertEqual(credits, SkipRule.activeAt(usable, 43 * MIN))
        XCTAssertEqual(credits, SkipRule.activeAt(usable, duration))
    }

    func testNextChangeIsTheNextStartOrEnd() {
        let usable = [intro, credits]
        XCTAssertEqual(60_000, SkipRule.nextChange(usable, 0))
        XCTAssertEqual(110_000 - SkipRule.END_MARGIN_MS, SkipRule.nextChange(usable, 60_000))
        XCTAssertEqual(43 * MIN, SkipRule.nextChange(usable, 2 * MIN))
        XCTAssertNil(SkipRule.nextChange(usable, 44 * MIN))
        XCTAssertNil(SkipRule.nextChange([], 0))
    }
}

final class SourceRulesTest: XCTestCase {
    func testCinemaCopiesAreRecognised() {
        for text in [
            "Torrentio\nCAM Mutiny.2026.CAM.x264",
            "Torrentio\nSCR Mutiny 2026 1080p",
            "Mutiny.2026.HDTS.x264-NoGroup",
            "Mutiny 2026 TeleSync 720p",
            "Mutiny (2026) [HDCAM] [Dual]",
            "Mutiny.2026.TC.1080p",
            "Mutiny 2026 DVDSCR",
        ] {
            XCTAssertTrue(SourceRules.isCinemaCopy(text), text)
        }
    }

    func testWordsThatOnlyContainTheMarksAreNot() {
        for text in [
            "Torrentio\n1080p Mutiny.2026.1080p.WEBRip.x265",
            "Scream.2022.2160p.WEB-DL",
            "Mutiny.2026.DTS-HD.MA.5.1.BluRay",
            "The Camera Man 2026 720p",
        ] {
            XCTAssertFalse(SourceRules.isCinemaCopy(text), text)
        }
    }

    func testTheSameReleaseUnderAnotherHashHasTheSameKey() {
        let a = SourceRules.releaseKey("Mutiny.2026.1080p.WEB-DL\n👤 40 💾 1.6 GB", 1_610_000_000)
        let b = SourceRules.releaseKey("Mutiny 2026 1080p WEB DL", 1_630_000_000)
        XCTAssertEqual(a, b)
        XCTAssertNotEqual(a, SourceRules.releaseKey("Mutiny 2026 1080p WEB DL", 2_400_000_000))
        XCTAssertNotEqual(a, SourceRules.releaseKey("Mutiny 2026 720p WEB DL", 1_610_000_000))
    }

    func testTheFilmsOwnAudioComesBeforeYours() {
        XCTAssertEqual(0, SourceRules.audioGroup(["FR"], "fr", "en"))
        XCTAssertEqual(0, SourceRules.audioGroup(["EN", "FR"], "fr", "en"))
        XCTAssertEqual(1, SourceRules.audioGroup([], "fr", "en"))
        XCTAssertEqual(2, SourceRules.audioGroup(["ES"], "fr", "en"))
        // An English film: a release naming no language is English.
        XCTAssertEqual(0, SourceRules.audioGroup([], "en", "en"))
        XCTAssertEqual(2, SourceRules.audioGroup(["ES"], "en", nil))
        XCTAssertEqual(2, SourceRules.audioGroup(["ES"], nil, nil))
    }

    private struct S: Equatable {
        let q: String
        let seeders: Int?
        init(_ q: String, _ seeders: Int?) {
            self.q = q
            self.seeders = seeders
        }
    }

    func testShortListKeepsTheTopFewOfEachQualityInOrder() {
        let ordered = [S("4K", 10), S("4K", 9), S("4K", 1), S("4K", 8), S("4K", 7), S("4K", 6), S("1080p", nil), S("1080p", 3)]
        let short = SourceRules.shortList(ordered, { $0.q }, { $0.seeders }, perQuality: 3)
        XCTAssertEqual([S("4K", 10), S("4K", 9), S("4K", 8), S("1080p", nil), S("1080p", 3)], short)
    }

    func testCountryGivesTheMainLanguage() {
        XCTAssertEqual("fr", SourceRules.countryLanguage("France, Belgium"))
        XCTAssertEqual("en", SourceRules.countryLanguage("United States"))
        XCTAssertNil(SourceRules.countryLanguage("India"))
        XCTAssertNil(SourceRules.countryLanguage(nil))
    }

    func testAReleaseThatNamesNoLanguageIsEnglish() {
        XCTAssertEqual(["EN"], SourceRules.audioLanguages([]))
        XCTAssertEqual(["HI", "EN"], SourceRules.audioLanguages(["hi", "EN"]))
    }

    func testAudioChoicesPutTheOwnLanguageThenYoursThenTheMostCommon() {
        let releases: [Set<String>] = [["EN"], ["EN", "IT"], ["HI"], ["ES"], ["ES"], ["JA"]]
        XCTAssertEqual(["JA", "HI", "EN", "ES", "IT"], SourceRules.audioChoices(releases, "ja", "hi"))
        // A language no release has is not offered.
        XCTAssertEqual(["EN", "ES", "IT", "HI", "JA"], SourceRules.audioChoices(releases, "ko", "en"))
    }

    func testDtsAndTrueHdAreNotForTheBuiltInPlayer() {
        XCTAssertTrue(SourceRules.builtInAudio("DDP 5.1 Movie.2015.1080p.WEB-DL.DDP5.1.x264"))
        XCTAssertFalse(SourceRules.builtInAudio("TrueHD 7.1"))
        XCTAssertFalse(SourceRules.builtInAudio("Atmos Movie.2015.2160p.Remux.TrueHD.7.1.Atmos"))
        XCTAssertFalse(SourceRules.builtInAudio("Movie 2015 1080p BluRay DTS-HD MA 5.1"))
        // Only the codec as a word of its own.
        XCTAssertTrue(SourceRules.builtInAudio("Movie.2015.1080p.WEB.MIDTSEASON"))
    }

    func testAQualityLimitKeepsThatQualityAndBelow() {
        XCTAssertTrue(SourceRules.withinQuality("1080p", "1080p"))
        XCTAssertTrue(SourceRules.withinQuality("720p", "1080p"))
        XCTAssertFalse(SourceRules.withinQuality("2160p", "1080p"))
        XCTAssertTrue(SourceRules.withinQuality("2160p", "2160p"))
        // No limit, or a release that doesn't say its resolution.
        XCTAssertTrue(SourceRules.withinQuality("2160p", nil))
        XCTAssertTrue(SourceRules.withinQuality(nil, "1080p"))
    }

    // A source as the fallback rule sees it: name (release), resolution rank, whether the built-in player plays it.
    private struct Src: Equatable {
        let name: String
        let rank: Int
        var plays = true
        init(_ name: String, _ rank: Int, plays: Bool = true) {
            self.name = name
            self.rank = rank
            self.plays = plays
        }
    }

    private func next(_ list: [Src], _ failed: Src, skip: (Src) -> Bool = { _ in false }) -> [String] {
        SourceRules.fallbacks(list, failed, { $0.rank }, { $0.plays }, { $0.name }, skip: skip).map(\.name)
    }

    func testFallbacksTrySameQualityThenLowerThenHigher() {
        let list = [Src("4k", 4), Src("a", 3), Src("b", 3), Src("c", 3), Src("hd", 2), Src("sd", 1)]
        XCTAssertEqual(["b", "c"], next(list, list[1]))
        let alone = [Src("4k", 4), Src("a", 3), Src("hd", 2), Src("sd", 1)]
        XCTAssertEqual(["hd", "sd"], next(alone, alone[1]))
        let top = [Src("4k", 4), Src("a", 3)]
        XCTAssertEqual(["4k"], next(top, top[1]))
    }

    func testFallbacksPreferPlayableAndSkipTriedAndSameRelease() {
        let list = [Src("a", 3), Src("dts", 3, plays: false), Src("b", 3), Src("a", 3), Src("c", 3)]
        // The same release under another hash isn't tried again; DTS waits behind playable ones.
        XCTAssertEqual(["b", "c"], next(list, list[0]))
        XCTAssertEqual(["c", "dts"], next(list, list[0], skip: { $0.name == "b" }))
        XCTAssertEqual([], next([Src("a", 3)], Src("a", 3)))
    }
}

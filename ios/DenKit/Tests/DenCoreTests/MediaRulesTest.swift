// Ported from android/.../test/.../core/MediaRulesTest.kt at 5570daf.

import XCTest
@testable import DenCore

/// The original rules' own tests for tracks, carry-over, subtitle languages, search and admission, plus the bridge's.
final class MediaRulesTest: XCTestCase {
    private func track(
        _ id: Int,
        role: Role = .subtitle,
        lang: String? = nil,
        selected: Bool = false,
        title: String? = nil,
        codec: String? = nil,
        channels: Int? = nil,
        external: Bool = false,
        forced: Bool = false,
        hearingImpaired: Bool = false,
        source: String? = nil
    ) -> Track {
        Track(
            id: id, role: role, title: title, lang: lang, codec: codec, channels: channels, selected: selected,
            external: external, forced: forced, hearingImpaired: hearingImpaired, source: source
        )
    }

    private func sub(_ id: Int, _ title: String?, _ lang: String?) -> Track { track(id, lang: lang, title: title) }

    private func label(_ primary: String, _ detail: String?) -> TrackLabel { TrackLabel(primary: primary, detail: detail) }

    private func with(_ t: Track, _ change: (inout Track) -> Void) -> Track {
        var copy = t
        change(&copy)
        return copy
    }

    // ---- tracks.rs ----

    func testLanguageNamesCoverAlpha2Alpha3RegionsScriptsAndUnknowns() {
        XCTAssertEqual("English", languageName("en"))
        XCTAssertEqual("English", languageName("ENG"))
        XCTAssertEqual("English (India)", languageName("en-IN"))
        XCTAssertEqual("English (US)", languageName("en_us"))
        XCTAssertEqual("Spanish (Latin America)", languageName("es-419"))
        XCTAssertEqual("Portuguese (Brazil)", languageName("pt-BR"))
        XCTAssertEqual("Chinese (Traditional)", languageName("zh-Hant"))
        XCTAssertEqual("French", languageName("fre"))
        XCTAssertEqual("French", languageName("fra"))
        XCTAssertEqual("Tamil", languageName("tam"))
        XCTAssertEqual("English (ZZ)", languageName("en-ZZ"))
        XCTAssertEqual("QAA", languageName("qaa"))
        for none in ["", " ", "und", "mul", "zxx"] { XCTAssertNil(languageName(none), none) }
    }

    func testWatermarksAndRepeatedLanguagesAreNotTitles() {
        for junk in ["www.1TamilMV.style", "[www.example.org]", "YTS.MX", "site.com", "https://example.test/subs", "English", "ENG"] {
            XCTAssertFalse(meaningfulTitle(junk, "eng", "English"), junk)
        }
        for kept in ["Commentary", "Signs & Songs", "S.H.I.E.L.D", "Dr. Who notes", "Director's cut"] {
            XCTAssertTrue(meaningfulTitle(kept, "eng", "English"), kept)
        }
    }

    func testSubtitleRowsLeadWithLanguageAndShowSource() {
        let watermark = sub(1, "www.1TamilMV.style", "en-IN")
        let file = with(sub(2, "Immortal 2026 720p 10bit DS4K AMZN WEBRip TAM-HIN AAC5.1 x26.srt", nil)) {
            $0.external = true
            $0.codec = "subrip"
        }
        let taggedFile = with(sub(3, "Movie.en.ass", "en")) {
            $0.external = true
            $0.codec = "ass"
        }
        let commentary = with(sub(4, "Commentary", "eng")) {
            $0.forced = true
            $0.hearingImpaired = true
            $0.codec = "hdmv_pgs_subtitle"
        }
        XCTAssertEqual(
            [
                label("English (India)", "Built-in"),
                label("Immortal 2026 720p 10bit DS4K AMZN…", "File · SRT"),
                label("English", "File · ASS"),
                label("English · Commentary · Forced · SDH", "Built-in"),
                label("Track 9", "Built-in"),
            ],
            labelTracks(.subtitle, [watermark, file, taggedFile, commentary, sub(9, nil, nil)], nil)
        )
    }

    func testDownloadedSubtitlesNameTheirSourceNotTheFile() {
        func online(_ source: String?) -> Track {
            with(sub(5, "The.Outsider.S01E04.1080p.WEB-DL.x264-GRP", "en")) {
                $0.external = true
                $0.codec = "subrip"
                $0.source = source
            }
        }
        let names = MediaNames("The Outsider", nil)
        func detail(_ source: String?) -> TrackLabel { trackLabel(.subtitle, online(source), names) }
        XCTAssertEqual(label("English · 1080p WEB-DL x264-GRP", "OpenSubtitles · SRT"), detail("OpenSubtitles"))
        XCTAssertEqual(label("English · 1080p WEB-DL x264-GRP", "File · SRT"), detail(nil))
        // The source only describes external tracks; a blank one reads "File".
        let embedded = with(sub(1, nil, "en")) { $0.source = "OpenSubtitles" }
        XCTAssertEqual("Built-in", trackLabel(.subtitle, embedded, nil).detail)
        let blank = with(sub(2, nil, "en")) {
            $0.source = "  "
            $0.external = true
        }
        XCTAssertEqual("File", trackLabel(.subtitle, blank, nil).detail)
    }

    func testIdenticalRowsAreNumberedInOrder() {
        let sdh = with(sub(3, nil, "en")) { $0.hearingImpaired = true }
        let labels = labelTracks(.subtitle, [sub(1, nil, "en"), sub(2, "www.x.site", "eng"), sdh, sdh, sub(5, nil, "fr")], nil)
        XCTAssertEqual(["English 1", "English 2", "English 1 · SDH", "English 2 · SDH", "French"], labels.map(\.primary))
    }

    func testReleaseDetailsDropThePlayingTitleYearAndEpisode() {
        let movie = MediaNames("Immortal", nil)
        XCTAssertEqual(
            "720p 10bit DS4K AMZN WEBRip TAM-HIN AAC5.1 x26",
            releaseDetails("Immortal 2026 720p 10bit DS4K AMZN WEBRip TAM-HIN AAC5.1 x26", movie, nil)
        )
        XCTAssertEqual("1080p WEB-DL DDP5.1 H.264", releaseDetails("immortal.(2026).1080p.WEB-DL.DDP5.1.H.264.en", movie, "en"))
        XCTAssertEqual("720p 10bit", releaseDetails("Immortal_2026_720p.10bit", movie, nil))
        let episode = MediaNames("The Outsider", "Que Viene el Coco")
        for stem in [
            "The.Outsider.S01E04.Que.Viene.el.Coco.1080p.AMZN",
            "the outsider - s01.e04 - 1080p AMZN",
            "The Outsider 1x04 1080p.AMZN",
            "The.Outsider.2020.S01E04E05.1080p.AMZN",
        ] {
            XCTAssertEqual("1080p AMZN", releaseDetails(stem, episode, nil), stem)
        }
        // Names with punctuation match their dotted file-name form.
        let marvel = MediaNames("Spider-Man: No Way Home", nil)
        XCTAssertEqual("2160p", releaseDetails("Spider.Man.No.Way.Home.2021.2160p", marvel, nil))
        // No match, a partial word, or nothing left: keep the original name.
        for stem in ["Outsider.S01E04.1080p", "Immortals.2011.720p", "Immortal.2026", "Immortal.2026.en"] {
            XCTAssertNil(releaseDetails(stem, movie, "en") as String?, stem)
        }
        XCTAssertNil(releaseDetails("The.Outsider.S01E04", episode, nil) as String?)
    }

    func testAddedFilesShowReleaseDetailsAfterTheLanguage() {
        let names = MediaNames("Immortal", nil)
        func file(_ id: Int, _ name: String, _ lang: String?) -> Track {
            with(sub(id, name, lang)) {
                $0.external = true
                $0.codec = "subrip"
            }
        }
        let labels = labelTracks(
            .subtitle,
            [
                file(1, "Immortal 2026 720p 10bit DS4K AMZN WEBRip TAM-HIN AAC5.1 x26.srt", nil),
                file(2, "Immortal.2026.1080p.WEB-DL.en.srt", "en"),
                file(3, "Immortal.2026.en.srt", "en"),
                file(4, "Unrelated.Release.srt", nil),
                sub(5, "www.x.site", "en"),
            ],
            names
        )
        XCTAssertEqual(
            ["720p 10bit DS4K AMZN WEBRip TAM-HIN…", "English · 1080p WEB-DL", "English 1", "Unrelated Release", "English 2"],
            labels.map(\.primary)
        )
    }

    func testAudioRowsShowLayoutAndCodec() {
        let surround = with(sub(1, "Tamil", "tam")) {
            $0.channels = 6
            $0.codec = "eac3"
        }
        let stereo = with(sub(2, "Stereo", "en")) {
            $0.channels = 2
            $0.codec = "aac"
        }
        let odd = with(sub(3, nil, nil)) {
            $0.channels = 3
            $0.codec = "weird"
        }
        XCTAssertEqual(
            [label("Tamil · 5.1", "E-AC-3"), label("English · Stereo", "AAC"), label("Track 3", nil)],
            labelTracks(.audio, [surround, stereo, odd], nil)
        )
    }

    // ---- tracks/carryover.rs ----

    private func carried(_ id: Int, _ role: Role, _ lang: String?, _ selected: Bool) -> Track {
        track(id, role: role, lang: lang, selected: selected)
    }

    func testLanguageIsMatchedAcrossCodesNotIds() {
        let carry = TrackCarry.capture([carried(1, .audio, "jpn", true), carried(2, .subtitle, "en", true)])
        // New IDs, a 3-letter code and a regional variant for the same languages.
        let after = [
            carried(7, .audio, "eng", false),
            carried(8, .audio, "ja", false),
            carried(9, .subtitle, "fr", false),
            carried(10, .subtitle, "eng", false),
        ]
        XCTAssertEqual(TrackPlan(audio: 8, subtitle: 10), carry.plan(after))
        XCTAssertEqual(3, carry.plan([carried(3, .subtitle, "en-US", false)]).subtitle)
    }

    func testFlagsMustAgree() {
        let carry = TrackCarry.capture([with(carried(2, .subtitle, "en", true)) { $0.forced = true }])
        var full = carried(5, .subtitle, "en", false)
        let signs = with(carried(6, .subtitle, "en", false)) { $0.forced = true }
        // A full English track is not a forced one.
        XCTAssertNil(carry.plan([full]).subtitle)
        XCTAssertEqual(6, carry.plan([full, signs]).subtitle)
        // SDH is its own flag.
        full.hearingImpaired = true
        XCTAssertNil(carry.plan([full]).subtitle)

        let sdhCarry = TrackCarry.capture([with(carried(2, .subtitle, "en", true)) { $0.hearingImpaired = true }])
        let plain = carried(5, .subtitle, "en", false)
        let hearing = with(carried(6, .subtitle, "en", false)) { $0.hearingImpaired = true }
        XCTAssertEqual(6, sdhCarry.plan([plain, hearing]).subtitle)
    }

    func testNoMatchLeavesTheDefault() {
        let carry = TrackCarry.capture([carried(1, .audio, "ja", true), carried(2, .subtitle, "de", true)])
        let after = [carried(1, .audio, "en", true), carried(2, .subtitle, "en", true)]
        XCTAssertEqual(TrackPlan(audio: nil, subtitle: nil), carry.plan(after))
        XCTAssertEqual(TrackPlan(audio: nil, subtitle: nil), carry.plan([]))
    }

    func testAlreadySelectedMatchNeedsNoCommand() {
        let carry = TrackCarry.capture([carried(1, .audio, "en", true)])
        XCTAssertEqual(TrackPlan(audio: nil, subtitle: nil), carry.plan([carried(4, .audio, "en", true)]))
    }

    func testLanguagelessExternalAndUnselectedTracksAreNotCarried() {
        let sidecar = with(carried(3, .subtitle, "en", true)) { $0.external = true }
        XCTAssertTrue(
            TrackCarry.capture([
                carried(1, .audio, nil, true),
                carried(2, .subtitle, "und", true),
                sidecar,
                carried(4, .subtitle, "en", false),
            ]).isEmpty
        )
    }

    func testTitleAndPositionNeverDecide() {
        // Only the language and flags are inputs: a track carries no title here.
        let carry = TrackCarry.capture([carried(1, .subtitle, "en", true)])
        XCTAssertEqual(9, carry.plan([carried(9, .subtitle, "en", false)]).subtitle)
    }

    // ---- subtitle_languages.rs ----

    func testDefaultIsEnglish() {
        XCTAssertEqual(["en"], SubtitleLanguages.DEFAULT.codes)
    }

    func testNormalizesCaseAliasesAndRegionTags() {
        for (input, code) in [
            ("EN", "en"), (" eng ", "en"), ("fre", "fr"), ("FRA", "fr"),
            ("ger", "de"), ("pt-BR", "pt"), ("zh_TW", "zh"), ("fil", "tl"),
        ] {
            XCTAssertEqual(code, normalizeLanguageCode(input), input)
        }
    }

    func testRejectsUnknownAndEmpty() {
        for input in ["", "xx", "und", "english", "e", "-en"] { XCTAssertNil(normalizeLanguageCode(input), input) }
        XCTAssertEqual(.rejectedUnknown, SubtitleLanguages.of(["en", "zz"]))
        XCTAssertEqual(.rejectedEmpty, SubtitleLanguages.of([]))
    }

    func testDedupesPreservingFirstOccurrenceOrder() {
        XCTAssertEqual(.valid(["fr", "en", "de"]), SubtitleLanguages.of(["fr", "EN", "eng", "fre", "de"]))
    }

    func testTableIsConsistentAndNamed() {
        var seen = Set<String>()
        for (code, aliases) in SUBTITLE_LANGUAGES {
            XCTAssertEqual(2, code.count)
            XCTAssertTrue(seen.insert(code).inserted, "\(code) listed twice")
            for alias in aliases {
                XCTAssertEqual(3, alias.count)
                XCTAssertTrue(seen.insert(alias).inserted, "\(alias) reused")
            }
            // Every offered language has a real name, not the capitalized code.
            XCTAssertNotEqual(code.uppercased(), languageDisplayName(code), code)
        }
        XCTAssertEqual("English", languageDisplayName("en"))
        XCTAssertEqual("Portuguese", languageDisplayName("pt"))
        XCTAssertTrue(commonLanguages().count >= 50)
    }

    // ---- subtitle_search.rs ----

    private func result(_ id: UInt64, _ language: String, _ change: (inout Subtitle) -> Void = { _ in }) -> Subtitle {
        var s = Subtitle(
            fileId: id, language: language, release: "", fileName: nil, downloadCount: 0,
            hearingImpaired: false, foreignPartsOnly: false, aiTranslated: false, machineTranslated: false,
            fromTrusted: false, moviehashMatch: false, format: nil
        )
        change(&s)
        return s
    }

    private func ids(_ results: [Subtitle]) -> [UInt64] { results.map(\.fileId) }

    func testImdbConversionStripsPrefixAndZeros() {
        XCTAssertEqual(SubtitleSearchTarget(imdb: 133093, season: nil, episode: nil), subtitleSearchTarget(.movie(imdbId: "tt0133093")))
        XCTAssertEqual(
            SubtitleSearchTarget(imdb: 903747, season: 2, episode: 5),
            subtitleSearchTarget(.episodeOf(imdbId: "tt0903747", season: 2, episode: 5))
        )
    }

    func testImdbConversionRejectsZeroAndOverflow() {
        for id in ["tt0000000", "tt99999999999"] { XCTAssertNil(subtitleSearchTarget(.movie(imdbId: id)), id) }
    }

    func testRankingOrdersLanguageThenQuality() {
        let hash = result(1, "en") { $0.moviehashMatch = true }
        let popular = result(2, "en") { $0.downloadCount = 900 }
        let trusted = result(3, "en") { $0.fromTrusted = true }
        let ai = result(4, "en") {
            $0.aiTranslated = true
            $0.downloadCount = 10_000
        }
        let fr = result(5, "fr")
        let de = result(6, "de")
        let ranked = rankSubtitles([de, ai, popular, fr, trusted, hash], ["fr", "en"])
        XCTAssertEqual([5, 1, 3, 2, 4, 6], ids(ranked))
    }

    func testRankingIsStableAndDropsMachineTranslations() {
        let machine = result(9, "en") { $0.machineTranslated = true }
        let ranked = rankSubtitles([result(1, "en"), machine, result(2, "en")], ["en"])
        XCTAssertEqual([1, 2], ids(ranked))
        XCTAssertTrue(rankSubtitles([], ["en"]).isEmpty)
    }

    func testRankingKeepsUnlistedLanguagesGroupedInFirstSeenOrder() {
        let ranked = rankSubtitles([result(1, "de"), result(2, "es"), result(3, "de")], ["en"])
        XCTAssertEqual([1, 3, 2], ids(ranked))
    }

    private func synthetic(_ seed: Int) -> [UInt8] { (0..<MOVIE_HASH_CHUNK).map { UInt8(truncatingIfNeeded: $0 * 31 + seed) } }

    func testMovieHashMatchesReferenceLoop() {
        let head = synthetic(3)
        let tail = synthetic(200)
        let size: UInt64 = 5_000_000_123
        var expected = size
        for bytes in [head, tail] {
            for i in 0..<(MOVIE_HASH_CHUNK / 8) {
                var word: UInt64 = 0
                for b in 0..<8 { word |= UInt64(bytes[i * 8 + b]) << UInt64(8 * b) }
                expected &+= word
            }
        }
        XCTAssertEqual(expected, movieHash(size, head, tail))
    }

    func testMovieHashOfZeroDataIsTheSizeAndWraps() {
        let zeros = [UInt8](repeating: 0, count: MOVIE_HASH_CHUNK)
        let size = UInt64(MOVIE_HASH_CHUNK)
        XCTAssertEqual(size, movieHash(size, zeros, zeros))
        let ones = [UInt8](repeating: 0xFF, count: MOVIE_HASH_CHUNK)
        // 2 * 8192 words of UInt64.max wrap to -16384; plus size 65536.
        XCTAssertEqual(size &- 2 * UInt64(MOVIE_HASH_CHUNK / 8), movieHash(size, ones, ones))
        XCTAssertEqual(size, movieHash(size, Data(zeros), Data(zeros)))
    }

    func testMovieHashRejectsShortFilesAndWrongSlices() {
        let chunk = [UInt8](repeating: 1, count: MOVIE_HASH_CHUNK)
        XCTAssertNil(movieHash(65_535, chunk, chunk))
        XCTAssertNil(movieHash(1 << 20, Array(chunk.prefix(100)), chunk))
        XCTAssertNil(movieHash(1 << 20, chunk, [UInt8]()))
    }

    // ---- subtitles.rs ----

    func testExtensionsRoundTripCaseInsensitively() {
        for format in SubtitleFormat.allCases {
            XCTAssertEqual(format, SubtitleFormat.fromExtension(format.extension))
            XCTAssertEqual(format, SubtitleFormat.fromExtension(format.extension.uppercased()))
        }
        for other in ["", "mkv", "txt", "idx", "srt.bak", "zip"] { XCTAssertNil(SubtitleFormat.fromExtension(other), other) }
    }

    func testAdmissionRejectsEachFailureExplicitly() {
        XCTAssertNil(admitSubtitle("srt", isFile: true, size: 1))
        XCTAssertNil(admitSubtitle("Sup", isFile: true, size: MAX_SUBTITLE_BYTES))
        XCTAssertEqual(.notSubtitle, admitSubtitle(nil, isFile: true, size: 10))
        XCTAssertEqual(.notSubtitle, admitSubtitle("mkv", isFile: true, size: 10))
        XCTAssertEqual(.notFile, admitSubtitle("srt", isFile: false, size: 10))
        XCTAssertEqual(.empty, admitSubtitle("ass", isFile: true, size: 0))
        XCTAssertEqual(.tooLarge, admitSubtitle("vtt", isFile: true, size: MAX_SUBTITLE_BYTES + 1))
    }

    // ---- the bridge (core/src/media.rs) ----

    func testLabelsLeadWithTheLanguageAndNumberDuplicates() {
        let labels = trackLabels(.subtitle, [track(1, lang: "eng"), track(2, lang: "en")], nil, nil)
        XCTAssertEqual("English 1", labels[0].primary)
        XCTAssertEqual("English 2", labels[1].primary)
        XCTAssertEqual("Built-in", labels[0].detail)
    }

    func testCarryMatchesLanguageNotId() {
        let previous = [carried(1, .audio, "jpn", true), carried(2, .subtitle, "eng", true)]
        let next = [carried(10, .audio, "eng", true), carried(11, .audio, "ja", false), carried(12, .subtitle, "en", false)]
        let plan = carryTracks(previous, next)
        XCTAssertEqual(11, plan.audio)
        XCTAssertEqual(12, plan.subtitle)
    }

    func testLanguagesNormalizeAndTargetParses() throws {
        XCTAssertEqual(["fr", "en"], normalizeLanguages(["FRE", "en", "fr"]))
        XCTAssertEqual(["en"], normalizeLanguages([]))
        let t = try subtitleTarget(Target(imdbId: "tt0903747", season: 1, episode: 2))
        XCTAssertNotNil(t)
        XCTAssertEqual(SubtitleSearchTarget(imdb: 903747, season: 1, episode: 2), t)
        XCTAssertNil(subtitleRejection("srt", 10))
        XCTAssertNotNil(subtitleRejection("exe", 10))
    }

    // ---- the fixture checker itself ----

    func testFixtureValuesCompareByContent() {
        XCTAssertNotEqual(obj(("a", j(1))), obj(("a", j(2))))
        XCTAssertEqual(obj(("a", j(1)), ("b", j(nil as String?))), obj(("b", .null), ("a", j(1))))
        // Scalar-exact: a precomposed é is not e + combining accent.
        XCTAssertNotEqual(j("\u{E9}"), j("e\u{301}"))
    }
}

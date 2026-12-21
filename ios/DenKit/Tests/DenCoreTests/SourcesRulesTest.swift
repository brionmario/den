// Ported from android/.../test/.../core/SourcesRulesTest.kt at 5570daf.

import XCTest
@testable import DenCore

/// The original rules' tests for file selection, release tags, traits and ranking.
final class SourcesRulesTest: XCTestCase {
    // ---- sources.rs ----

    private func movie() -> PlaybackTarget { .movie(imdbId: "tt1234567") }
    private func episode(_ season: Int, _ episode: Int) -> PlaybackTarget { .episodeOf(imdbId: "tt1234567", season: season, episode: episode) }

    private func files(_ paths: String...) -> [DebridFile] { files(paths) }
    private func files(_ paths: [String]) -> [DebridFile] {
        paths.enumerated().map { DebridFile(id: String($0.offset), path: $0.element, size: UInt64($0.offset + 1) * 100) }
    }

    private func rdPack(_ paths: String...) -> [DebridFile] {
        files(paths).enumerated().map { i, f in DebridFile(id: String(i + 1), path: f.path, size: f.size) }
    }

    private func hinted(_ target: PlaybackTarget, _ files: [DebridFile], _ provider: Debrid, _ index: Int?, _ name: String?) -> (FileSelection, FileSelectionMethod) {
        selectFileWithHint(target, files, provider, IndexerHint(fileIndex: index, filename: name))
    }

    private func strict(_ season: Int, _ ep: Int, _ path: String) -> FileSelection { selectFile(episode(season, ep), files(path)) }

    private func assertPair(
        _ expected: (FileSelection, FileSelectionMethod), _ actual: (FileSelection, FileSelectionMethod),
        _ message: String = "", file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(expected.0, actual.0, message, file: file, line: line)
        XCTAssertEqual(expected.1, actual.1, message, file: file, line: line)
    }

    func testFilenameHintWinsOverPackAmbiguityAndIndex() {
        let pack = files("a/First.mkv", "b/Second.MKV")
        assertPair((.unique(1), .filename), hinted(movie(), pack, .realDebrid, 0, "C:\\release\\SECOND.mkv"))
        XCTAssertEqual(.unique(1), hinted(episode(1, 2), files("01.mkv", "02.mkv"), .allDebrid, nil, "02.mkv").0)
    }

    func testDuplicateBasenamesRequireAgreeingReliableIndex() {
        let pack = files("a/Movie.mkv", "b/Movie.mkv")
        // ID 1, not position 0.
        XCTAssertEqual(.unique(1), hinted(movie(), pack, .realDebrid, 0, "movie.mkv").0)
        for provider in Debrid.allCases {
            XCTAssertEqual(.ambiguous([0, 1]), hinted(movie(), pack, provider, nil, "movie.mkv").0)
        }
        XCTAssertEqual(.ambiguous([0, 1]), hinted(movie(), pack, .allDebrid, 0, "movie.mkv").0)
    }

    func testResolutionsAreNotMarkers() {
        for name in ["[Grp] Show 01 [BDRip 1448x1080 x264 FLAC].mkv", "Show 01 966x720.mkv", "Show 01 1920x1080.mkv"] {
            XCTAssertEqual(.unique(0), hinted(episode(1, 1), rdPack(name), .realDebrid, 0, name).0, name)
        }
        // A real marker next to a resolution still reads.
        XCTAssertEqual(.unique(0), strict(1, 5, "Show 1x05 1920x1080.mkv"))
        XCTAssertEqual(.unique(0), strict(1, 5, "Show.S01E05.1448x1080.mkv"))
        // Resolution-only names are no marker for the strict rule.
        XCTAssertEqual(.notFound, strict(1, 1, "Show 1448x1080.mkv"))
    }

    func testSDigitInsideAWordIsNotAMalformedMarker() {
        let name = "Show 01 Title (1080p x265 q22 FS88 Joy).mkv"
        XCTAssertEqual(.unique(0), hinted(episode(1, 1), rdPack(name), .realDebrid, 0, name).0)
        // The marker reader ignores it beside a real marker too.
        XCTAssertEqual(.unique(0), strict(1, 1, "Show.S01E01.FS88.mkv"))
        // A glued full marker is still seen, and still contradicts.
        XCTAssertEqual(.notFound, hinted(episode(1, 2), rdPack("ShowS01E03.mkv"), .realDebrid, 0, "ShowS01E03.mkv").0)
        // A leading malformed `s<digit>` token still refuses.
        XCTAssertEqual(.notFound, hinted(episode(1, 1), rdPack("Show.S01Special.mkv"), .realDebrid, 0, "Show.S01Special.mkv").0)
    }

    func testRevisionSuffixIsAllowed() {
        XCTAssertEqual(.unique(0), strict(1, 5, "[Grp] Show - S01E05v2.mkv"))
        XCTAssertEqual(.unique(0), strict(1, 5, "Show 1x05v2.mkv"))
        XCTAssertEqual(.notFound, strict(1, 6, "Show 1x05v2.mkv"))
        let name = "[Grp] Show - S01E01v2.mkv"
        XCTAssertEqual(.unique(0), hinted(episode(1, 1), rdPack(name), .realDebrid, 0, name).0)
    }

    func testCombinedAndContradictingMarkersStayRefused() {
        for name in [
            "Show.S01E01E02.mkv",
            "Show.S01E01-02.mkv",
            "Show - [1x16 - 1x17] - Two Parts.mkv",
            "Show.S01E01.S01E02.mkv",
            "Show.S01E05v2E06.mkv",
            "Show.S01E05.06.mkv",
            "Show.2nd.season.ep.-04x13~'Name'.(BDRip).avi",
        ] {
            for (s, e) in [(1, 1), (1, 2), (1, 5), (1, 16), (1, 17), (2, 13)] {
                XCTAssertEqual(.notFound, strict(s, e, name), "\(name) \(s)x\(e)")
                XCTAssertEqual(.notFound, hinted(episode(s, e), rdPack(name), .realDebrid, 0, name).0, "\(name) hint \(s)x\(e)")
            }
        }
    }

    func testIndexOnlyHintNeedsTheFilesOwnMatchingMarker() {
        let pack = rdPack("Show/01.mkv", "Show/02.mkv", "Show/03.mkv")
        // Unnumbered files cannot verify an index: no selection.
        assertPair((.notFound, .none), hinted(episode(1, 2), pack, .realDebrid, 1, nil))
        let marked = rdPack("Show.S01E01.mkv", "Show.S01E02.mkv", "Show.S01E03.mkv")
        assertPair((.unique(1), .fileIndex), hinted(episode(1, 2), marked, .realDebrid, 1, nil))
        // Wrong index: the marker rejects it; the strict rule finds the file.
        XCTAssertEqual(.unique(2), hinted(episode(1, 3), marked, .realDebrid, 1, nil).0)
        // A blank filename counts as index-only.
        XCTAssertEqual(.notFound, hinted(episode(1, 2), pack, .realDebrid, 1, "  ").0)
        // AllDebrid IDs are never indices.
        XCTAssertEqual(.heuristic, hinted(episode(1, 2), marked, .allDebrid, 0, nil).1)
    }

    func testNamedHintWithIndexStillAllowsUnnumberedFiles() {
        let pack = rdPack("Show/01.mkv", "Show/02.mkv")
        assertPair((.unique(1), .filename), hinted(episode(1, 2), pack, .realDebrid, 1, "02.mkv"))
    }

    func testHintsNeverAdmitExtrasNonvideoOrConflictingEpisodeMarkers() {
        for name in [
            "sample.mkv", "trailers/Movie.mp4", "movie.txt", "Show.S01E03.mkv",
            "Show.S01E02E03.mkv", "Show.S01E02-03.mkv", "ShowS01E03.mkv",
        ] {
            let pack = files(name).map { DebridFile(id: "1", path: $0.path, size: $0.size) }
            XCTAssertEqual(.notFound, hinted(episode(1, 2), pack, .realDebrid, 0, name).0, name)
        }
        // Invalid hints may still fall back to a different, strictly matched file.
        assertPair((.unique(1), .heuristic), hinted(episode(1, 2), files("sample.mkv", "Show.S01E02.mkv"), .realDebrid, nil, "sample.mkv"))
    }

    func testRealDebridIndexUsesOneBasedIdNotArrayPosition() {
        let pack = zip(files("third.mkv", "first.mkv", "second.mkv"), ["3", "1", "2"]).map { DebridFile(id: $1, path: $0.path, size: $0.size) }
        for (hint, expected) in [(0, 1), (1, 2), (2, 0)] {
            assertPair((.unique(expected), .fileIndex), hinted(movie(), pack, .realDebrid, hint, nil))
        }
        for index in [3, Int(UInt32.max)] {
            XCTAssertEqual(.ambiguous([0, 1, 2]), hinted(movie(), pack, .realDebrid, index, nil).0)
        }
    }

    func testAlldebridTreePositionsAreNotTorrentIndices() {
        let pack = files("folder/a.mkv", "b.mkv")
        assertPair((.ambiguous([0, 1]), .none), hinted(movie(), pack, .allDebrid, 0, nil))
        XCTAssertEqual(.unique(1), hinted(movie(), pack, .allDebrid, 0, "b.mkv").0)
    }

    func testMissingHintsPreserveStrictSelectionAndErrors() {
        for target in [movie(), episode(1, 2)] {
            let pack = files("Show.S01E02.mkv", "Show.S01E03.mkv")
            XCTAssertEqual(selectFile(target, pack), selectFileWithHint(target, pack, .realDebrid, nil).0)
        }
        XCTAssertNil(FileSelection.unique(0).errorMessage)
        for selection in [FileSelection.notFound, .ambiguous([0, 1])] {
            XCTAssertEqual("Couldn't identify the file in this torrent — try another stream.", selection.errorMessage)
        }
    }

    func testHashesValidateExactlyAndCanonicalize() throws {
        let lower = "0123456789abcdef0123456789abcdef01234567"
        XCTAssertEqual(lower, try canonicalInfoHash(lower.uppercased()))
        XCTAssertEqual(try canonicalInfoHash(lower), try canonicalInfoHash(lower.uppercased()))
        for bad in ["", String(repeating: "a", count: 39), String(repeating: "a", count: 41), String(repeating: "g", count: 40),
                    String(repeating: "é", count: 20), " \(lower)", "\(lower)\n"] {
            XCTAssertThrowsError(try canonicalInfoHash(bad)) { XCTAssertEqual(.invalidInfoHash, $0 as? CoreException) }
        }
    }

    func testIdentitiesDistinguishSeasonEpisodeAndSpecials() {
        // Upstream also checks MediaKind, which the target does not carry.
        XCTAssertEqual(movie().imdbId, episode(1, 1).imdbId)
        XCTAssertEqual(4, Set([movie(), episode(0, 1), episode(1, 1), episode(1, 2)]).count)
    }

    func testMoviesExcludeNonvideoExtrasAndNeverGuessLargest() {
        let pack = files("readme.txt", "Samples/movie.MKV", "movie-trailer.mp4", "Movie.MKV")
        XCTAssertEqual(.unique(3), selectFile(movie(), pack))
        XCTAssertEqual(.ambiguous([0, 1]), selectFile(movie(), files("a.mkv", "b.mp4")))
        XCTAssertEqual(.notFound, selectFile(movie(), files("a.mp4.exe", "sample.mkv", "folder.mkv/noextension", "trailer\\a.mkv")))
        XCTAssertEqual(.notFound, selectFile(movie(), []))
    }

    func testEpisodeMatchingIsExactAndSupportsSpecialsAndBothNotations() {
        let pack = files("Show.S01E02.mkv", "Show.S01E020.mkv", "Show.1x02.mp4", "Show.S02E02.mkv", "Show.S00E02.mkv")
        XCTAssertEqual(.ambiguous([0, 2]), selectFile(episode(1, 2), pack))
        XCTAssertEqual(.unique(4), selectFile(episode(0, 2), pack))
        XCTAssertEqual(.unique(1), selectFile(episode(1, 20), pack))
        XCTAssertEqual(.notFound, selectFile(episode(1, 3), pack))
        XCTAssertEqual(.unique(0), selectFile(episode(1, 2), files("Show.s1e2.1080p.MKV")))
    }

    func testEpisodeMatchingRejectsGuessesRangesAndPartialTokens() {
        for name in [
            "02.mkv", "Season 1/02.mkv", "ShowS01E02.mkv", "Show.S01E02E03.mkv", "Show.S01E02-03.mkv",
            "Show.1x02-03.mkv", "Show.S01E02-E03.mkv", "Show.S01E02.S01E03.mkv", "Show.S01E02sample.mkv",
            "Show.S4294967296E02.mkv", "Show.S01E4294967296.mkv", "Show.S01E02.trailer.mkv",
        ] {
            XCTAssertEqual(.notFound, selectFile(episode(1, 2), files(name)), name)
        }
        XCTAssertEqual(.unique(0), selectFile(episode(1, 2), files("Show/Show.1x02.720p.x264.mkv")))
    }

    func testReleaseTagsFlagsNamesAudioAndTracker() {
        let tags = parseReleaseTags("Film.1080p.H.265.DDP5.1.Atmos 🇬🇧 🇮🇹 English\n🌐 TorrentGalaxy")
        XCTAssertEqual("HEVC", tags.codec)
        XCTAssertEqual("Atmos 5.1", tags.audio)
        XCTAssertEqual(["EN", "IT"], tags.languages)
        XCTAssertEqual("TorrentGalaxy", tags.tracker)
    }

    func testReleaseTagsDoNotGuessFromSubstrings() {
        // Upstream also checks `release_matches_filter`, which the app does not use and is not ported.
        let tags = parseReleaseTags("Frenchman.Englishman.2026")
        XCTAssertNil(tags.codec)
        XCTAssertTrue(tags.languages.isEmpty)
        XCTAssertEqual("Frenchman.Englishman.2026", tags.releaseName)
        XCTAssertEqual(["JA"], parseReleaseTags("Movie.AV1.Japanese 🇯🇵").languages)
    }

    // ---- episode_continuity/traits.rs ----

    private func p(_ name: String) -> ReleaseTraits { ReleaseTraits.parse(name, nil) }

    func testSceneReleaseHasEveryTrait() {
        let t = p("Show.Name.S01E05.2160p.WEB-DL.DDP5.1.Atmos.DV.HDR10+.H.265-FLUX")
        XCTAssertEqual("flux", t.group)
        XCTAssertEqual(.p2160, t.resolution)
        XCTAssertEqual(.webDl, t.source)
        XCTAssertEqual(.h265, t.codec)
        XCTAssertEqual(.ddp, t.audio)
        XCTAssertTrue(t.hdr.dolbyVision && t.hdr.hdr10Plus && !t.hdr.hdr10 && !t.hdr.hlg)
    }

    func testBracketPrefixAndSuffixGroups() {
        let t = p("[SubsPlease] Show - 05 (1080p) [ABCD1234].mkv")
        XCTAssertEqual("subsplease", t.group)
        XCTAssertEqual(.p1080, t.resolution)
        XCTAssertEqual("rartv", p("Show S01E05 1080p WEB-DL x264 [Rartv]").group)
        XCTAssertEqual("erai-raws", p("[Erai-raws] Show - 05 [1080p]").group)
    }

    func testNonGroupsAreNotGroups() {
        for name in [
            "Show.S01E05.1080p.WEB-DL", "Show.S01E05.1080p.BluRay.x264", "Show - S01E05", "Show - Title.mkv",
            "Spider-Man", "Show.S01E05.1080p-720p", "[1080p] Show - 05", "[ABCD1234] Show", "[WEB-DL] Show",
            "Show.1080p.x265-10bit", "Show.1080p.x265-2019", "Show.1080p.x265-S01E05", "Show.S01-S03.1080p.WEB-DL.x265-E05",
        ] {
            XCTAssertNil(p(name).group, name)
        }
    }

    func testMissingTraitsStayMissing() {
        XCTAssertEqual(ReleaseTraits(), p("Show.S01E05"))
        XCTAssertEqual(ReleaseTraits(), p(""))
        XCTAssertTrue(p("Show 1080p").hdr.isEmpty)
    }

    func testFileNameFillsOnlyMissingTraits() {
        let t = ReleaseTraits.parse("Show.S01.1080p.BluRay.x265-GRP", "Show/Season 1/Show.S01E05.720p.WEB-DL.AAC2.0.H.264-OTHER.mkv")
        XCTAssertEqual("grp", t.group)
        XCTAssertEqual(.p1080, t.resolution)
        XCTAssertEqual(.bluRay, t.source)
        XCTAssertEqual(.h265, t.codec)
        XCTAssertEqual(.aac, t.audio)
        let u = ReleaseTraits.parse("Show Season 1", "Show.S01E05.720p-GRP.mkv")
        XCTAssertEqual("grp", u.group)
        XCTAssertEqual(.p720, u.resolution)
    }

    func testIndexerAnnotationsAndExtraLinesAreDropped() {
        let t = p("Show.S01E05.1080p.WEB-DL.x264-GRP\n👤 12 💾 1.2 GB ⚙️ 4K Tracker")
        XCTAssertEqual("grp", t.group)
        XCTAssertEqual(.p1080, t.resolution)
        XCTAssertEqual(.p720, p("Show 720p 👤 5 4K").resolution)
    }

    func testVariantsOfEachTrait() {
        XCTAssertEqual(.p2160, p("a 4K").resolution)
        XCTAssertEqual(.p1080, p("a 1448x1080 b").resolution)
        XCTAssertEqual(.p720, p("a 966x720 b").resolution)
        XCTAssertEqual(.bluRay, p("a Blu-Ray").source)
        XCTAssertEqual(.webRip, p("a WEB Rip").source)
        XCTAssertEqual(.remux, p("a BDRemux").source)
        XCTAssertEqual(.h265, p("a x265").codec)
        XCTAssertEqual(.h264, p("a H.264").codec)
        XCTAssertEqual(.av1, p("a AV1").codec)
        XCTAssertEqual(.ddp, p("a DD+5.1").audio)
        XCTAssertEqual(.dd, p("a DD5.1").audio)
        XCTAssertEqual(.dtsHd, p("a DTS-HD MA").audio)
        XCTAssertEqual(.trueHd, p("a TrueHD").audio)
        XCTAssertTrue(p("a Dolby Vision").hdr.dolbyVision)
        XCTAssertTrue(p("a HLG").hdr.hlg)
        XCTAssertTrue(p("a HDR").hdr.hdr10)
        // No substring guesses.
        XCTAssertNil(p("Moonwalk Webster Hdtvx").source)
        XCTAssertNil(p("Frenchman 2019").resolution)
    }

    func testParsingIsDeterministicOnCaseAndExtension() {
        XCTAssertEqual(p("show.s01e05.1080p.web-dl.x265-grp"), p("SHOW.S01E05.1080P.WEB-DL.X265-GRP.MKV"))
    }

    // ---- episode_continuity/resolve.rs (ranking; the neighbour-stream flow is not ported) ----

    private func hash(_ n: Int) -> String {
        let hex = String(n, radix: 16)
        return String(repeating: "0", count: 40 - hex.count) + hex
    }

    private func cand(_ n: Int, _ name: String, _ size: Int? = nil, _ seeders: Int? = nil) -> Candidate {
        Candidate(infoHash: hash(n), name: name, fileIndex: nil, filename: nil, size: size.map(UInt64.init), seeders: seeders)
    }

    private func reference(_ name: String) -> Reference { Reference(name: name, fileName: nil, size: 1_000) }

    private let current = "Show.S01.1080p.WEB-DL.x265-GRP"

    private func rankCandidates(_ reference: Reference, _ rows: [Candidate]) -> [Candidate] { rankOrder(reference, rows).map { rows[$0.0] } }

    func testSimilarityPriorityAndMissingTraits() {
        let r = reference(current)
        let groupOnly = similarity(r, cand(2, "Show.720p.BluRay.x264-GRP"))
        let allButGroup = similarity(r, cand(3, "Show.1080p.WEB-DL.x265.AAC-ZZZ"))
        XCTAssertTrue(groupOnly > allButGroup, "group outranks every other trait")
        let resOnly = similarity(r, cand(4, "Show.1080p.BluRay.x264"))
        let sourceOnly = similarity(r, cand(5, "Show.720p.WEB-DL.x264"))
        XCTAssertTrue(resOnly > sourceOnly)
        // Missing never matches, even two missing.
        let none = similarity(reference("Show"), cand(6, "Show"))
        XCTAssertFalse(none.group || none.resolution || none.source || none.codec || none.hdr || none.audio)
        XCTAssertFalse(none.strong)
        // HDR: only equal non-empty flags match.
        let hdr = reference("Show.2160p.HDR.x265-GRP")
        XCTAssertTrue(similarity(hdr, cand(7, "Show.2160p.HDR.x265-GRP")).hdr)
        XCTAssertFalse(similarity(hdr, cand(7, "Show.2160p.DV.x265-GRP")).hdr)
        XCTAssertFalse(similarity(r, cand(7, "Show.1080p.HDR")).hdr)
    }

    func testSizeRatioThenSeedersBreakTies() {
        let r = reference(current) // size 1000
        let near = cand(2, "Show.1080p.WEB-DL.x265-GRP", 900, 1)
        let far = cand(3, "Show.1080p.WEB-DL.x265-GRP", 100, 9_999)
        let unknown = cand(4, "Show.1080p.WEB-DL.x265-GRP", nil, 9_999)
        func order(_ rows: [Candidate]) -> [String] { rankCandidates(r, rows).map(\.infoHash) }
        XCTAssertEqual([hash(2), hash(3), hash(4)], order([unknown, far, near]))
        XCTAssertEqual(900, similarity(r, near).sizePermille)
        XCTAssertEqual(0, similarity(r, unknown).sizePermille)
        // Same size: seeders decide; nil ranks last.
        let a = cand(5, "Show.1080p.WEB-DL.x265-GRP", 1000, 3)
        let b = cand(6, "Show.1080p.WEB-DL.x265-GRP", 1000, 30)
        let c = cand(7, "Show.1080p.WEB-DL.x265-GRP", 1000, nil)
        XCTAssertEqual([hash(6), hash(5), hash(7)], order([c, a, b]))
    }

    func testRankingIsTotalAndInputOrderIndependent() {
        let r = reference(current)
        let rows = [cand(2, "B.1080p"), cand(3, "A.1080p"), cand(4, "A.1080p"), cand(5, "A.1080p")]
        let a = rankCandidates(r, rows)
        let b = rankCandidates(r, rows.reversed())
        XCTAssertEqual(a, b)
        XCTAssertEqual(hash(3), a[0].infoHash)
        XCTAssertEqual("B.1080p", a[3].name)
    }

    func testReferenceTraitsComeFromRawStrings() {
        let t = ReleaseTraits.parse("Show.S01.BluRay", "Show/Show.S01E02.1080p-GRP.mkv")
        XCTAssertEqual("grp", t.group)
        XCTAssertEqual(.p1080, t.resolution)
        XCTAssertEqual(.bluRay, t.source)
    }

    func testRankOrderPreselectsStrongLeaders() {
        let r = reference(current)
        let list = [
            cand(1, "Show.S01E03.720p.WEB-DL.x265-OTHER"),
            cand(2, "Show.S01E03.1080p.WEB-DL.x265-GRP"),
            cand(3, "Show.S01E03.1080p.BluRay.x265-GRP"),
            cand(4, "Show.S01E03.1080p.WEB-DL.x264-OTHER"),
        ]
        let order = rankOrder(r, list)
        for (index, score) in order { XCTAssertEqual(similarity(r, list[index]), score) }
        // Two leading strong matches are marked; the weaker rows are not.
        XCTAssertEqual(2, preselectedCount(order))
        // A list with no strong match still preselects its first entry.
        XCTAssertEqual(1, preselectedCount(rankOrder(r, Array(list.prefix(1)))))
        XCTAssertEqual(0, preselectedCount([]))
    }

    // ---- Rust string behaviour the rules rely on ----

    func testLowercaseFollowsRustsFinalSigmaRule() {
        // Rust looks only at the nearest letters that are not case-ignorable.
        XCTAssertTrue(ReleaseText.lowercase("AΣ1B".scalars).equals("aς1b"))
        XCTAssertTrue(ReleaseText.lowercase("A5Σ".scalars).equals("a5σ"))
        XCTAssertTrue(ReleaseText.lowercase("AΣ.B".scalars).equals("aσ.b"))
    }

    // ---- core/src/lib.rs (the wrapper this replaces) ----

    func testReleaseInfoNamesSourceAndHdrFormats() {
        let info = releaseInfo("From.S02.2160p.MGMP.REGRADE.WEBRip.DDP5.1.DV.HDR10Plus.x265-Xan", nil)
        XCTAssertEqual("WEBRip", info.source)
        XCTAssertEqual(["Dolby Vision", "HDR10+"], info.hdr)
        let sdr = releaseInfo("From.S02E01.2160p.WEB-DL.H265-GGEZ", nil)
        XCTAssertEqual("WEB-DL", sdr.source)
        XCTAssertTrue(sdr.hdr.isEmpty)
        let spaced = releaseInfo("FROM 2022 S02E01 Strangers in a Strange Land 2160p MGMP WEB-DL AAC2 0 H 265", nil)
        XCTAssertEqual("HEVC", spaced.codec)
        XCTAssertEqual("AAC", spaced.audio)
    }

    private func file(_ id: String, _ path: String) -> DebridFile { DebridFile(id: id, path: path, size: 1_000) }

    func testPicksTheMarkedEpisodeAndRefusesAGuess() throws {
        let target = Target(imdbId: "tt0903747", season: 1, episode: 2)
        let list = [file("1", "Show/Show.S01E01.mkv"), file("2", "Show/Show.S01E02.mkv")]
        XCTAssertEqual(1, try chooseFile(target, list, .allDebrid, nil).chosen)
        let none = try chooseFile(target, [file("1", "a.mkv")], .allDebrid, nil)
        XCTAssertNil(none.chosen)
        XCTAssertNotNil(none.error)
    }

    func testRejectsBadIds() {
        XCTAssertThrowsError(try chooseFile(Target(imdbId: "nope", season: nil, episode: nil), [], .realDebrid, nil)) {
            XCTAssertEqual(.invalidImdbId, $0 as? CoreException)
        }
    }

    func testRejectsBadHashes() throws {
        var bad = cand(1, "a")
        bad.infoHash = "nope"
        XCTAssertThrowsError(try rankLike(reference(current), [bad])) { XCTAssertEqual(.invalidInfoHash, $0 as? CoreException) }
        XCTAssertNotEqual(0, try rankLike(reference(current), [cand(1, "a")]).order.count)
    }
}

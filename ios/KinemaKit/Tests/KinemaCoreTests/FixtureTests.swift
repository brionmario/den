// Ported from android/.../test/.../core/{Episodes,Media,Sources}FixtureTest.kt at 5570daf.

import XCTest
@testable import KinemaCore

/// Episode order, continue watching and progress thresholds give the Rust core's answers.
final class EpisodesFixtureTest: XCTestCase {
    func testNeighbours() throws {
        try Fixtures.check("neighbours") {
            let n = neighbours($0["seasons"].seasons, $0["current"].episode)
            return obj(("previous", j(n.previous)), ("next", j(n.next)))
        }
    }

    func testContinueEpisode() throws {
        try Fixtures.check("continue_episode") {
            let marks = $0["marks"].list.map { Mark(season: $0["season"].uint, episode: $0["episode"].uint, watched: $0["watched"].bool) }
            let checkpoints = $0["checkpoints"].list.map {
                Checkpoint(season: $0["season"].uint, episode: $0["episode"].uint, updatedAt: $0["updatedAt"].long)
            }
            return j(continueEpisode(marks, checkpoints, $0["seasons"].seasons))
        }
    }

    func testDefaultSeason() throws {
        try Fixtures.check("default_season") {
            j(defaultSeason($0["chosen"].uintOrNull, $0["continueAt"].episodeOrNull, $0["seasons"].seasons))
        }
    }

    func testProgressThresholds() throws {
        try Fixtures.check("progress_thresholds") {
            let p = $0["positionMs"].long
            let d = $0["durationMs"].longOrNull
            return obj(("watched", j(qualifiesWatched(p, d))), ("prefetch", j(prefetchDue(p, d))))
        }
    }
}

/// Track labels, track carry-over, languages and subtitle rules give the Rust core's answers.
final class MediaFixtureTest: XCTestCase {
    func testTrackLabels() throws {
        try Fixtures.check("track_labels") {
            let labels = trackLabels($0["role"].role, $0["tracks"].list.map(\.track), $0["title"].strOrNull, $0["episodeName"].strOrNull)
            return j(labels.map { obj(("primary", j($0.primary)), ("detail", j($0.detail))) })
        }
    }

    func testCarryTracks() throws {
        try Fixtures.check("carry_tracks") {
            let plan = carryTracks($0["previous"].list.map(\.track), $0["next"].list.map(\.track))
            return obj(("audio", j(plan.audio)), ("subtitle", j(plan.subtitle)))
        }
    }

    func testLanguageName() throws {
        try Fixtures.check("language_name") { j(languageName($0.str)) }
    }

    func testCommonLanguagesInOrder() throws {
        try Fixtures.check("common_languages") { _ in
            j(commonLanguages().map { obj(("code", j($0.code)), ("name", j($0.name))) })
        }
    }

    func testNormalizeLanguages() throws {
        try Fixtures.check("normalize_languages") { j(normalizeLanguages($0.list.map(\.str))) }
    }

    func testSubtitleTarget() throws {
        try Fixtures.check("subtitle_target") {
            guard let t = try subtitleTarget($0.target) else { return .null }
            return obj(("imdb", j(t.imdb)), ("season", j(t.season)), ("episode", j(t.episode)))
        }
    }

    func testRankSubtitles() throws {
        try Fixtures.check("rank_subtitles") {
            j(rankSubtitles($0["results"].list.map(\.subtitle), $0["languages"].list.map(\.str)).map(j))
        }
    }

    func testMovieHash() throws {
        try Fixtures.check("movie_hash") {
            let fill: UInt8? = $0["fill"].isNull ? nil : UInt8(truncatingIfNeeded: $0["fill"].uint)
            let head = bytes($0["headSeed"].ulong, $0["headLen"].uint, fill)
            let tail = bytes($0["tailSeed"].ulong, $0["tailLen"].uint, fill)
            return j(movieHash($0["size"].ulong, head, tail))
        }
    }

    func testMovieHashChunkSize() throws {
        try Fixtures.check("movie_hash_chunk") { _ in j(movieHashChunk()) }
    }

    func testSubtitleRejection() throws {
        // The cases are shared with Android, where the app is called Filora. Only the name may differ.
        try Fixtures.check("subtitle_rejection") {
            j(subtitleRejection($0["extension"].strOrNull, $0["size"].ulong)?.replacingOccurrences(of: "The Den", with: "Filora"))
        }
    }

    /// The recorder's xorshift64* bytes: the top byte of each step.
    private func bytes(_ seed: UInt64, _ length: Int, _ fill: UInt8?) -> [UInt8] {
        var x = seed
        return (0..<length).map { _ in
            x ^= x >> 12
            x ^= x << 25
            x ^= x >> 27
            return fill ?? UInt8(truncatingIfNeeded: (x &* 0x2545F4914F6CDD1D) >> 56)
        }
    }
}

/// Source picking and release parsing give the Rust core's answers.
final class SourcesFixtureTest: XCTestCase {
    func testReleaseInfo() throws {
        try Fixtures.check("release_info") {
            let r = releaseInfo($0["name"].str, $0["fileName"].strOrNull)
            return obj(
                ("resolution", j(r.resolution)), ("codec", j(r.codec)), ("audio", j(r.audio)), ("source", j(r.source)),
                ("hdr", j(r.hdr)), ("languages", j(r.languages)), ("tracker", j(r.tracker))
            )
        }
    }

    func testChooseFile() throws {
        try Fixtures.check("choose_file") {
            let h = $0["hint"]
            let hint = h.isNull ? nil : IndexerHint(fileIndex: h["fileIndex"].uintOrNull, filename: h["filename"].strOrNull)
            let debrid: Debrid = $0["debrid"].str == "RealDebrid" ? .realDebrid : .allDebrid
            let files = $0["files"].list.map { DebridFile(id: $0["id"].str, path: $0["path"].str, size: $0["size"].ulong) }
            let c = try chooseFile($0["target"].target, files, debrid, hint)
            return obj(("chosen", j(c.chosen)), ("method", j(c.method)), ("error", j(c.error)))
        }
    }

    func testRankLike() throws {
        try Fixtures.check("rank_like") {
            let r = $0["reference"]
            let ref = Reference(name: r["name"].str, fileName: r["fileName"].strOrNull, size: r["size"].ulongOrNull)
            let candidates = $0["candidates"].list.map { c in
                Candidate(
                    infoHash: c["infoHash"].str, name: c["name"].str, fileIndex: c["fileIndex"].uintOrNull,
                    filename: c["filename"].strOrNull, size: c["size"].ulongOrNull, seeders: c["seeders"].uintOrNull
                )
            }
            let ranking = try rankLike(ref, candidates)
            return obj(
                ("order", j(ranking.order.map { obj(("index", j($0.index)), ("strong", j($0.strong))) })),
                ("preselected", j(ranking.preselected))
            )
        }
    }
}

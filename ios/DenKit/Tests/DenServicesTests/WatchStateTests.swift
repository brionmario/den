// Ported from android/app/src/test/java/com/brionmario/den/data/WatchStateTest.kt at 5570daf.
import Foundation
import DenCore
@testable import DenServices
import Testing

private func p(_ pos: Int, _ dur: Int?, watched: Bool = false, at: Int) -> WatchProgress {
    WatchProgress(positionMs: pos, durationMs: dur, watched: watched, updatedAt: at)
}

private func ref(_ id: String) -> TitleRef { TitleRef(id: id, kind: .series, name: "Show \(id)") }

private func ms(_ text: String, _ format: String) -> Int {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone(identifier: "UTC")
    f.dateFormat = format
    return Int(f.date(from: text)!.timeIntervalSince1970 * 1000)
}

private func with(_ d: LibraryData, _ change: (inout LibraryData) -> Void) -> LibraryData {
    var copy = d
    change(&copy)
    return copy
}

@Suite struct WatchStateTests {
    let data = LibraryData(
        progress: [
            "tt1:1:2": p(1_000, 2_000, watched: true, at: 10),
            "tt1:1:3": p(600_000, 1_800_000, at: 35),
            "tt1:1:4": p(0, nil, watched: true, at: 30),
            "tt10": p(5_000, 10_000, at: 99),
            "tt2": p(3_000_000, 9_000_000, at: 5),
        ]
    )

    @Test func resumeIsTheLatestUnfinishedEpisodeOfThatTitleOnly() throws {
        let r = try #require(data.resumePoint("tt1"))
        #expect(r.episodeLabel == "S1 E3")
        #expect(abs(try #require(r.fraction) - 1.0 / 3) < 0.001)
        #expect(r.leftMs == 1_200_000)
        #expect(data.resumePoint("tt3") == nil)
    }

    @Test func lastPlayedCountsFinishedEpisodes() throws {
        let d = with(data) { $0.progress["tt1:1:5"] = p(1_000, 2_000, watched: true, at: 50) }
        let last = try #require(d.lastPlayed("tt1"))
        #expect(last.episode == 5)
        #expect(last.watched)
    }

    @Test func anEpisodePausedBeforeALaterOneWasFinishedNoLongerResumes() throws {
        // S1 E1 paused, then the rest of season 1 watched to the end.
        let d = LibraryData(
            progress: [
                "tt5:1:1": p(300_000, 3_600_000, at: 10),
                "tt5:1:3": p(3_600_000, 3_600_000, watched: true, at: 20),
                "tt5:1:10": p(3_500_000, 3_600_000, watched: true, at: 90),
            ],
            recent: [ref("tt5")]
        )
        #expect(d.resumePoint("tt5") == nil)
        #expect(d.continueWatching().isEmpty)
        #expect(!d.resumable("tt5", try #require(d.entry("tt5", season: 1, episode: 1))))
        // Played again after that, it resumes.
        let again = with(d) { $0.progress["tt5:1:1"] = p(400_000, 3_600_000, at: 100) }
        #expect(again.resumePoint("tt5")?.episodeLabel == "S1 E1")
        #expect(again.continueWatching().map(\.id) == ["tt5"])
        #expect(again.resumable("tt5", try #require(again.entry("tt5", season: 1, episode: 1))))
    }

    @Test func markingALaterEpisodeWatchedLeavesAnEarlierPauseBehind() {
        let d = with(data) { $0.progress["tt1:1:6"] = p(0, nil, watched: true, at: 40) }
        #expect(d.resumePoint("tt1") == nil)
        #expect(data.resumePoint("tt1")?.episodeLabel == "S1 E3")
    }

    @Test func aMovieHasNoEpisodeLabel() throws {
        let r = try #require(data.resumePoint("tt2"))
        #expect(r.episodeLabel == nil)
        #expect(timeLeft(try #require(r.leftMs)) == "1 h 40 min left")
    }

    @Test func timeLeftRoundsUpToTheMinute() {
        #expect(timeLeft(59_000) == "Under a minute left")
        #expect(timeLeft(61_000) == "2 min left")
        #expect(timeLeft(19 * 60_000) == "19 min left")
        #expect(timeLeft(60 * 60_000) == "1 h left")
        #expect(timeLeft(108 * 60_000) == "1 h 48 min left")
    }

    @Test func recentReleasesAreTheLastTwoWeeksUpToToday() {
        let now = ms("2026-12-04", "yyyy-MM-dd") + 3_600_000
        #expect(releasedRecently("2026-12-04", nowMs: now))
        #expect(releasedRecently("2026-11-20T00:00:00.000Z", nowMs: now))
        #expect(!releasedRecently("2026-11-19", nowMs: now))
        #expect(!releasedRecently("2026-12-05", nowMs: now))
        #expect(!releasedRecently(nil, nowMs: now))
        #expect(!releasedRecently("soon", nowMs: now))
    }

    @Test func continueWatchingLeavesOutHiddenTitles() {
        let withTitles = with(data) { $0.recent = [ref("tt1"), ref("tt10"), ref("tt2")] }
        #expect(withTitles.continueWatching().map(\.id) == ["tt10", "tt1", "tt2"])
        let hidden = with(withTitles) { $0.hiddenFromContinue = ["tt1"] }
        #expect(hidden.continueWatching().map(\.id) == ["tt10", "tt2"])
        // The progress stays, so the title still resumes where it was.
        #expect(hidden.resumePoint("tt1")?.episodeLabel == "S1 E3")
    }

    @Test func continueWatchingFindsTitlesFromTheHistory() {
        let d = with(data) { $0.history = [HistoryEntry(title: ref("tt2"), at: 5)] }
        #expect(d.continueWatching().map(\.id) == ["tt2"])
    }

    @Test func historyJoinsAfterAMinuteOrWhenFinished() {
        let empty = LibraryData()
        #expect(empty.historyAfterPlaying(ref("a"), season: 1, episode: 1, positionMs: 59_000, watched: false, now: 1).isEmpty)
        #expect(empty.historyAfterPlaying(ref("a"), season: 1, episode: 1, positionMs: 60_000, watched: false, now: 1).count == 1)
        #expect(empty.historyAfterPlaying(ref("a"), season: nil, episode: nil, positionMs: 0, watched: true, now: 1).count == 1)
    }

    @Test func replayingMovesTheEntryToTheTop() {
        var d = LibraryData()
        d.history = d.historyAfterPlaying(ref("a"), season: 1, episode: 1, positionMs: 70_000, watched: false, now: 1)
        d.history = d.historyAfterPlaying(ref("b"), season: nil, episode: nil, positionMs: 70_000, watched: false, now: 2)
        d.history = d.historyAfterPlaying(ref("a"), season: 1, episode: 2, positionMs: 70_000, watched: false, now: 3)
        // An entry already listed is updated even at the start of a replay.
        d.history = d.historyAfterPlaying(ref("a"), season: 1, episode: 1, positionMs: 1_000, watched: false, now: 4)
        #expect(d.history.map { "\($0.title.id):\(n($0.season)):\(n($0.episode))@\($0.at)" } == ["a:1:1@4", "a:1:2@3", "b:null:null@2"])
    }

    @Test func historyIsCapped() {
        var d = LibraryData()
        for i in 0..<(HISTORY_MAX + 5) {
            d.history = d.historyAfterPlaying(ref("t\(i)"), season: nil, episode: nil, positionMs: 0, watched: true, now: i)
        }
        #expect(d.history.count == HISTORY_MAX)
        #expect(d.history.first?.title.id == "t\(HISTORY_MAX + 4)")
    }

    @Test func historyStatusSaysWatchedOrTimeLeft() {
        #expect(data.historyStatus(HistoryEntry(title: ref("tt1"), season: 1, episode: 2, at: 0)) == "Watched")
        #expect(data.historyStatus(HistoryEntry(title: ref("tt1"), season: 1, episode: 3, at: 0)) == "20 min left")
        #expect(data.historyStatus(HistoryEntry(title: ref("tt9"), at: 0)) == nil)
    }

    @Test func historyDaysReadNaturally() {
        let utc = TimeZone(identifier: "UTC")!
        let f = "yyyy-MM-dd HH:mm"
        let now = ms("2026-12-05 10:00", f)
        #expect(historyDay(ms("2026-12-05 00:10", f), now: now, zone: utc) == "Today")
        #expect(historyDay(ms("2026-12-04 23:50", f), now: now, zone: utc) == "Yesterday")
        #expect(historyDay(ms("2026-12-02 12:00", f), now: now, zone: utc) == "Wednesday 2 December")
        #expect(historyDay(ms("2025-12-31 12:00", f), now: now, zone: utc) == "31 December 2025")
        #expect(historyTime(ms("2026-12-05 21:40", f), zone: utc, locale: Locale(identifier: "en_GB")) == "21:40")
    }

    @Test func aFirstHistoryComesFromSavedProgress() {
        let d = with(data) { $0.recent = [ref("tt1"), ref("tt2")] }
        // tt1:1:4 was only marked watched, tt10 has no saved name, tt1:1:2 ran under a minute but finished.
        #expect(d.seededHistory().map { "\($0.title.id):\(n($0.season)):\(n($0.episode))" } == ["tt1:1:3", "tt1:1:2", "tt2:null:null"])
    }

    // Titles found through TMDB have IDs with colons of their own; progress keys add ":season:episode" after them.
    static let tmdbMovie = TitleRef(id: "tmdb:movie:550", kind: .movie, name: "A film")
    static let tmdbShow = TitleRef(id: "tmdb:series:1399", kind: .series, name: "A show")
    let tmdbData = LibraryData(
        titles: [SavedTitle(title: tmdbMovie, addedAt: 1), SavedTitle(title: tmdbShow, addedAt: 1), SavedTitle(title: TitleRef(id: "tt2", kind: .movie, name: "Old"), addedAt: 1)],
        progress: [
            progressKey(tmdbMovie.id): p(1_200_000, 6_000_000, at: 40),
            progressKey(tmdbShow.id, season: 2, episode: 4): p(1_000, 2_000, watched: true, at: 50),
            progressKey(tmdbShow.id, season: 2, episode: 5): p(900_000, 3_600_000, at: 75),
            progressKey(tmdbShow.id, season: 2, episode: 6): p(0, nil, watched: true, at: 70),
            "tt2": p(3_000_000, 9_000_000, at: 5),
        ]
    )

    @Test func continueWatchingKeepsTmdbTitlesWhole() {
        #expect(tmdbData.continueWatching().map(\.id) == ["tmdb:series:1399", "tmdb:movie:550", "tt2"])
        let hidden = with(tmdbData) { $0.hiddenFromContinue = ["tmdb:movie:550"] }
        #expect(hidden.continueWatching().map(\.id) == ["tmdb:series:1399", "tt2"])
    }

    @Test func resumePointOfATmdbMovieAndEpisode() throws {
        let movie = try #require(tmdbData.resumePoint("tmdb:movie:550"))
        #expect(movie.episodeLabel == nil)
        #expect(movie.positionMs == 1_200_000)
        let episode = try #require(tmdbData.resumePoint("tmdb:series:1399"))
        #expect(episode.episodeLabel == "S2 E5")
        #expect(abs(try #require(episode.fraction) - 0.25) < 0.001)
        #expect(tmdbData.resumePoint("tmdb:movie:551") == nil)
        #expect(tmdbData.resumePoint("tmdb") == nil)
    }

    @Test func lastPlayedOfATmdbMovieAndEpisode() throws {
        #expect(try #require(tmdbData.lastPlayed("tmdb:movie:550")).episode == nil)
        let d = with(tmdbData) { $0.progress[progressKey(Self.tmdbShow.id, season: 2, episode: 6)] = p(0, nil, watched: true, at: 80) }
        let episode = try #require(d.lastPlayed("tmdb:series:1399"))
        #expect(episode.season == 2)
        #expect(episode.episode == 6)
        #expect(episode.watched)
    }

    @Test func seededHistoryKeepsTmdbTitlesWhole() {
        #expect(
            tmdbData.seededHistory().map { "\($0.title.id):\(n($0.season)):\(n($0.episode))" }
                == ["tmdb:series:1399:2:5", "tmdb:series:1399:2:4", "tmdb:movie:550:null:null", "tt2:null:null"]
        )
    }

    @Test func progressKeysSplitBackIntoTheirParts() {
        #expect(parseProgressKey(progressKey("tt1", season: 1, episode: 3)) == ProgressKeyParts("tt1", 1, 3))
        #expect(parseProgressKey(progressKey("tt2")) == ProgressKeyParts("tt2"))
        #expect(parseProgressKey(progressKey("tmdb:movie:550")) == ProgressKeyParts("tmdb:movie:550"))
        #expect(parseProgressKey(progressKey("tmdb:series:1399", season: 10, episode: 12)) == ProgressKeyParts("tmdb:series:1399", 10, 12))
        #expect(parseProgressKey(progressKey("tmdb:series:1399")) == ProgressKeyParts("tmdb:series:1399"))
    }
}

private func n(_ v: Int?) -> String { v.map(String.init) ?? "null" }

@Suite struct LibraryViewsTests {
    @Test func theTitleIndexIsNotSaved() throws {
        let data = LibraryData(progress: ["tt2:1:1": WatchProgress(positionMs: 5, updatedAt: 1)])
        #expect(data.entry("tt2", season: 1, episode: 1)?.positionMs == 5)
        #expect(data.byTitle["tt2"]?.count == 1)
        let saved = try JSONEncoder().encode(data)
        #expect(!String(decoding: saved, as: UTF8.self).contains("byTitle"))
        #expect(try JSONDecoder().decode(LibraryData.self, from: saved) == data)
    }
}

@Suite struct LibraryStoreTests {
    @Test func changesAreSavedAndReadBack() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let library = Library(dir: dir)
        let film = TitleRef(id: "tt0133093", kind: .movie, name: "Film")
        library.toggle(film)
        library.record(film, season: nil, episode: nil, positionMs: 120_000, durationMs: 6_000_000, watched: false)
        library.flush()
        let again = Library(dir: dir)
        #expect(again.contains(film.id))
        #expect(again.progress(film.id)?.positionMs == 120_000)
        #expect(again.state.history.map(\.title.id) == [film.id])
    }

    @Test func aSaveWithNoLengthKeepsTheLengthSavedBefore() {
        let library = Library(dir: nil)
        let film = TitleRef(id: "tt0133093", kind: .movie, name: "Film")
        library.record(film, season: nil, episode: nil, positionMs: 120_000, durationMs: 6_000_000, watched: false)
        // The player saves before it knows the length, such as while a source is still starting.
        library.record(film, season: nil, episode: nil, positionMs: 130_000, durationMs: nil, watched: false)
        #expect(library.progress(film.id)?.positionMs == 130_000)
        #expect(library.progress(film.id)?.durationMs == 6_000_000)
    }
}

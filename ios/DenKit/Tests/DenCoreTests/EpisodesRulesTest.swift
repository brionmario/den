// Ported from android/.../test/.../core/EpisodesRulesTest.kt at 5570daf.

import XCTest
@testable import DenCore

private func e(_ season: Int, _ episode: Int) -> Episode { Episode(season: season, episode: episode) }
private func m(_ season: Int, _ episode: Int, _ watched: Bool) -> Mark { Mark(season: season, episode: episode, watched: watched) }
private func cp(_ season: Int, _ episode: Int, _ updatedAt: Int) -> Checkpoint { Checkpoint(season: season, episode: episode, updatedAt: updatedAt) }
private func seasons(_ counts: (Int, Int)...) -> [SeasonCount] { counts.map { SeasonCount(season: $0.0, episodes: $0.1) } }
private func eps(_ coordinates: (Int, Int)...) -> [Episode] { coordinates.map { e($0.0, $0.1) } }
private func at(_ positionMs: Int, _ durationMs: Int?) -> PlaybackObservation { PlaybackObservation.of(positionMs, durationMs)! }
private let none = Neighbours(previous: nil, next: nil)
/// u32::MAX, which `-1` stood for in the Kotlin test.
private let U32_MAX = Int(UInt32.max)

/// The original rules' own tests for the episode and progress rules, run against the port.
final class EpisodesRulesTest: XCTestCase {
    // ---- watch_progress ----

    func testLatestResumeOrdersByRecencyThenCoordinatesAndIgnoresSpecials() {
        XCTAssertNil(latestResume([]))
        XCTAssertNil(latestResume([cp(0, 1, 999)]))
        XCTAssertEqual(e(1, 2), latestResume([cp(1, 2, 20), cp(2, 1, 10), cp(0, 9, 999)]))
        let tied = [cp(2, 1, 20), cp(1, 9, 20), cp(2, 2, 20)]
        XCTAssertEqual(e(2, 2), latestResume(tied))
        XCTAssertEqual(e(2, 2), latestResume(tied.reversed()))
    }

    func testNextUpFollowsLatestWatched() {
        let s = seasons((1, 4))
        XCTAssertEqual(e(1, 3), nextUp([m(1, 1, true), m(1, 2, true), m(1, 3, false), m(1, 4, false)], s))
        // A gap before the latest watched episode is not next-up.
        XCTAssertEqual(e(1, 3), nextUp([m(1, 1, false), m(1, 2, true), m(1, 3, false)], s))
    }

    func testNextUpOrdersAcrossSeasonsRegardlessOfInputOrder() {
        let marks = [m(2, 1, false), m(1, 2, true), m(1, 1, true), m(2, 2, false)]
        XCTAssertEqual(e(2, 1), nextUp(marks, seasons((1, 2), (2, 2))))
    }

    func testNextUpIgnoresSpecialsAndHandlesEmptyCases() {
        let s = seasons((0, 2), (1, 2))
        XCTAssertNil(nextUp([], s))
        // Nothing tracked as watched.
        XCTAssertNil(nextUp([m(1, 1, false), m(1, 2, false)], s))
        // Watched special alone, or an unwatched special after, never counts.
        XCTAssertNil(nextUp([m(0, 1, true), m(1, 1, false)], s))
        XCTAssertNil(nextUp([m(1, 1, true), m(0, 1, false)], s))
    }

    func testFinishingASeasonContinuesWithTheNextRegularSeason() {
        let s = seasons((0, 3), (1, 2), (2, 0), (3, 5))
        // Last episode of S1 watched; S2 is empty so S3 E1 follows, even with the
        // later seasons' states unknown.
        XCTAssertEqual(e(3, 1), nextUp([m(1, 1, true), m(1, 2, true)], s))
        // Known unwatched episodes win over the season-boundary rule.
        XCTAssertEqual(e(3, 1), nextUp([m(1, 1, true), m(1, 2, true), m(3, 1, false)], s))
        // Mid-season with unknown followers: nothing is guessed.
        XCTAssertNil(nextUp([m(1, 1, true)], s))
        // Unknown season counts never invent a next season.
        XCTAssertNil(nextUp([m(1, 2, true)], []))
    }

    func testEverythingWatchedHasNoNextUp() {
        let s = seasons((0, 1), (1, 2), (2, 1))
        XCTAssertNil(nextUp([m(1, 1, true), m(1, 2, true), m(2, 1, true)], s))
        // Specials after the final season don't revive it.
        XCTAssertNil(nextUp([m(2, 1, true), m(0, 1, false)], s))
    }

    func testDefaultSeasonPrefersChoiceThenNextUpThenFirstRegular() {
        let s = seasons((0, 3), (1, 10), (2, 10), (3, 8))
        XCTAssertEqual(1, defaultSeason(1, e(3, 2), s))
        XCTAssertEqual(3, defaultSeason(nil, e(3, 2), s))
        XCTAssertEqual(1, defaultSeason(nil, nil, s))
        // Unavailable choices and next-up fall through.
        XCTAssertEqual(1, defaultSeason(9, e(7, 1), s))
        XCTAssertEqual(0, defaultSeason(nil, nil, seasons((0, 2))))
        XCTAssertNil(defaultSeason(nil, nil, seasons((1, 0))))
    }

    func testConfirmedThresholdAndInvalidValues() {
        XCTAssertFalse(at(899, 1000).qualifiesWatched(false))
        let atThreshold = at(900, 1000)
        XCTAssertTrue(atThreshold.qualifiesWatched(false))
        XCTAssertFalse(atThreshold.qualifiesWatched(true))
        XCTAssertFalse(at(Int.max, nil).qualifiesWatched(false))
        XCTAssertNil(PlaybackObservation.of(-1, nil))
        XCTAssertNil(PlaybackObservation.of(1, 0))
        XCTAssertTrue(at(Int.max, Int.max).qualifiesWatched(false))
    }

    // ---- episode_continuity ----

    func testNeighboursCrossSeasonsAndSkipSpecials() {
        let list = eps((2, 1), (0, 1), (1, 2), (1, 1), (2, 2), (0, 2))
        XCTAssertEqual(Neighbours(previous: e(1, 1), next: e(2, 1)), neighboursAmong(list, e(1, 2)))
        XCTAssertEqual(Neighbours(previous: e(1, 2), next: e(2, 2)), neighboursAmong(list, e(2, 1)))
    }

    func testNoNeighbourAtTheEndsAndForSpecials() {
        let list = eps((1, 1), (1, 2), (0, 1))
        XCTAssertNil(neighboursAmong(list, e(1, 1)).previous)
        XCTAssertNil(neighboursAmong(list, e(1, 2)).next)
        XCTAssertEqual(none, neighboursAmong(list, e(0, 1)))
        XCTAssertEqual(none, neighboursAmong([], e(1, 1)))
        XCTAssertEqual(none, neighboursAmong(eps((1, 1)), e(1, 1)))
    }

    func testInputOrderAndDuplicatesDoNotMatter() {
        let a = eps((1, 1), (1, 2), (1, 3), (2, 1))
        let b = eps((2, 1), (1, 3), (1, 3), (1, 1), (1, 2))
        for current in eps((1, 1), (1, 2), (1, 3), (2, 1)) {
            XCTAssertEqual(neighboursAmong(a, current), neighboursAmong(b, current))
        }
    }

    func testGapsAndUnlistedCurrentUseKnownCoordinates() {
        let list = eps((1, 1), (1, 4), (3, 1))
        XCTAssertEqual(Neighbours(previous: e(1, 1), next: e(1, 4)), neighboursAmong(list, e(1, 2)))
        XCTAssertEqual(e(3, 1), neighboursAmong(list, e(1, 4)).next)
    }

    func testCountsShapeMatchesNextUp() {
        let s = seasons((0, 3), (1, 2), (2, 0), (3, 2))
        // Season 2 is empty, so the season-1 finale leads to season 3.
        XCTAssertEqual(e(3, 1), neighbours(s, e(1, 2)).next)
        XCTAssertEqual(e(1, 2), neighbours(s, e(3, 1)).previous)
        // nextUp only continues past a season's last episode when it is watched.
        for watched in eps((1, 2), (3, 2)) {
            let marks = [Mark(season: watched.season, episode: watched.episode, watched: true)]
            XCTAssertEqual(nextUp(marks, s), neighbours(s, watched).next, "\(watched)")
        }
    }

    func testPrefetchIsDueAtEightyPercentOfAFiniteDuration() {
        XCTAssertFalse(prefetchDue(at(799, 1000)))
        XCTAssertTrue(prefetchDue(at(800, 1000)))
        XCTAssertTrue(prefetchDue(at(1000, 1000)))
        XCTAssertFalse(prefetchDue(at(10_000_000, nil)))
    }

    // ---- the Rust wrapper's own test ----

    func testWatchedThresholdAndNextEpisode() {
        XCTAssertTrue(qualifiesWatched(900, 1000))
        XCTAssertFalse(qualifiesWatched(899, 1000))
        XCTAssertEqual(e(2, 1), neighbours(seasons((1, 2), (2, 3)), e(1, 2)).next)
    }

    // ---- the port's own shortcut ----

    /// [neighbours] skips listing every episode; it must agree with upstream's listing.
    func testCountsShapeAgreesWithListingEveryEpisode() {
        var random = SplitMix64(seed: 7)
        for _ in 0..<20_000 {
            let s = (0..<random.next(0, 6)).map { _ in SeasonCount(season: random.next(0, 5), episodes: random.next(0, 6)) }
            let current = Episode(season: random.next(0, 6), episode: random.next(0, 8))
            let listed = s.filter { $0.season > 0 }.flatMap { c in (0..<c.episodes).map { Episode(season: c.season, episode: $0 + 1) } }
            XCTAssertEqual(neighboursAmong(listed, current), neighbours(s, current), "\(s) \(current)")
        }
        // A count of u32::MAX is answered without listing four billion episodes.
        let huge = seasons((1, U32_MAX), (2, 3))
        XCTAssertEqual(Neighbours(previous: e(1, U32_MAX), next: e(2, 2)), neighbours(huge, e(2, 1)))
        XCTAssertEqual(Neighbours(previous: e(1, U32_MAX - 1), next: e(2, 1)), neighbours(huge, e(1, U32_MAX)))
    }
}

/// A seeded generator, so the random comparison is the same on every run.
struct SplitMix64 {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    /// A number in `from..<until`.
    mutating func next(_ from: Int, _ until: Int) -> Int {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        z ^= z >> 31
        return from + Int(z % UInt64(until - from))
    }
}

import Foundation
import KinemaCore
@testable import KinemaServices
import Testing

@Suite struct CatalogSeasonTests {
    let server = StubServer()
    let ref = TitleRef(id: "tmdb:tv:7", kind: .series, name: "Show")

    /// A catalog on TMDB alone, whose season 1 fails until `seasonOneDown` is turned off.
    private func catalog(_ seasonOneDown: Locked<Bool>) -> Catalog {
        server.dispatcher = { r in
            switch r.path {
            case "/tv/7":
                return (200, #"""
                    {"id":7,"name":"Show","external_ids":{"imdb_id":"tt1234567"},
                    "seasons":[{"season_number":1,"episode_count":2},{"season_number":2,"episode_count":1}]}
                    """#)
            case "/find/tt1234567": return (200, #"{"movie_results":[],"tv_results":[{"id":7}]}"#)
            case "/tv/7/season/1":
                if seasonOneDown.current { return (500, "") }
                return (200, #"{"episodes":[{"episode_number":1,"name":"One"},{"episode_number":2,"name":"Two"}]}"#)
            case "/tv/7/season/2": return (200, #"{"episodes":[{"episode_number":1,"name":"Three"}]}"#)
            default: return (404, "{}")
            }
        }
        let settings = Settings(dir: nil)
        settings.update { p in
            var p = p
            p.providers = [.tmdb]
            return p
        }
        return Catalog(settings: settings, tmdb: { [base = server.url()] in Via(base: base, token: "token") })
    }

    private func numbers(_ d: TitleDetail) -> [[Int]] { d.episodes.map { [$0.season, $0.episode] } }

    @Test func aSeasonThatDidNotLoadIsAskedForAgain() async throws {
        let down = Locked(true)
        let catalog = catalog(down)
        // Season 1 fails: its last episode has no next episode yet, rather than the next season's first.
        let first = try await catalog.around(ref, season: 1, episode: 2)
        #expect(first.episodes.isEmpty)
        #expect(first.episodeAfter(1, 2) == nil)

        down.withLock { $0 = false }
        let again = try await catalog.around(ref, season: 1, episode: 2)
        #expect(numbers(again) == [[1, 1], [1, 2], [2, 1]])
        #expect(again.episodeAfter(1, 1)?.episode == 2)
        #expect(again.episodeAfter(1, 2)?.season == 2)
    }

    @Test func aShowWhoseEpisodesDidNotLoadIsNotKept() async throws {
        let down = Locked(true)
        let catalog = catalog(down)
        #expect(try await catalog.detail(ref).episodes.isEmpty)
        #expect(!catalog.hasDetail(ref))

        down.withLock { $0 = false }
        #expect(numbers(try await catalog.detail(ref)) == [[1, 1], [1, 2], [2, 1]])
        #expect(catalog.hasDetail(ref))
    }
}

// Ported from android/app/src/main/java/com/brionmario/den/providers/IntroDb.kt at 5570daf.
import Foundation
import DenCore

/**
 * Intro, recap and end-credit times from IntroDB (introdb.app), a shared list
 * kept by viewers. Reading needs no account or key. Each episode is asked for
 * once per app run; answers, empty ones included, are kept in memory. A failed
 * request is not an answer: it is asked again the next time.
 */
public final class IntroDb: Sendable {
    private let base: String
    private let cache = BoundedCache<String, [Segment]>(max: 64)

    public init(base: String = "https://api.introdb.app/") {
        self.base = base.hasSuffix("/") ? base : base + "/"
    }

    /** The skip times for a film or an episode, or none when it has no IMDb ID or nobody timed it. */
    public func segments(_ title: TitleRef, season: Int?, episode: Int?) async throws -> [Segment] {
        guard let imdb = title.imdbId else { return [] }
        let movie = season == nil || episode == nil
        let key = movie ? imdb : "\(imdb):\(season!):\(episode!)"
        if let known = cache[key] { return known }
        var c = URLComponents(string: base + "segments")!
        var q = [URLQueryItem(name: "imdb_id", value: imdb)]
        if movie {
            q.append(URLQueryItem(name: "is_movie", value: "true"))
        } else {
            q.append(URLQueryItem(name: "season", value: String(season!)))
            q.append(URLQueryItem(name: "episode", value: String(episode!)))
        }
        c.queryItems = q
        let found: [Segment]
        do {
            found = Self.parse(try await Http.getJson(HttpRequest(url: c.url!), service: Self.SERVICE, maxBytes: 64 * 1024, using: .quick))
        } catch ProviderException.service(_, let detail) {
            // The service is in trouble: no times for now, and it is asked again next time.
            guard detail == Http.notFound else { return [] }
            // Not found: nobody has added this title yet.
            found = []
        }
        cache[key] = found
        return found
    }

    static let SERVICE = "IntroDB"

    public static func parse(_ body: JSON) -> [Segment] {
        [
            segment(body["intro"], .intro),
            segment(body["recap"], .recap),
            segment(body["outro"], .credits),
        ].compactMap { $0 }
    }

    private static func segment(_ value: JSON?, _ kind: SegmentKind) -> Segment? {
        guard let start = value["start_ms"].long(), let end = value["end_ms"].long() else { return nil }
        return start >= 0 && start < end ? Segment(kind: kind, startMs: start, endMs: end) : nil
    }
}

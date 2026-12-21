// Ported from android/app/src/main/java/com/brionmario/den/data/ContinueShare.kt at 5570daf.
//
// The Android app shares these rows with a home screen app through a content
// provider (ContinueProvider.kt, not ported: there is no such thing on iPad). The
// rows and the `den://play/...` link stay, for a widget, Spotlight or a URL scheme.
import Foundation
import DenCore

/**
 * One Continue watching item as something outside the app sees it: what to show,
 * how far it got, and the link that resumes it.
 */
public struct ContinueRow: Sendable, Equatable {
    public let title: TitleRef
    public let season: Int?
    public let episode: Int?
    public let positionMs: Int
    public let durationMs: Int?
    public let updatedAt: Int
    /** A wide picture for the card. Known only for IMDb titles, from the same image service Cinemeta uses. */
    public let backdrop: String?
    public let link: String
}

public extension LibraryData {
    /** The Continue watching row, newest first, as [continueWatching] shows it inside the app. */
    func continueRows(limit: Int = 20) -> [ContinueRow] {
        continueWatching().prefix(limit).compactMap { title in
            guard let at = resumePoint(title.id) else { return nil }
            let updated = entry(title.id, season: at.season, episode: at.episode)?.updatedAt ?? 0
            return ContinueRow(
                title: title,
                season: at.season,
                episode: at.episode,
                positionMs: at.positionMs,
                durationMs: at.durationMs,
                updatedAt: updated,
                backdrop: title.imdbId.map { "https://images.metahub.space/background/medium/\($0)/img" },
                link: ResumeLink(id: title.id, kind: title.kind, season: at.season, episode: at.episode).description
            )
        }
    }

    /** A title the library knows by ID (history, recently opened or the watchlist), or nil. */
    func knownTitle(_ id: String) -> TitleRef? {
        history.first { $0.title.id == id }?.title
            ?? recent.first { $0.id == id }
            ?? titles.first { $0.title.id == id }?.title
    }
}

/**
 * `den://play/<id>?kind=series&s=2&e=4`: opens the title and starts it where it
 * was left. Only the ID, kind and episode travel in the link; the rest comes
 * from the library.
 */
public struct ResumeLink: Sendable, Equatable, CustomStringConvertible {
    public let id: String
    public let kind: Kind
    public let season: Int?
    public let episode: Int?

    public init(id: String, kind: Kind, season: Int? = nil, episode: Int? = nil) {
        self.id = id
        self.kind = kind
        self.season = season
        self.episode = episode
    }

    public var description: String {
        var query = ["kind=" + (kind == .series ? "series" : "movie")]
        if let season, let episode {
            query.append("s=\(season)")
            query.append("e=\(episode)")
        }
        return "\(Self.SCHEME)://\(Self.HOST)/\(HttpRequest.formEncode(id))?\(query.joined(separator: "&"))"
    }

    public static let SCHEME = "den"
    public static let HOST = "play"

    /** The link, or nil for anything that isn't a well-formed Den play link. */
    public static func parse(_ link: String?) -> ResumeLink? {
        guard let link, let c = URLComponents(string: link), c.scheme == SCHEME, c.host == HOST else { return nil }
        var path = c.percentEncodedPath
        guard path.hasPrefix("/") else { return nil }
        path.removeFirst()
        guard !path.isEmpty, !path.contains("/"),
              let id = path.replacingOccurrences(of: "+", with: " ").removingPercentEncoding,
              !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, id.count <= 200 else { return nil }
        var query: [String: String] = [:]
        for part in (c.percentEncodedQuery ?? "").split(separator: "&") {
            let kv = part.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            if kv.count == 2 { query[String(kv[0])] = String(kv[1]) }
        }
        let kind: Kind
        switch query["kind"] {
        case "series": kind = .series
        case "movie": kind = .movie
        default: return nil
        }
        let season = query["s"].flatMap { Int($0) }.flatMap { $0 >= 0 ? $0 : nil }
        let episode = query["e"].flatMap { Int($0) }.flatMap { $0 >= 0 ? $0 : nil }
        if kind == .series, let season, let episode { return ResumeLink(id: id, kind: kind, season: season, episode: episode) }
        return ResumeLink(id: id, kind: kind)
    }
}

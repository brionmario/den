// Ported from android/.../core/Types.kt at 5570daf.
// Ported from Kinema (Apache-2.0); see NOTICE.
//
// Numbers: Rust's u32 and i64 are `Int`; u64 (file sizes, subtitle file IDs and
// download counts, the movie hash) is `UInt64`, since the rules compare and
// multiply them across the whole unsigned range.

import Foundation

/// Thrown for input that names nothing playable.
public enum CoreException: Error, Sendable, Equatable, LocalizedError {
    case invalidImdbId
    case invalidInfoHash

    public var errorDescription: String? {
        switch self {
        case .invalidImdbId: "Not a valid IMDb ID."
        case .invalidInfoHash: "Not a valid torrent hash."
        }
    }
}

public enum Debrid: Sendable, Hashable, CaseIterable {
    case realDebrid, allDebrid, torBox
}

public enum Role: Sendable, Hashable {
    case audio, subtitle
}

/// A movie (`season` and `episode` absent) or one series episode.
public struct Target: Sendable, Hashable {
    public var imdbId: String
    public var season: Int?
    public var episode: Int?

    public init(imdbId: String, season: Int?, episode: Int?) {
        self.imdbId = imdbId
        self.season = season
        self.episode = episode
    }
}

public struct DebridFile: Sendable, Hashable {
    public var id: String
    public var path: String
    public var size: UInt64

    public init(id: String, path: String, size: UInt64) {
        self.id = id
        self.path = path
        self.size = size
    }
}

public struct IndexerHint: Sendable, Hashable {
    public var fileIndex: Int?
    public var filename: String?

    public init(fileIndex: Int?, filename: String?) {
        self.fileIndex = fileIndex
        self.filename = filename
    }
}

/// `chosen` is set only for a unique match. Otherwise `error` holds the message
/// to show; the app must not guess a file.
public struct FileChoice: Sendable, Hashable {
    public var chosen: Int?
    public var method: String
    public var error: String?

    public init(chosen: Int?, method: String, error: String?) {
        self.chosen = chosen
        self.method = method
        self.error = error
    }
}

public struct ReleaseInfo: Sendable, Hashable {
    public var resolution: String?
    public var codec: String?
    public var audio: String?
    /// Where the release came from: "WEB-DL", "BluRay", "Remux" and so on.
    public var source: String?
    /// HDR formats the name mentions, best first: "Dolby Vision", "HDR10+", "HDR10", "HLG".
    public var hdr: [String]
    public var languages: [String]
    public var tracker: String?

    public init(
        resolution: String?, codec: String?, audio: String?, source: String?,
        hdr: [String], languages: [String], tracker: String?
    ) {
        self.resolution = resolution
        self.codec = codec
        self.audio = audio
        self.source = source
        self.hdr = hdr
        self.languages = languages
        self.tracker = tracker
    }
}

public struct Candidate: Sendable, Hashable {
    public var infoHash: String
    public var name: String
    public var fileIndex: Int?
    public var filename: String?
    public var size: UInt64?
    public var seeders: Int?

    public init(infoHash: String, name: String, fileIndex: Int?, filename: String?, size: UInt64?, seeders: Int?) {
        self.infoHash = infoHash
        self.name = name
        self.fileIndex = fileIndex
        self.filename = filename
        self.size = size
        self.seeders = seeders
    }
}

public struct Reference: Sendable, Hashable {
    public var name: String
    public var fileName: String?
    public var size: UInt64?

    public init(name: String, fileName: String?, size: UInt64?) {
        self.name = name
        self.fileName = fileName
        self.size = size
    }
}

/// `index` is the position in the input list; `strong` means same group and resolution.
public struct Ranked: Sendable, Hashable {
    public var index: Int
    public var strong: Bool

    public init(index: Int, strong: Bool) {
        self.index = index
        self.strong = strong
    }
}

public struct Ranking: Sendable, Hashable {
    public var order: [Ranked]
    public var preselected: Int

    public init(order: [Ranked], preselected: Int) {
        self.order = order
        self.preselected = preselected
    }
}

/// `(season, episode)`, ordered as Rust compares `(u32, u32)` tuples.
public struct Episode: Sendable, Hashable, Comparable, CustomStringConvertible {
    public var season: Int
    public var episode: Int

    public init(season: Int, episode: Int) {
        self.season = season
        self.episode = episode
    }

    public static func < (a: Episode, b: Episode) -> Bool {
        (a.season, a.episode) < (b.season, b.episode)
    }

    public var description: String { "Episode(season=\(season), episode=\(episode))" }
}

public struct SeasonCount: Sendable, Hashable {
    public var season: Int
    public var episodes: Int

    public init(season: Int, episodes: Int) {
        self.season = season
        self.episodes = episodes
    }
}

public struct Mark: Sendable, Hashable {
    public var season: Int
    public var episode: Int
    public var watched: Bool

    public init(season: Int, episode: Int, watched: Bool) {
        self.season = season
        self.episode = episode
        self.watched = watched
    }
}

public struct Checkpoint: Sendable, Hashable {
    public var season: Int
    public var episode: Int
    public var updatedAt: Int

    public init(season: Int, episode: Int, updatedAt: Int) {
        self.season = season
        self.episode = episode
        self.updatedAt = updatedAt
    }
}

public struct Neighbours: Sendable, Hashable {
    public var previous: Episode?
    public var next: Episode?

    public init(previous: Episode?, next: Episode?) {
        self.previous = previous
        self.next = next
    }
}

/// One audio or subtitle track as the player reports it. `codec` uses mpv's
/// names ("subrip", "eac3"); `source` names where an added file came from.
public struct Track: Sendable, Hashable {
    public var id: Int
    public var role: Role
    public var title: String?
    public var lang: String?
    public var codec: String?
    public var channels: Int?
    public var selected: Bool
    public var external: Bool
    public var forced: Bool
    public var hearingImpaired: Bool
    public var source: String?

    public init(
        id: Int, role: Role, title: String?, lang: String?, codec: String?, channels: Int?,
        selected: Bool, external: Bool, forced: Bool, hearingImpaired: Bool, source: String?
    ) {
        self.id = id
        self.role = role
        self.title = title
        self.lang = lang
        self.codec = codec
        self.channels = channels
        self.selected = selected
        self.external = external
        self.forced = forced
        self.hearingImpaired = hearingImpaired
        self.source = source
    }
}

public struct TrackLabel: Sendable, Hashable {
    public var primary: String
    public var detail: String?

    public init(primary: String, detail: String?) {
        self.primary = primary
        self.detail = detail
    }
}

/// Track IDs to select; nil leaves the player's own choice.
public struct TrackPlan: Sendable, Hashable {
    public var audio: Int?
    public var subtitle: Int?

    public init(audio: Int?, subtitle: Int?) {
        self.audio = audio
        self.subtitle = subtitle
    }
}

public struct Language: Sendable, Hashable {
    public var code: String
    public var name: String

    public init(code: String, name: String) {
        self.code = code
        self.name = name
    }
}

/// What OpenSubtitles is asked for; `season` and `episode` are set for an episode.
public struct SubtitleSearchTarget: Sendable, Hashable {
    public var imdb: Int
    public var season: Int?
    public var episode: Int?

    public init(imdb: Int, season: Int?, episode: Int?) {
        self.imdb = imdb
        self.season = season
        self.episode = episode
    }
}

public struct Subtitle: Sendable, Hashable {
    public var fileId: UInt64
    public var language: String
    public var release: String
    public var fileName: String?
    public var downloadCount: UInt64
    public var hearingImpaired: Bool
    public var foreignPartsOnly: Bool
    public var aiTranslated: Bool
    public var machineTranslated: Bool
    public var fromTrusted: Bool
    public var moviehashMatch: Bool
    public var format: String?

    public init(
        fileId: UInt64, language: String, release: String, fileName: String?, downloadCount: UInt64,
        hearingImpaired: Bool, foreignPartsOnly: Bool, aiTranslated: Bool, machineTranslated: Bool,
        fromTrusted: Bool, moviehashMatch: Bool, format: String?
    ) {
        self.fileId = fileId
        self.language = language
        self.release = release
        self.fileName = fileName
        self.downloadCount = downloadCount
        self.hearingImpaired = hearingImpaired
        self.foreignPartsOnly = foreignPartsOnly
        self.aiTranslated = aiTranslated
        self.machineTranslated = machineTranslated
        self.fromTrusted = fromTrusted
        self.moviehashMatch = moviehashMatch
        self.format = format
    }
}

/// A validated playback target: `season` and `episode` are both set for an episode.
enum PlaybackTarget: Sendable, Hashable {
    case movie(imdbId: String)
    case episodeOf(imdbId: String, season: Int, episode: Int)

    var imdbId: String {
        switch self {
        case let .movie(id), let .episodeOf(id, _, _): id
        }
    }
}

/// `tt` followed by at least seven ASCII digits.
func validImdbId(_ value: String) -> Bool {
    let s = value.scalars
    guard s.hasPrefix("tt") else { return false }
    let digits = s.slice(2)
    return digits.count >= 7 && digits.allSatisfy { $0.isAsciiDigit }
}

extension Target {
    func toPlayback() throws(CoreException) -> PlaybackTarget {
        if !validImdbId(imdbId) { throw .invalidImdbId }
        if let s = season, let e = episode { return .episodeOf(imdbId: imdbId, season: s, episode: e) }
        return .movie(imdbId: imdbId)
    }
}

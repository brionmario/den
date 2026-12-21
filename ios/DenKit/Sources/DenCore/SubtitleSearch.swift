// Ported from android/.../core/SubtitleSearch.kt at 5570daf.
// Ported from Kinema (Apache-2.0); see NOTICE.

import Foundation

// Subtitle search policies and external subtitle admission. No network or
// filesystem access lives here.

/// Bytes hashed at each end of the file by the OpenSubtitles movie hash.
let MOVIE_HASH_CHUNK = 64 * 1024

/// What to search for; nil when the IMDb id does not fit the numeric form (or is zero).
func subtitleSearchTarget(_ target: PlaybackTarget) -> SubtitleSearchTarget? {
    guard let imdb = parseImdb(target.imdbId) else { return nil }
    switch target {
    case .movie: return SubtitleSearchTarget(imdb: imdb, season: nil, episode: nil)
    case let .episodeOf(_, season, episode): return SubtitleSearchTarget(imdb: imdb, season: season, episode: episode)
    }
}

/// Parses `tt0133093` or `0133093` into `133093`; zero and overflow are rejected.
private func parseImdb(_ value: String) -> Int? {
    var s = value.scalars
    if s.hasPrefix("tt") { s = s.slice(2) }
    guard s.isAsciiDigits, let n = UInt32(s.string), n != 0 else { return nil }
    return Int(n)
}

/// Orders results for display and drops machine translations.
///
/// Languages follow the user's preference order (unlisted languages last, in
/// first-seen order); within a language: hash match, human before AI-translated,
/// trusted uploader, then download count descending. The sort is stable.
func rankSubtitleResults(_ results: [Subtitle], _ languages: [String]) -> [Subtitle] {
    var unlisted = [String]()
    let keyed: [(rank: Int, at: Int, subtitle: Subtitle)] = results.filter { !$0.machineTranslated }.enumerated().map { at, result in
        var rank = languages.firstIndex { MediaText.eqIgnoreAsciiCase($0, result.language) } ?? -1
        if rank < 0 {
            var position = unlisted.firstIndex { MediaText.eqIgnoreAsciiCase($0, result.language) } ?? -1
            if position < 0 {
                unlisted.append(result.language)
                position = unlisted.count - 1
            }
            rank = languages.count + position
        }
        return (rank, at, result)
    }
    return keyed.sorted { a, b in
        if a.rank != b.rank { return a.rank < b.rank }
        if a.subtitle.moviehashMatch != b.subtitle.moviehashMatch { return a.subtitle.moviehashMatch }
        if a.subtitle.aiTranslated != b.subtitle.aiTranslated { return !a.subtitle.aiTranslated }
        if a.subtitle.fromTrusted != b.subtitle.fromTrusted { return a.subtitle.fromTrusted }
        if a.subtitle.downloadCount != b.subtitle.downloadCount { return a.subtitle.downloadCount > b.subtitle.downloadCount }
        return a.at < b.at
    }.map(\.subtitle)
}

/// The OpenSubtitles movie hash: file size plus the wrapping sum of the
/// little-endian 64-bit words of the first and last 64 KiB. Nil when the file
/// is smaller than 64 KiB or either slice is not exactly 64 KiB.
func openSubtitlesHash(_ size: UInt64, _ head: [UInt8], _ tail: [UInt8]) -> UInt64? {
    if size < UInt64(MOVIE_HASH_CHUNK) || head.count != MOVIE_HASH_CHUNK || tail.count != MOVIE_HASH_CHUNK {
        return nil
    }
    func sum(_ bytes: [UInt8]) -> UInt64 {
        var acc: UInt64 = 0
        var i = 0
        while i < bytes.count {
            var word: UInt64 = 0
            for b in 0..<8 { word |= UInt64(bytes[i + b]) << (8 * UInt64(b)) }
            acc &+= word
            i += 8
        }
        return acc
    }
    return size &+ sum(head) &+ sum(tail)
}

/// Largest subtitle file the player accepts. Text subtitles are far smaller;
/// image-based PGS (`.sup`) tracks for a feature can reach tens of MiB.
let MAX_SUBTITLE_BYTES: UInt64 = 64 * 1024 * 1024

/// Subtitle formats the player is asked to load.
enum SubtitleFormat: String, Sendable, CaseIterable {
    case srt = "srt"
    case ass = "ass"
    case ssa = "ssa"
    case webVtt = "vtt"
    case microDvd = "sub"
    case pgs = "sup"

    var `extension`: String { rawValue }

    /// Matches the file extension ignoring ASCII case; anything else is rejected.
    static func fromExtension(_ ext: String) -> SubtitleFormat? {
        let lower = MediaText.asciiLower(ext.scalars)
        return allCases.first { lower.equals($0.rawValue) }
    }
}

/// Why a candidate cannot be loaded. Ordered from most to least specific.
enum SubtitleRejection: Sendable, Hashable {
    /// Not a supported subtitle extension (including folders named like one).
    case notSubtitle
    /// A directory or other non-regular file.
    case notFile
    case empty
    case tooLarge
}

/// Whether a file the caller observed may be loaded: nil when it may, otherwise why not.
func admitSubtitle(_ ext: String?, isFile: Bool, size: UInt64) -> SubtitleRejection? {
    if ext.flatMap(SubtitleFormat.fromExtension) == nil { return .notSubtitle }
    if !isFile { return .notFile }
    if size == 0 { return .empty }
    if size > MAX_SUBTITLE_BYTES { return .tooLarge }
    return nil
}

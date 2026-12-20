// Ported from android/.../core/Media.kt at 5570daf.
// Ported from kinema-core (https://github.com/ThilinaTLM/kinema), Apache-2.0,
// at commit 120676497f344f53793897942c1da4b25d1d17d4. See docs/upstream.md.

import Foundation

// Track labels, track carry-over and subtitle search rules. The rules live in
// Tracks.swift, TracksCarry.swift, SubtitleLanguages.swift and SubtitleSearch.swift.

/// Menu labels for tracks of one role, in order. `title` is what is playing, used only to shorten added files' names.
public func trackLabels(_ role: Role, _ tracks: [Track], _ title: String?, _ episodeName: String?) -> [TrackLabel] {
    labelTracks(role, tracks, title.map { MediaNames($0, episodeName) })
}

/// Carries the audio and subtitle choice of `previous` to the tracks of `next`, by language and the forced and SDH flags.
public func carryTracks(_ previous: [Track], _ next: [Track]) -> TrackPlan {
    TrackCarry.capture(previous).plan(next)
}

/// Readable English name for a language code; nil for "und" and the like.
public func languageName(_ code: String) -> String? { languageNameOf(code) }

/// Languages offered for selection, in display order.
public func commonLanguages() -> [Language] {
    SUBTITLE_LANGUAGES.map { code, _ in Language(code: code, name: languageDisplayName(code)) }
}

/// Validated, deduplicated, ordered languages; English when none are usable.
public func normalizeLanguages(_ codes: [String]) -> [String] {
    SubtitleLanguages.of(codes).codes ?? SubtitleLanguages.DEFAULT.codes!
}

/// What OpenSubtitles is asked for.
public func subtitleTarget(_ target: Target) throws(CoreException) -> SubtitleSearchTarget? {
    subtitleSearchTarget(try target.toPlayback())
}

/// Orders search results for display (preferred languages first, then hash match,
/// human translation, trusted uploader, downloads) and drops machine translations.
public func rankSubtitles(_ results: [Subtitle], _ languages: [String]) -> [Subtitle] {
    rankSubtitleResults(results, languages)
}

/// The OpenSubtitles movie hash, or nil for a file under 64 KiB or wrong slices.
public func movieHash(_ size: UInt64, _ head: [UInt8], _ tail: [UInt8]) -> UInt64? {
    openSubtitlesHash(size, head, tail)
}

/// The OpenSubtitles movie hash from `Data` slices.
public func movieHash(_ size: UInt64, _ head: Data, _ tail: Data) -> UInt64? {
    openSubtitlesHash(size, [UInt8](head), [UInt8](tail))
}

/// Bytes read from each end of a file for [movieHash].
public func movieHashChunk() -> Int { MOVIE_HASH_CHUNK }

/// Whether a downloaded subtitle may be loaded: nil when it may, otherwise the reason to show.
public func subtitleRejection(_ ext: String?, _ size: UInt64) -> String? {
    switch admitSubtitle(ext, isFile: true, size: size) {
    case nil: nil
    case .notSubtitle, .notFile: "That file isn't a subtitle format The Den can load."
    case .empty: "The subtitle file is empty."
    case .tooLarge: "The subtitle file is too large."
    }
}

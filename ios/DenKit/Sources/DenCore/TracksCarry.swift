// Ported from android/.../core/TracksCarry.kt at 5570daf.
// Ported from Kinema (Apache-2.0); see NOTICE.

import Foundation

// Audio and subtitle choices that survive an episode change.
//
// A new file has new track IDs, so the previous choice is carried by what the
// user can recognise: the language and the forced and SDH flags. Nothing here
// selects by ID, title or position. With no match the caller leaves the
// player's own default alone.

/// What identifies a selected track across files.
private struct TrackPreference: Hashable, Sendable {
    /// Canonical language (ISO 639-1 where known), never empty.
    var language: Scalars
    var forced: Bool
    var hearingImpaired: Bool

    func matches(_ track: Track) -> Bool { preferenceOf(track) == self }
}

/// Nil when the track names no usable language (`und`, `mul`, empty). Without a
/// language there is nothing to match on, so a choice is not carried.
private func preferenceOf(_ track: Track) -> TrackPreference? {
    guard let lang = track.lang, let language = canonicalLanguage(lang) else { return nil }
    return TrackPreference(language: language, forced: track.forced, hearingImpaired: track.hearingImpaired)
}

/// The previous selection of each kind, captured before the source changes.
struct TrackCarry: Sendable {
    fileprivate let audio: TrackPreference?
    fileprivate let subtitle: TrackPreference?

    var isEmpty: Bool { audio == nil && subtitle == nil }

    /// Plans the selection for the observed [tracks] of the new file. A kind whose
    /// matching track is already selected needs no command, so it is omitted.
    func plan(_ tracks: [Track]) -> TrackPlan {
        func pick(_ role: Role, _ preference: TrackPreference?) -> Int? {
            guard let preference, let found = tracks.first(where: { $0.role == role && preference.matches($0) }) else {
                return nil
            }
            return found.selected ? nil : found.id
        }
        return TrackPlan(audio: pick(.audio, audio), subtitle: pick(.subtitle, subtitle))
    }

    /// Captures the selected audio and subtitle track. A sidecar subtitle the
    /// user added to the old file is not carried: it does not exist in the next.
    static func capture(_ tracks: [Track]) -> TrackCarry {
        func selected(_ role: Role) -> TrackPreference? {
            tracks.first { $0.role == role && $0.selected && !$0.external }.flatMap(preferenceOf)
        }
        return TrackCarry(audio: selected(.audio), subtitle: selected(.subtitle))
    }
}

/// `eng`, `en`, `en-IN` and `en_US` are one language. Unknown codes compare as
/// their lowercase primary subtag; `und`/`mul`/`zxx` name no language.
private func canonicalLanguage(_ code: String) -> Scalars? {
    let primary = MediaText.asciiLower(MediaText.trim(code.scalars).splitKeepingEmpty { $0 == "-" || $0 == "_" }[0])
    if primary.isEmpty || ["und", "mul", "zxx", "mis"].contains(where: { primary.equals($0) }) { return nil }
    return normalizeLanguageCode(primary.string)?.scalars ?? primary
}

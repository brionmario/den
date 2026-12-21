// Ported from android/.../core/ReleaseTags.kt at 5570daf.
// Ported from Kinema (Apache-2.0); see NOTICE.

import Foundation

/// Conservative display tags parsed from an indexer release description. These
/// are hints, never evidence of playback capability or debrid availability.
struct ReleaseTags: Sendable, Hashable {
    var releaseName: String
    var codec: String?
    var audio: String?
    var languages: [String]
    var tracker: String?
}

private let languageWords: [(String, [String])] = [
    ("EN", ["english", "eng"]),
    ("IT", ["italian", "ita"]),
    ("ES", ["spanish", "spa"]),
    ("FR", ["french", "fra", "fre"]),
    ("DE", ["german", "deu", "ger"]),
    ("PT", ["portuguese", "por"]),
    ("JA", ["japanese", "jpn"]),
    ("ZH", ["chinese", "zho"]),
    ("KO", ["korean", "kor"]),
    ("RU", ["russian", "rus"]),
    ("HI", ["hindi", "hin"]),
]

private let globe: Unicode.Scalar = "🌐"

func parseReleaseTags(_ name: String) -> ReleaseTags {
    let scalars = name.scalars
    let lower = ReleaseText.lowercase(scalars)
    let tokens = Set(ReleaseText.words(lower).map(\.string))
    func has(_ word: String) -> Bool { tokens.contains(word) }
    let codec: String? =
        if ["hevc", "x265", "h265"].contains(where: has) || lower.has("h.265") { "HEVC" }
        else if ["avc", "x264", "h264"].contains(where: has) || lower.has("h.264") { "AVC" }
        else if has("av1") { "AV1" }
        else { nil }
    let format: String? =
        if has("atmos") { "Atmos" }
        else if lower.has("dts-hd") { "DTS-HD" }
        else if has("dts") { "DTS" }
        else if has("ddp") || lower.has("ddp5") || has("eac3") { "DDP" }
        else if has("aac") { "AAC" }
        else { nil }
    let audio = format.map { a in
        if let channels = ["7.1", "5.1", "2.0"].first(where: { lower.has($0) }) { "\(a) \(channels)" } else { a }
    }
    var languages = [String]()
    // Regional indicators are converted to ISO country codes, then mapped to
    // language codes where the country/language spellings differ.
    var regional: Character?
    for c in scalars {
        if (0x1F1E6...0x1F1FF).contains(c.value) {
            let letter = Character(Unicode.Scalar(0x41 + (c.value - 0x1F1E6))!)
            if let first = regional {
                regional = nil
                let pair = "\(first)\(letter)"
                let code = switch pair {
                case "GB", "US": "EN"
                case "JP": "JA"
                case "CN": "ZH"
                case "KR": "KO"
                case "BR": "PT"
                default: pair
                }
                if !languages.contains(code) { languages.append(code) }
            } else {
                regional = letter
            }
        } else {
            regional = nil
        }
    }
    for (code, names) in languageWords where names.contains(where: has) && !languages.contains(code) {
        languages.append(code)
    }
    let lines = ReleaseText.lines(scalars)
    var tracker: String?
    for line in lines {
        if let at = line.firstIndex(of: globe) {
            tracker = ReleaseText.trim(line.slice(at + 1)).string
            break
        }
    }
    if tracker?.isEmpty == true { tracker = nil }
    let releaseName = ReleaseText.trim(ReleaseText.beforeAnnotations(lines.first ?? scalars)).string
    return ReleaseTags(releaseName: releaseName, codec: codec, audio: audio, languages: languages, tracker: tracker)
}

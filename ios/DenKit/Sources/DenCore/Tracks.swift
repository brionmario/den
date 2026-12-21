// Ported from android/.../core/Tracks.kt at 5570daf.
// Ported from Kinema (Apache-2.0); see NOTICE.

import Foundation

// Readable labels for audio and subtitle tracks.
//
// Track metadata comes straight from containers and file names, so titles are
// often release-group watermarks ("www.example.site") or file names, and
// languages are raw codes. These rules lead with a language name, keep only
// meaningful titles, and put the source in a separate detail.
//
// Indices below count Unicode scalars where upstream counts UTF-8 bytes. They
// only ever land on character boundaries and are compared with ASCII, so the
// two agree.

/// Longest title or file name shown before it is shortened with "…".
private let MAX_TITLE_CHARS = 40

/// Names of what is playing, used only to shorten added files' names for
/// display ("Immortal.2026.720p.WEBRip" → "720p WEBRip"). Never identity.
struct MediaNames: Sendable, Hashable {
    var title: String
    var episodeName: String?

    init(_ title: String, _ episodeName: String?) {
        self.title = title
        self.episodeName = episodeName
    }
}

/// Labels for one menu, in order. Rows that would read the same are numbered.
func labelTracks(_ role: Role, _ tracks: [Track], _ names: MediaNames?) -> [TrackLabel] {
    let labels = tracks.map { trackLabel(role, $0, names) }
    let primaries = labels.map { $0.primary.scalars }
    var counts = [Scalars: Int]()
    for p in primaries { counts[p, default: 0] += 1 }
    var seen = [Scalars: Int]()
    return zip(labels, primaries).map { label, primary in
        if counts[primary, default: 0] < 2 { return label }
        let index = seen[primary, default: 0] + 1
        seen[primary] = index
        var copy = label
        copy.primary = numbered(primary, index)
        return copy
    }
}

/// "English · SDH" numbers its name part: "English 2 · SDH".
private func numbered(_ primary: Scalars, _ index: Int) -> String {
    guard let at = primary.indexOf(" · ") else { return "\(primary.string) \(index)" }
    return "\(primary.slice(0, at).string) \(index)\(primary.slice(at).string)"
}

/// One track's label; the track's own `role` is not used, the menu's [role] is.
func trackLabel(_ role: Role, _ track: Track, _ names: MediaNames?) -> TrackLabel {
    let language = track.lang.flatMap(languageNameOf)
    let layout = role == .audio ? track.channels.flatMap(channelLayout) : nil
    let raw: Scalars? = track.title.map { MediaText.trim($0.scalars) }.flatMap { $0.isEmpty ? nil : $0 }
    // An added file's name minus the playing title: its release details.
    let release: Scalars? = track.external ? raw.flatMap { t in names.flatMap { releaseDetails(fileStem(t), $0, track.lang) } } : nil
    let stem: Scalars? = track.external ? raw.map { spaced(fileStem($0)) } : nil
    var title: Scalars? = stem ?? raw
    if let t = title, !meaningfulTitle(t, track.lang, language) { title = nil }
    if let t = title, let layout, MediaText.eqIgnoreAsciiCase(t, layout.scalars) { title = nil }
    var parts = [String]()
    if let language, track.external {
        parts.append(language)
        if let release { parts.append(shorten(release)) }
    } else if let language, let title {
        parts.append(language)
        parts.append(shorten(title))
    } else if let language {
        parts.append(language)
    } else if let title {
        // A file's name is the only name it has, less what is playing.
        parts.append(shorten(release ?? title))
    } else {
        parts.append("Track \(track.id)")
    }
    if let layout { parts.append(layout) }
    if track.forced { parts.append("Forced") }
    if track.hearingImpaired { parts.append("SDH") }
    let format = track.codec.flatMap { codecName(role, $0) }
    let origin = track.source.map { MediaText.trim($0.scalars) }.flatMap { $0.isEmpty ? nil : $0.string } ?? "File"
    let detail: String? =
        if track.external { format.map { "\(origin) · \($0)" } ?? origin }
        else if role == .subtitle { "Built-in" }
        else { format }
    return TrackLabel(primary: parts.joined(separator: " · "), detail: detail)
}

/// A title worth showing: not a web address/watermark and not just the language.
func meaningfulTitle(_ title: Scalars, _ code: String?, _ language: String?) -> Bool {
    var t = MediaText.trim(title)
    let brackets: (Unicode.Scalar) -> Bool = { $0 == "[" || $0 == "]" || $0 == "(" || $0 == ")" }
    t = ReleaseText.trimEnd(ReleaseText.trimStart(t, brackets), brackets)
    if t.isEmpty { return false }
    let lower = MediaText.asciiLower(t)
    if lower.has("www.") || lower.has("http://") || lower.has("https://") { return false }
    // A single dotted token ending in a letters-only suffix: "YTS.MX", "site.org".
    if !MediaText.containsWhitespace(t), let dot = t.lastIndex(ofScalar: "."), dot > 0 {
        let tail = t.slice(dot + 1)
        if (2...10).contains(MediaText.utf8Length(tail)) && tail.allSatisfy({ $0.isAsciiLetter }) { return false }
    }
    func same(_ other: String) -> Bool { lower == MediaText.asciiLower(other.scalars) }
    return !((code.map(same) ?? false) || (language.map(same) ?? false))
}

func meaningfulTitle(_ title: String, _ code: String?, _ language: String?) -> Bool {
    meaningfulTitle(title.scalars, code, language)
}

/// The part of a file stem after the playing title (and a following year,
/// episode tag or episode name), with dot/underscore separators made spaces.
/// Nil when the stem does not start with the title or nothing is left.
func releaseDetails(_ stem: Scalars, _ names: MediaNames, _ lang: String?) -> Scalars? {
    guard var at = matchWords(stem, 0, names.title.scalars) else { return nil }
    while true {
        let start = skipSeparators(stem, at)
        let next = yearEnd(stem, start)
            ?? episodeTagEnd(stem, start)
            ?? names.episodeName.flatMap { matchWords(stem, start, $0.scalars) }
        if let next, next > start { at = next } else { break }
    }
    var rest = MediaText.trimEnd(stem.slice(skipSeparators(stem, at)), isSeparator)
    // A trailing language tag ("….en") is already the language column.
    let code: Scalars? = lang.map { MediaText.trim($0.scalars) }.flatMap { $0.isEmpty ? nil : $0 }
    if let code, let split = lastSeparator(rest), MediaText.eqIgnoreAsciiCase(rest.slice(split.1), code) {
        rest = MediaText.trimEnd(rest.slice(0, split.0), isSeparator)
    }
    if rest.isEmpty || MediaText.eqIgnoreAsciiCase(rest, (lang ?? "").scalars) { return nil }
    return spaced(rest)
}

func releaseDetails(_ stem: String, _ names: MediaNames, _ lang: String?) -> String? {
    releaseDetails(stem.scalars, names, lang)?.string
}

private func isSeparator(_ c: Unicode.Scalar) -> Bool {
    MediaText.isWhitespace(c) || c == "." || c == "_" || c == "-" || c == "[" || c == "]" || c == "(" || c == ")" || c == "·"
}

/// `rsplit_once(is_separator)`: the last separator's start and the index after it.
private func lastSeparator(_ text: Scalars) -> (Int, Int)? {
    guard let at = text.lastIndex(where: isSeparator) else { return nil }
    return (at, at + 1)
}

private func skipSeparators(_ text: Scalars, _ from: Int) -> Int {
    var i = from
    while i < text.count {
        if !isSeparator(text[i]) { return i }
        i += 1
    }
    return text.count
}

/// Matches [words]' letters and digits at [from], ignoring case, punctuation and
/// separators; ends on a word boundary. Returns the index after the match.
private func matchWords(_ text: Scalars, _ from: Int, _ words: Scalars) -> Int? {
    let wanted = words.filter(MediaText.isAlphanumeric).flatMap(MediaText.lowercase)
    if wanted.isEmpty { return nil }
    var next = 0
    var end = from
    var i = from
    while i < text.count {
        if next == wanted.count { break }
        let c = text[i]
        if MediaText.isAlphanumeric(c) {
            for lower in MediaText.lowercase(c) {
                if next >= wanted.count || wanted[next] != lower { return nil }
                next += 1
            }
            end = i + 1
        }
        i += 1
    }
    if next < wanted.count || (end < text.count && MediaText.isAlphanumeric(text[end])) { return nil }
    return end
}

private func boundary(_ text: Scalars, _ end: Int) -> Int? {
    end >= text.count || !MediaText.isAlphanumeric(text[end]) ? end : nil
}

private func digits(_ text: Scalars, _ from: Int, _ min: Int, _ max: Int) -> Int? {
    var count = 0
    while from + count < text.count && text[from + count].isAsciiDigit { count += 1 }
    return (min...max).contains(count) ? from + count : nil
}

private func at(_ text: Scalars, _ i: Int) -> Unicode.Scalar? { i >= 0 && i < text.count ? text[i] : nil }

/// "2026" from 1900 to 2099.
private func yearEnd(_ text: Scalars, _ from: Int) -> Int? {
    guard let end = digits(text, from, 4, 4) else { return nil }
    let century = text.slice(from, from + 2)
    if !century.equals("19") && !century.equals("20") { return nil }
    return boundary(text, end)
}

/// "S01E04", "s1.e4", "S01E04E05" or "1x04".
private func episodeTagEnd(_ text: Scalars, _ from: Int) -> Int? {
    if at(text, from) == "s" || at(text, from) == "S" {
        guard var i = digits(text, from + 1, 1, 2) else { return nil }
        if let c = at(text, i), c == "." || c == " " || c == "_" || c == "-" { i += 1 }
        var episodes = 0
        while at(text, i) == "e" || at(text, i) == "E" {
            guard let e = digits(text, i + 1, 1, 3) else { return nil }
            i = e
            episodes += 1
        }
        return episodes > 0 ? boundary(text, i) : nil
    }
    guard let i = digits(text, from, 1, 2) else { return nil }
    if !(at(text, i) == "x" || at(text, i) == "X") { return nil }
    guard let e = digits(text, i + 1, 2, 3) else { return nil }
    return boundary(text, e)
}

/// Dots and underscores become spaces, except decimal points ("AAC5.1", "H.264").
private func spaced(_ text: Scalars) -> Scalars {
    if text.contains(" ") { return text }
    var out = Scalars()
    out.reserveCapacity(text.count)
    for (i, c) in text.enumerated() {
        let prev = at(text, i - 1)
        let next = at(text, i + 1)
        // "5.1"/"2.0" channel layouts and "H.264"/"H.265" codecs keep their dot.
        let layout = prev.map(MediaText.isAsciiDigit) == true &&
            next.map(MediaText.isAsciiDigit) == true &&
            !(at(text, i + 2).map(MediaText.isAsciiAlphanumeric) ?? false)
        let codec = (prev == "H" || prev == "h") &&
            (i < 2 || !MediaText.isAlphanumeric(text[i - 2])) &&
            next.map(MediaText.isAsciiDigit) == true
        let decimal = c == "." && (layout || codec)
        out.append((c == "." || c == "_") && !decimal ? " " : c)
    }
    return out
}

private let trackFileExtensions: Set<String> =
    ["srt", "ass", "ssa", "vtt", "sub", "sup", "idx", "mka", "ac3", "aac", "flac", "mp3", "opus", "dts"]

/// mpv titles external tracks with the file name; drop a known extension.
private func fileStem(_ name: Scalars) -> Scalars {
    guard let dot = name.lastIndex(ofScalar: "."), dot > 0 else { return name }
    let ext = MediaText.asciiLower(name.slice(dot + 1))
    return trackFileExtensions.contains(where: { ext.equals($0) }) ? name.slice(0, dot) : name
}

private func shorten(_ text: Scalars) -> String {
    if text.count <= MAX_TITLE_CHARS { return text.string }
    var kept = text.slice(0, MAX_TITLE_CHARS - 1)
    // Prefer ending on a whole word when one ends past the halfway point.
    if let space = kept.lastIndex(ofScalar: " "), space > MAX_TITLE_CHARS / 2 { kept = kept.slice(0, space) }
    return MediaText.trimEnd(kept).string + "…"
}

private func channelLayout(_ channels: Int) -> String? {
    switch channels {
    case 1: "Mono"
    case 2: "Stereo"
    case 6: "5.1"
    case 8: "7.1"
    default: nil
    }
}

private func codecName(_ role: Role, _ codec: String) -> String? {
    let c = MediaText.asciiLower(codec.scalars).string
    switch role {
    case .subtitle:
        switch c {
        case "subrip", "srt": return "SRT"
        case "ass", "ssa": return "ASS"
        case "webvtt": return "VTT"
        case "hdmv_pgs_subtitle": return "PGS"
        case "dvd_subtitle": return "VobSub"
        case "microdvd": return "SUB"
        case "mov_text": return "Text"
        default: return nil
        }
    case .audio:
        switch c {
        case "aac": return "AAC"
        case "ac3": return "AC-3"
        case "eac3": return "E-AC-3"
        case "dts": return "DTS"
        case "truehd": return "TrueHD"
        case "flac": return "FLAC"
        case "opus": return "Opus"
        case "vorbis": return "Vorbis"
        case "mp3": return "MP3"
        default: return MediaText.asciiLower(codec.scalars).hasPrefix("pcm") ? "PCM" : nil
        }
    }
}

/// "en", "eng", "en-IN", "zh-Hant" → a readable English name. Unknown codes
/// fall back to the code in capitals; "und"/"mul"/"zxx" mean no language.
func languageNameOf(_ code: String) -> String? {
    let trimmed = MediaText.trim(code.scalars)
    let parts = trimmed.splitKeepingEmpty { $0 == "-" || $0 == "_" }
    let base = MediaText.asciiLower(parts[0])
    if base.isEmpty || ["und", "mul", "zxx", "mis"].contains(where: { base.equals($0) }) { return nil }
    guard let name = baseLanguage(base) else { return MediaText.asciiUpper(trimmed).string }
    // Lengths are UTF-8 bytes, as upstream's `str::len`.
    var qualifier: String?
    for part in parts.dropFirst() {
        switch MediaText.utf8Length(part) {
        case 4: qualifier = scriptName(part)
        case 2, 3: qualifier = regionName(part) ?? MediaText.asciiUpper(part).string
        default: qualifier = nil
        }
        if qualifier != nil { break }
    }
    return qualifier.map { "\(name) (\($0))" } ?? name
}

private func scriptName(_ script: Scalars) -> String? {
    let s = MediaText.asciiLower(script)
    if s.equals("hans") { return "Simplified" }
    if s.equals("hant") { return "Traditional" }
    if s.equals("latn") { return "Latin" }
    if s.equals("cyrl") { return "Cyrillic" }
    return nil
}

private let regionNames: [(String, String)] = [
    ("US", "US"), ("GB", "UK"), ("UK", "UK"), ("IN", "India"), ("LK", "Sri Lanka"), ("AU", "Australia"),
    ("CA", "Canada"), ("BR", "Brazil"), ("PT", "Portugal"), ("ES", "Spain"), ("MX", "Mexico"),
    ("419", "Latin America"), ("FR", "France"), ("BE", "Belgium"), ("CH", "Switzerland"), ("DE", "Germany"),
    ("AT", "Austria"), ("CN", "China"), ("TW", "Taiwan"), ("HK", "Hong Kong"), ("SG", "Singapore"),
    ("MY", "Malaysia"),
]

private func regionName(_ region: Scalars) -> String? {
    let r = MediaText.asciiUpper(region)
    return regionNames.first { r.equals($0.0) }?.1
}

private let baseLanguages: [String: String] = {
    let table: [([String], String)] = [
        (["en", "eng"], "English"),
        (["ta", "tam"], "Tamil"),
        (["hi", "hin"], "Hindi"),
        (["te", "tel"], "Telugu"),
        (["ml", "mal"], "Malayalam"),
        (["kn", "kan"], "Kannada"),
        (["si", "sin"], "Sinhala"),
        (["bn", "ben"], "Bengali"),
        (["mr", "mar"], "Marathi"),
        (["gu", "guj"], "Gujarati"),
        (["pa", "pan"], "Punjabi"),
        (["ur", "urd"], "Urdu"),
        (["ne", "nep"], "Nepali"),
        (["es", "spa"], "Spanish"),
        (["fr", "fre", "fra"], "French"),
        (["de", "ger", "deu"], "German"),
        (["it", "ita"], "Italian"),
        (["pt", "por"], "Portuguese"),
        (["nl", "dut", "nld"], "Dutch"),
        (["sv", "swe"], "Swedish"),
        (["no", "nor"], "Norwegian"),
        (["nb", "nob"], "Norwegian Bokmål"),
        (["nn", "nno"], "Norwegian Nynorsk"),
        (["da", "dan"], "Danish"),
        (["fi", "fin"], "Finnish"),
        (["is", "ice", "isl"], "Icelandic"),
        (["pl", "pol"], "Polish"),
        (["cs", "cze", "ces"], "Czech"),
        (["sk", "slo", "slk"], "Slovak"),
        (["sl", "slv"], "Slovenian"),
        (["hr", "hrv"], "Croatian"),
        (["sr", "srp"], "Serbian"),
        (["bs", "bos"], "Bosnian"),
        (["mk", "mac", "mkd"], "Macedonian"),
        (["bg", "bul"], "Bulgarian"),
        (["ro", "rum", "ron"], "Romanian"),
        (["hu", "hun"], "Hungarian"),
        (["el", "gre", "ell"], "Greek"),
        (["tr", "tur"], "Turkish"),
        (["ru", "rus"], "Russian"),
        (["uk", "ukr"], "Ukrainian"),
        (["be", "bel"], "Belarusian"),
        (["lt", "lit"], "Lithuanian"),
        (["lv", "lav"], "Latvian"),
        (["et", "est"], "Estonian"),
        (["sq", "alb", "sqi"], "Albanian"),
        (["hy", "arm", "hye"], "Armenian"),
        (["ka", "geo", "kat"], "Georgian"),
        (["eu", "baq", "eus"], "Basque"),
        (["ca", "cat"], "Catalan"),
        (["gl", "glg"], "Galician"),
        (["ga", "gle"], "Irish"),
        (["cy", "wel", "cym"], "Welsh"),
        (["ar", "ara"], "Arabic"),
        (["he", "heb"], "Hebrew"),
        (["fa", "per", "fas"], "Persian"),
        (["ku", "kur"], "Kurdish"),
        (["zh", "chi", "zho"], "Chinese"),
        (["yue"], "Cantonese"),
        (["cmn"], "Mandarin"),
        (["ja", "jpn"], "Japanese"),
        (["ko", "kor"], "Korean"),
        (["th", "tha"], "Thai"),
        (["vi", "vie"], "Vietnamese"),
        (["id", "ind"], "Indonesian"),
        (["ms", "may", "msa"], "Malay"),
        (["fil", "tl", "tgl"], "Filipino"),
        (["my", "bur", "mya"], "Burmese"),
        (["km", "khm"], "Khmer"),
        (["lo", "lao"], "Lao"),
        (["mn", "mon"], "Mongolian"),
        (["kk", "kaz"], "Kazakh"),
        (["uz", "uzb"], "Uzbek"),
        (["az", "aze"], "Azerbaijani"),
        (["sw", "swa"], "Swahili"),
        (["am", "amh"], "Amharic"),
        (["af", "afr"], "Afrikaans"),
        (["zu", "zul"], "Zulu"),
        (["la", "lat"], "Latin"),
    ]
    var map = [String: String]()
    for (codes, name) in table { for c in codes { map[c] = name } }
    return map
}()

private func baseLanguage(_ code: Scalars) -> String? {
    // ASCII-only keys, so a scalar-exact lookup: anything non-ASCII has no name.
    guard code.allSatisfy({ $0.value < 0x80 }) else { return nil }
    return baseLanguages[code.string]
}

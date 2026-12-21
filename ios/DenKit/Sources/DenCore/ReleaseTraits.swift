// Ported from android/.../core/ReleaseTraits.kt at 5570daf.
// Ported from Kinema (Apache-2.0); see NOTICE.

import Foundation

/// Traits of a release (episode_continuity/traits.rs). nil / empty means
/// "not found", which never counts as a match against anything (including
/// another missing trait). Parsing is a pure function of the raw strings.
struct ReleaseTraits: Sendable, Hashable {
    /// Lowercased release group, as scalars so that equality is scalar-for-scalar.
    var groupScalars: Scalars?
    var resolution: Resolution?
    var source: Source?
    var codec: Codec?
    var hdr = HdrFlags()
    var audio: AudioFormat?

    var group: String? { groupScalars?.string }

    /// Video height class.
    enum Resolution: Sendable, Hashable {
        case p480, p576, p720, p1080, p1440, p2160

        var label: String {
            switch self {
            case .p480: "480p"
            case .p576: "576p"
            case .p720: "720p"
            case .p1080: "1080p"
            case .p1440: "1440p"
            case .p2160: "2160p"
            }
        }
    }

    /// Where the video came from.
    enum Source: Sendable, Hashable {
        case remux, bluRay, webDl, webRip, hdtv, dvd

        var label: String {
            switch self {
            case .remux: "Remux"
            case .bluRay: "BluRay"
            case .webDl: "WEB-DL"
            case .webRip: "WEBRip"
            case .hdtv: "HDTV"
            case .dvd: "DVD"
            }
        }
    }

    /// Video codec family.
    enum Codec: Sendable, Hashable { case h264, h265, av1, vp9, xvid }

    /// Audio format family; channel layout is not compared. DD is AC-3, DDP is E-AC-3.
    enum AudioFormat: Sendable, Hashable { case aac, dd, ddp, dts, dtsHd, trueHd, flac, opus }

    /// High-dynamic-range flags. Equal only when every flag is equal.
    struct HdrFlags: Sendable, Hashable {
        var hdr10 = false
        var hdr10Plus = false
        var dolbyVision = false
        var hlg = false

        /// No flag was found. This means "unknown", not "SDR".
        var isEmpty: Bool { self == HdrFlags() }
    }

    /// Parses the release (torrent) name; any trait it lacks is then read from
    /// the optional file name. Only the first line of a name is used and
    /// indexer annotations after `👤 💾 🌐 ⚙` are dropped. File names may carry a path.
    static func parse(_ releaseName: String, _ fileName: String?) -> ReleaseTraits {
        let release = parseOne(clean(releaseName.scalars))
        guard let fileName else { return release }
        let file = parseOne(ReleaseText.basename(clean(fileName.scalars)))
        return ReleaseTraits(
            groupScalars: release.groupScalars ?? file.groupScalars,
            resolution: release.resolution ?? file.resolution,
            source: release.source ?? file.source,
            codec: release.codec ?? file.codec,
            hdr: release.hdr.isEmpty ? file.hdr : release.hdr,
            audio: release.audio ?? file.audio
        )
    }
}

private func clean(_ name: Scalars) -> Scalars {
    ReleaseText.trim(ReleaseText.beforeAnnotations(ReleaseText.lines(name).first ?? []))
}

private let videoExtensions: Set<String> = ["mkv", "mp4", "avi", "m4v", "mov", "webm", "ts", "wmv"]

private func stripExtension(_ name: Scalars) -> Scalars {
    guard let dot = name.lastIndex(ofScalar: ".") else { return name }
    let ext = ReleaseText.asciiLowercase(name.slice(dot + 1))
    return videoExtensions.contains(where: { ext.equals($0) }) ? name.slice(0, dot) : name
}

private func parseOne(_ raw: Scalars) -> ReleaseTraits {
    let name = stripExtension(raw)
    let lower = ReleaseText.lowercase(name).replacing("hdr10+", with: "hdr10plus").replacing("dd+", with: "ddp")
    let tokens = ReleaseText.words(lower).map(\.string)
    var hdr = ReleaseTraits.HdrFlags()
    for (i, token) in tokens.enumerated() {
        switch token {
        case "hdr", "hdr10": hdr.hdr10 = true
        case "hdr10plus": hdr.hdr10Plus = true
        case "dv", "dovi": hdr.dolbyVision = true
        case "dolby": if i + 1 < tokens.count && tokens[i + 1] == "vision" { hdr.dolbyVision = true }
        case "hlg": hdr.hlg = true
        default: break
        }
    }
    var traits = ReleaseTraits(
        resolution: firstSome(tokens, resolutionAt),
        source: firstSome(tokens, sourceAt),
        codec: firstSome(tokens, codecAt),
        hdr: hdr,
        audio: firstSome(tokens, audioAt)
    )
    let hasOtherTraits = traits.resolution != nil || traits.source != nil || traits.codec != nil || traits.audio != nil
    traits.groupScalars = groupOf(name, hasOtherTraits)
    return traits
}

private func firstSome<T>(_ tokens: [String], _ f: ([String], Int) -> T?) -> T? {
    for i in tokens.indices {
        if let v = f(tokens, i) { return v }
    }
    return nil
}

private func next(_ tokens: [String], _ i: Int) -> String? { i + 1 < tokens.count ? tokens[i + 1] : nil }

private func resolutionAt(_ tokens: [String], _ i: Int) -> ReleaseTraits.Resolution? {
    let token = tokens[i]
    switch token {
    case "2160p", "2160i", "4k": return .p2160
    case "1440p": return .p1440
    case "1080p", "1080i": return .p1080
    case "720p", "720i": return .p720
    case "576p", "576i": return .p576
    case "480p", "480i": return .p480
    default: break
    }
    // `1920x1080`, `1448x1080`: classify by height.
    guard let (width, heightText) = ReleaseText.splitOnce(token.scalars, "x") else { return nil }
    guard (3...4).contains(width.count), ReleaseText.isNumber(width) else { return nil }
    guard heightText.count >= 3, let height = ReleaseText.parseU32(heightText) else { return nil }
    switch height {
    case 2000...: return .p2160
    case 1300...: return .p1440
    case 900...: return .p1080
    case 650...: return .p720
    case 520...: return .p576
    case 400...: return .p480
    default: return nil
    }
}

private func sourceAt(_ tokens: [String], _ i: Int) -> ReleaseTraits.Source? {
    let n = next(tokens, i)
    switch tokens[i] {
    case "remux", "bdremux": return .remux
    case "bluray", "bdrip", "brrip", "bd", "bdmv": return .bluRay
    case "blu": return n == "ray" ? .bluRay : nil
    case "webrip", "webr": return .webRip
    case "web": return n == "rip" ? .webRip : .webDl
    case "webdl": return .webDl
    case "hdtv", "pdtv", "dsr": return .hdtv
    case "dvdrip", "dvd", "dvd5", "dvd9": return .dvd
    default: return nil
    }
}

private func codecAt(_ tokens: [String], _ i: Int) -> ReleaseTraits.Codec? {
    let n = next(tokens, i)
    switch tokens[i] {
    case "x265", "h265", "hevc": return .h265
    case "x264", "h264", "avc": return .h264
    case "h", "x":
        switch n {
        case "265": return .h265
        case "264": return .h264
        default: return nil
        }
    case "av1": return .av1
    case "vp9": return .vp9
    case "xvid", "divx": return .xvid
    default: return nil
    }
}

private func audioAt(_ tokens: [String], _ i: Int) -> ReleaseTraits.AudioFormat? {
    let token = tokens[i]
    let s = token.scalars
    let n = next(tokens, i)
    // The prefix followed by nothing or only ASCII digits.
    func numericSuffix(_ prefix: String) -> Bool {
        s.hasPrefix(prefix) && s.slice(prefix.unicodeScalars.count).allSatisfy { $0.isAsciiDigit }
    }
    if token == "eac3" || s.hasPrefix("ddp") { return .ddp }
    if token == "ac3" || numericSuffix("dd") { return .dd }
    if numericSuffix("aac") { return .aac }
    if token == "dtshd" || (token == "dts" && n == "hd") { return .dtsHd }
    if token == "dts" { return .dts }
    if token == "truehd" { return .trueHd }
    if numericSuffix("flac") { return .flac }
    if token == "opus" { return .opus }
    return nil
}

/// Words that appear where a group would, but name a trait or a release flag.
private let notGroups: Set<String> = [
    "web", "dl", "webdl", "rip", "webrip", "bluray", "blu", "ray", "bdrip", "brrip", "remux", "hdtv", "dvd", "dvdrip",
    "repack", "proper", "internal", "multi", "dual", "dubbed", "subbed", "subs", "sub", "extended", "remastered",
    "complete", "season", "hdr", "hdr10", "dv", "sdr", "atmos", "10bit", "8bit", "eng", "english", "x264", "x265",
    "h264", "h265", "hevc", "avc", "aac", "ac3", "ddp", "dts", "flac", "mkv", "mp4", "avi", "video", "raw",
]

private func isTraitWord(_ token: Scalars) -> Bool {
    let alone = [token.string]
    return notGroups.contains(where: { token.equals($0) }) ||
        resolutionAt(alone, 0) != nil ||
        sourceAt(alone, 0) != nil ||
        codecAt(alone, 0) != nil ||
        audioAt(alone, 0) != nil ||
        isEpisodeLike(token)
}

private func isEpisodeLike(_ token: Scalars) -> Bool {
    let rest: Scalars? = token.hasPrefix("ep") ? token.slice(2) : token.hasPrefix("e") ? token.slice(1) : nil
    if let rest, ReleaseText.isNumber(rest) { return true }
    guard let (a, b) = ReleaseText.splitOnce(token, "e") ?? ReleaseText.splitOnce(token, "x") else { return false }
    let season = a.first == "s" ? a.slice(1) : a
    return ReleaseText.isNumber(season) && ReleaseText.isNumber(b)
}

private func validGroup(_ text: Scalars, _ allowSeparators: Bool) -> Bool {
    if !(2...32).contains(text.count) { return false }
    let allowed = text.allSatisfy { c in
        ReleaseText.isAlphanumeric(c) || (allowSeparators && (c == "-" || c == "_" || c == " " || c == "."))
    }
    if !allowed { return false }
    let lower = ReleaseText.lowercase(text)
    // Pure numbers (years, episode numbers) and 8-digit hex CRCs are not groups.
    if ReleaseText.isNumber(lower) || (lower.count == 8 && lower.allSatisfy { $0.isAsciiHexDigit }) {
        return false
    }
    return !ReleaseText.words(lower).contains(where: isTraitWord)
}

private func groupOf(_ rawName: Scalars, _ hasOtherTraits: Bool) -> Scalars? {
    let name = ReleaseText.trim(rawName)
    // `[Group] Title ...`
    if name.first == "[" {
        if let (inside, _) = ReleaseText.splitOnce(name.slice(1), "]") {
            let inner = ReleaseText.trim(inside)
            if validGroup(inner, true) { return ReleaseText.lowercase(inner) }
        }
    }
    // Trailing bracket groups: take the last valid one, then drop them all.
    var body = name
    var suffix: Scalars?
    while body.last == "]" {
        guard let open = body.lastIndex(ofScalar: "[") else { break }
        let inner = ReleaseText.trim(body.slice(open + 1, body.count - 1))
        if suffix == nil && validGroup(inner, true) { suffix = ReleaseText.lowercase(inner) }
        body = ReleaseText.trimEnd(body.slice(0, open))
    }
    if let suffix { return suffix }
    // Scene style `...x265-GROUP`; needs another trait so a hyphenated title
    // alone is not read as a group.
    if !hasOtherTraits { return nil }
    guard let dash = body.lastIndex(ofScalar: "-") else { return nil }
    let head = body.slice(0, dash)
    let tail = body.slice(dash + 1)
    if head.isEmpty || ReleaseText.endsWithWhitespace(head) || !validGroup(tail, false) { return nil }
    return ReleaseText.lowercase(tail)
}

// Ported from android/.../core/Sources.kt at 5570daf.
// Ported from Kinema (Apache-2.0); see NOTICE.

import Foundation

/// Picks the one file to play from a debrid torrent, or refuses.
public func chooseFile(_ target: Target, _ files: [DebridFile], _ debrid: Debrid, _ hint: IndexerHint?) throws(CoreException) -> FileChoice {
    let (selection, method) = selectFileWithHint(try target.toPlayback(), files, debrid, hint)
    let chosen: Int? = if case let .unique(index) = selection { index } else { nil }
    return FileChoice(chosen: chosen, method: method.label, error: selection.errorMessage)
}

/// Display tags for a release. They are hints only, never proof of anything.
public func releaseInfo(_ name: String, _ fileName: String?) -> ReleaseInfo {
    let tags = parseReleaseTags(name)
    let traits = ReleaseTraits.parse(name, fileName)
    // The display tags read plain words; the release traits also read split
    // spellings such as "H 265" or "AAC2 0", so they fill any gap.
    let codec = tags.codec ?? traits.codec.map { c in
        switch c {
        case .h265: "HEVC"
        case .h264: "AVC"
        case .av1: "AV1"
        case .vp9: "VP9"
        case .xvid: "XviD"
        }
    }
    let audio = tags.audio ?? traits.audio.map { a in
        switch a {
        case .aac: "AAC"
        case .dd: "DD"
        case .ddp: "DDP"
        case .dts: "DTS"
        case .dtsHd: "DTS-HD"
        case .trueHd: "TrueHD"
        case .flac: "FLAC"
        case .opus: "Opus"
        }
    }
    var hdr = [String]()
    if traits.hdr.dolbyVision { hdr.append("Dolby Vision") }
    if traits.hdr.hdr10Plus { hdr.append("HDR10+") }
    if traits.hdr.hdr10 { hdr.append("HDR10") }
    if traits.hdr.hlg { hdr.append("HLG") }
    return ReleaseInfo(
        resolution: traits.resolution?.label,
        codec: codec,
        audio: audio,
        source: traits.source?.label,
        hdr: hdr,
        languages: tags.languages,
        tracker: tags.tracker
    )
}

/// Orders candidates for the next episode by likeness to the current release.
public func rankLike(_ reference: Reference, _ candidates: [Candidate]) throws(CoreException) -> Ranking {
    var valid = [Candidate]()
    for c in candidates {
        var copy = c
        copy.infoHash = try canonicalInfoHash(c.infoHash)
        valid.append(copy)
    }
    let order = rankOrder(reference, valid)
    return Ranking(
        order: order.map { Ranked(index: $0.0, strong: $0.1.strong) },
        preselected: preselectedCount(order)
    )
}

enum FileSelection: Sendable, Hashable {
    case unique(Int)
    case ambiguous([Int])
    case notFound

    /// Non-unique preparations must show this error, never a file picker.
    var errorMessage: String? {
        if case .unique = self { return nil }
        return "Couldn't identify the file in this torrent — try another stream."
    }
}

enum FileSelectionMethod: Sendable, Hashable {
    case filename, fileIndex, heuristic, none

    var label: String {
        switch self {
        case .filename: "filename"
        case .fileIndex: "file_index"
        case .heuristic: "heuristic"
        case .none: "none"
        }
    }
}

/// Select by exact basename, then reliable torrent index, then strict policy.
/// Torrentio/Peerflix indices are zero-based torrent indices. Real-Debrid keeps
/// one-based torrent indices in file IDs (not array positions). AllDebrid IDs in
/// our adapter are synthetic depth-first tree positions, and TorBox file IDs are
/// the service's own: never use either here.
/// Duplicate basenames need an agreeing reliable index, otherwise are ambiguous.
/// Size is deliberately not a tiebreaker: candidate sizes can describe a pack.
func selectFileWithHint(
    _ target: PlaybackTarget,
    _ files: [DebridFile],
    _ provider: Debrid,
    _ hint: IndexerHint?
) -> (FileSelection, FileSelectionMethod) {
    let indexed: Int? = {
        guard let hint, let fileIndex = hint.fileIndex, provider == .realDebrid else { return nil }
        let id = UInt64(fileIndex) + 1
        // An index alone carries no file name to cross-check, and indexers have
        // repeated one index for different episodes. Trust it only when the
        // file's own full marker names the target episode.
        let indexOnly = hint.filename.map { ReleaseText.trim($0.scalars).isEmpty } ?? true
        let matches = files.indices.filter { i in
            let file = files[i]
            return ReleaseText.parseU64(file.id.scalars) == id &&
                (indexOnly ? eligiblePath(file.path, target) : eligibleHintPath(file.path, target))
        }
        return matches.count == 1 ? matches[0] : nil
    }()
    if let filename = hint?.filename {
        let wanted = ReleaseText.lowercase(ReleaseText.basename(filename.scalars))
        let matches = files.indices.filter { i in
            wanted == ReleaseText.lowercase(ReleaseText.basename(files[i].path.scalars)) &&
                eligibleHintPath(files[i].path, target)
        }
        switch matches.count {
        case 0: break
        case 1: return (.unique(matches[0]), .filename)
        default:
            if let indexed, matches.contains(indexed) { return (.unique(indexed), .filename) }
            return (.ambiguous(matches), .filename)
        }
    }
    if let indexed { return (.unique(indexed), .fileIndex) }
    let selection = selectFile(target, files)
    if case .unique = selection { return (selection, .heuristic) }
    return (selection, .none)
}

/// Returns original input indices, never ranks by size, ID, or input order.
/// Paths are provider paths, not host filesystem paths. Both slash styles work.
/// Movies admit any non-extra video; episodes require an exact, standalone
/// SxxExx or season x episode marker in the basename. Multiple markers/ranges
/// are conservatively rejected rather than guessing a position within a pack.
func selectFile(_ target: PlaybackTarget, _ files: [DebridFile]) -> FileSelection {
    let matches = files.indices.filter { eligiblePath(files[$0].path, target) }
    switch matches.count {
    case 0: return .notFound
    case 1: return .unique(matches[0])
    default: return .ambiguous(matches)
    }
}

// Explicit identity permits unnumbered episode names, but not contradictory,
// malformed, or multi-episode markers. Strict fallback still requires a marker.
private func eligibleHintPath(_ path: String, _ target: PlaybackTarget) -> Bool {
    guard let stem = eligibleVideoStem(ReleaseText.lowercase(path.scalars)) else { return false }
    guard case let .episodeOf(_, season, episode) = target else { return true }
    if let pair = episodeMarker(stem) { return pair == (season, episode) }
    // Detect even malformed SxxExx and NxNN tokens, rather than mistaking a
    // rejected range or marker for an unnumbered filename.
    return !ReleaseText.splitWords(stem).contains(where: looksLikeMarker)
}

// A token that starts with `s<digit>`, embeds a glued full `s<n>e<n>` (as in
// `shows01e03`), or is `<1-2 digits>x...`. Resolutions (`1920x1080`) and a bare
// `s<digit>` inside a word (`fs88`) do not count.
private func looksLikeMarker(_ token: Scalars) -> Bool {
    func at(_ i: Int) -> Unicode.Scalar? { i < token.count ? token[i] : nil }
    if token.first == "s", at(1)?.isAsciiDigit == true { return true }
    for i in token.indices where token[i] == "s" {
        var digits = 0
        while at(i + 1 + digits)?.isAsciiDigit == true { digits += 1 }
        if digits > 0 && at(i + 1 + digits) == "e" && at(i + 2 + digits)?.isAsciiDigit == true { return true }
    }
    guard let (season, _) = ReleaseText.splitOnce(token, "x") else { return false }
    return ReleaseText.isNumber(season) && season.count <= 2
}

private func eligiblePath(_ path: String, _ target: PlaybackTarget) -> Bool {
    guard let stem = eligibleVideoStem(ReleaseText.lowercase(path.scalars)) else { return false }
    switch target {
    case .movie: return true
    case let .episodeOf(_, season, episode):
        guard let pair = episodeMarker(stem) else { return false }
        return pair == (season, episode)
    }
}

private let extraWords: Set<String> = ["sample", "samples", "trailer", "trailers"]

private let playableExtensions: Set<String> = [
    "mkv", "mp4", "avi", "m4v", "mov", "webm", "ts", "m2ts", "mpg", "mpeg", "wmv", "flv", "ogv",
]

// Receives a lowercase provider path and returns an eligible video basename stem.
private func eligibleVideoStem(_ lower: Scalars) -> Scalars? {
    if ReleaseText.splitWords(lower).contains(where: { w in extraWords.contains(where: { w.equals($0) }) }) { return nil }
    let name = ReleaseText.basename(lower)
    guard let dot = name.lastIndex(ofScalar: ".") else { return nil }
    let ext = name.slice(dot + 1)
    if !playableExtensions.contains(where: { ext.equals($0) }) { return nil }
    return name.slice(0, dot)
}

// Tokenization is intentionally strict: concatenated/multi-episode markers such
// as S01E01E02, S01E01-02, or 1x01-02 must not silently select a combined file.
private func episodeMarker(_ stem: Scalars) -> (Int, Int)? {
    let tokens = ReleaseText.words(stem)
    var found: (Int, Int)?
    for (index, token) in tokens.enumerated() {
        let pair = token.first == "s" ? ReleaseText.splitOnce(token.slice(1), "e") : ReleaseText.splitOnce(token, "x")
        guard let (season, rawEpisode) = pair else { continue }
        // `WxH` resolutions are not markers: season sides of 3+ digits and
        // episode sides of 4+ digits.
        if ReleaseText.isNumber(season) && (season.count >= 3 || (ReleaseText.isNumber(rawEpisode) && rawEpisode.count >= 4)) {
            continue
        }
        // A revision suffix (`S01E05v2`) does not change the episode.
        var episode = rawEpisode
        if let (e, v) = ReleaseText.splitOnce(rawEpisode, "v"), ReleaseText.isNumber(e), ReleaseText.isNumber(v) {
            episode = e
        }
        if !ReleaseText.isNumber(season) || !ReleaseText.isNumber(episode) {
            // A malformed episode-looking token cannot be ignored in favor of
            // another valid marker later in the name.
            if ReleaseText.isNumber(season) { return nil }
            continue
        }
        guard let s = ReleaseText.parseU32(season), let e = ReleaseText.parseU32(episode) else { return nil }
        if found != nil { return nil }
        // A following bare number or E-number is potentially a multi-episode
        // range; reject the file rather than guessing from release metadata.
        if index + 1 < tokens.count {
            let next = tokens[index + 1]
            let number = next.first == "e" ? next.slice(1) : next
            if ReleaseText.isNumber(number) { return nil }
        }
        found = (s, e)
    }
    return found
}

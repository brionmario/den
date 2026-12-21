// Ported from android/.../core/ReleaseSimilarity.kt at 5570daf.
// Ported from Kinema (Apache-2.0); see NOTICE.

import Foundation

/// How alike a candidate is to the reference (episode_continuity/resolve.rs).
/// Fields are in priority order and compare in that order, so a greater value
/// is a closer match. A trait missing on either side never matches.
struct Similarity: Sendable, Hashable, Comparable {
    var group: Bool
    var resolution: Bool
    var source: Bool
    var codec: Bool
    /// Both sides list HDR/DV flags and they are equal.
    var hdr: Bool
    var audio: Bool
    /// `min / max` of the sizes in permille (0 when either is unknown).
    var sizePermille: Int
    /// Unverified hint; the last tiebreak. nil ranks below any count.
    var seeders: Int?

    /// A strong match: release group AND resolution both present and equal.
    var strong: Bool { group && resolution }

    static func < (a: Similarity, b: Similarity) -> Bool { compare(a, b) < 0 }

    static func compare(_ a: Similarity, _ b: Similarity) -> Int {
        func bool(_ x: Bool, _ y: Bool) -> Int { x == y ? 0 : (x ? 1 : -1) }
        for c in [
            bool(a.group, b.group), bool(a.resolution, b.resolution), bool(a.source, b.source),
            bool(a.codec, b.codec), bool(a.hdr, b.hdr), bool(a.audio, b.audio),
        ] where c != 0 { return c }
        if a.sizePermille != b.sizePermille { return a.sizePermille < b.sizePermille ? -1 : 1 }
        switch (a.seeders, b.seeders) {
        case (nil, nil): return 0
        case (nil, _): return -1
        case (_, nil): return 1
        case let (x?, y?): return x == y ? 0 : (x < y ? -1 : 1)
        }
    }
}

/// Upper bound of [preselectedCount].
let MAX_PRESELECTED = 3

/// A canonical lowercase BitTorrent v1 info hash: exactly 40 ASCII hex digits.
func canonicalInfoHash(_ value: String) throws(CoreException) -> String {
    let s = value.scalars
    guard s.count == 40, s.allSatisfy({ $0.isAsciiHexDigit }) else { throw .invalidInfoHash }
    return ReleaseText.asciiLowercase(s).string
}

/// Similarity of `candidate` to `reference`.
func similarity(_ reference: Reference, _ candidate: Candidate) -> Similarity {
    similarityOf(ReleaseTraits.parse(reference.name, reference.fileName), reference.size, candidate)
}

private func similarityOf(_ reference: ReleaseTraits, _ referenceSize: UInt64?, _ candidate: Candidate) -> Similarity {
    let c = ReleaseTraits.parse(candidate.name, candidate.filename)
    func same<T: Equatable>(_ a: T?, _ b: T?) -> Bool { a != nil && b != nil && a == b }
    var sizePermille = 0
    if let r = referenceSize, let s = candidate.size, r > 0, s > 0 {
        sizePermille = ReleaseText.permille(min(r, s), max(r, s))
    }
    return Similarity(
        group: same(reference.groupScalars, c.groupScalars),
        resolution: same(reference.resolution, c.resolution),
        source: same(reference.source, c.source),
        codec: same(reference.codec, c.codec),
        hdr: !reference.hdr.isEmpty && reference.hdr == c.hdr,
        audio: same(reference.audio, c.audio),
        sizePermille: sizePermille,
        seeders: candidate.seeders
    )
}

/// Positions into `candidates`, best first, with each candidate's score. The
/// order is total and independent of input order: similarity (descending),
/// then name, then info hash, then input position. Hashes are compared as
/// given, so callers pass canonical ones.
func rankOrder(_ reference: Reference, _ candidates: [Candidate]) -> [(Int, Similarity)] {
    let traits = ReleaseTraits.parse(reference.name, reference.fileName)
    return candidates.enumerated()
        .map { ($0.offset, similarityOf(traits, reference.size, $0.element)) }
        .sorted { x, y in
            let (ia, a) = x
            let (ib, b) = y
            var c = Similarity.compare(b, a)
            if c == 0 { c = ReleaseText.compareCodePoints(candidates[ia].name, candidates[ib].name) }
            if c == 0 { c = ReleaseText.compareCodePoints(candidates[ia].infoHash, candidates[ib].infoHash) }
            if c == 0 { c = ia < ib ? -1 : (ia > ib ? 1 : 0) }
            return c < 0
        }
}

/// How many leading entries of a ranked picker list are marked as preselected:
/// every leading strong match (at most [MAX_PRESELECTED]), and always the first
/// entry of a non-empty list.
func preselectedCount(_ ranked: [(Int, Similarity)]) -> Int {
    let strong = ranked.prefix(MAX_PRESELECTED).prefix(while: { $0.1.strong }).count
    return max(strong, ranked.isEmpty ? 0 : 1)
}

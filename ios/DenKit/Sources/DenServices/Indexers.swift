// Ported from android/app/src/main/java/com/brionmario/den/providers/Indexers.kt at 5570daf.
import Foundation
import DenCore

public struct SourceResults: Sendable {
    public let streams: [StreamCandidate]
    public let omitted: Int

    public init(streams: [StreamCandidate], omitted: Int) {
        self.streams = streams
        self.omitted = omitted
    }
}

/**
 * Public Stremio indexers, keyed by IMDb ID. No credentials or addon options
 * are sent. Size, seeders and quality are unverified hints for sorting only.
 */
public final class Indexers: Sendable {
    private let bases: [Indexer: String]

    public init(bases: [Indexer: String] = Indexers.DEFAULT_BASES) {
        self.bases = bases
    }

    public func fetch(_ indexer: Indexer, target: PlayTarget) async throws -> SourceResults {
        guard let imdb = target.title.imdbId else {
            throw ProviderException.service(service: indexer.label, detail: "this title has no IMDb ID")
        }
        let path: String
        if let s = target.season, let e = target.episode {
            path = "stream/series/\(imdb):\(s):\(e).json"
        } else {
            path = "stream/movie/\(imdb).json"
        }
        guard let url = URL(string: bases[indexer]! + path) else { throw ProviderException.malformed(service: indexer.label) }
        let body = try await Http.getJson(Http.get(url), service: indexer.label)
        // Up to a thousand rows, read off the main actor like the JSON itself.
        return try Self.parse(body, service: indexer.label)
    }

    public static let DEFAULT_BASES: [Indexer: String] = [
        .torrentio: "https://torrentio.strem.fun/",
        .peerflix: "https://peerflix.mov/",
    ]
    static let MAX_ROWS = 1000
    static let UINT_MAX = Int(UInt32.max)

    private struct SeenKey: Hashable {
        let hash: String
        let file: Int?
    }

    public static func parse(_ body: JSON, service: String) throws -> SourceResults {
        guard let rows = body["streams"].arr() else { throw ProviderException.malformed(service: service) }
        if rows.count > MAX_ROWS { throw ProviderException.tooLarge(service: service) }
        var omitted = 0
        var seen = Set<SeenKey>()
        var out: [StreamCandidate] = []
        for row in rows {
            guard case .object = row else { throw ProviderException.malformed(service: service) }
            let r: JSON? = row
            let hints = r["behaviorHints"]
            let hash: String
            if r["infoHash"] != nil {
                guard let h = r["infoHash"].str(), isInfoHash(h) else { throw ProviderException.malformed(service: service) }
                hash = h.lowercased()
            } else {
                guard let link = r["url"].str() ?? r["externalUrl"].str() else { throw ProviderException.malformed(service: service) }
                if !link.hasPrefix("magnet:") {
                    omitted += 1
                    continue
                }
                guard let h = magnetHash(link) else { throw ProviderException.malformed(service: service) }
                hash = h
            }
            var fileIdx: Int?
            if let raw = r["fileIdx"] ?? hints["fileIdx"] {
                guard let v = raw.long(), v >= 0, v <= UINT_MAX else { throw ProviderException.malformed(service: service) }
                fileIdx = v
            }
            if !seen.insert(SeenKey(hash: hash, file: fileIdx)).inserted {
                omitted += 1
                continue
            }
            let rawLabel = ["description", "title", "name"].lazy
                .compactMap { r[$0].str() }
                .first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? "Torrent"
            let label = redact(rawLabel)
            let addon = r["name"].str() ?? ""
            let quality = quality([r["quality"].str(), addon, label].compactMap { $0 }.joined(separator: " ").lowercased())
            let size = try numberHint(r, hints, ["sizebytes", "size", "videoSize", "torrentSize"], service) ?? markerSize(rawLabel)
            var seeders: Int?
            if let s = try numberHint(r, hints, ["seeders", "seed"], service) {
                if s > UINT_MAX { throw ProviderException.malformed(service: service) }
                seeders = s
            } else {
                seeders = markerSeeders(rawLabel)
            }
            let firstLine = rawLabel.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
            out.append(
                StreamCandidate(
                    infoHash: hash,
                    fileIndex: fileIdx,
                    filename: (hints["filename"].str() ?? r["filename"].str()).map(redact),
                    name: label,
                    quality: quality,
                    size: size,
                    seeders: seeders,
                    cinema: SourceRules.isCinemaCopy(addon + " " + firstLine)
                )
            )
        }
        return SourceResults(streams: out, omitted: omitted)
    }

    private static func numberHint(_ row: JSON?, _ hints: JSON?, _ keys: [String], _ service: String) throws -> Int? {
        for key in keys {
            guard let value = row[key] ?? hints[key] else { continue }
            // A number written as such (not a string); a fraction or negative number is malformed.
            if let v = value.long(), v >= 0 { return v }
            throw ProviderException.malformed(service: service)
        }
        return nil
    }

    public static func magnetHash(_ magnet: String) -> String? {
        guard let q = magnet.firstIndex(of: "?") else { return nil }
        let hashes = magnet[magnet.index(after: q)...].split(separator: "&", omittingEmptySubsequences: false)
            .filter { $0.hasPrefix("xt=") }
            .map { formDecode(String($0.dropFirst(3))) }
            .filter { $0.lowercased().hasPrefix("urn:btih:") }
            .map { String($0.dropFirst(9)) }
        if hashes.isEmpty || hashes.contains(where: { !isInfoHash($0) }) { return nil }
        let distinct = Array(Set(hashes.map { $0.lowercased() }))
        return distinct.count == 1 ? distinct[0] : nil
    }

    /** java.net.URLDecoder: `+` is a space, `%XX` a byte. */
    static func formDecode(_ text: String) -> String {
        (text.replacingOccurrences(of: "+", with: " ").removingPercentEncoding) ?? text
    }

    /** Keeps the label readable while dropping any link it may carry. */
    public static func redact(_ text: String) -> String {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" || $0 == "\r\n" || $0 == "\r" })
        let kept = lines.prefix(8).map { line -> String in
            let words = line.split(separator: " ", omittingEmptySubsequences: false).prefix(80).map { word -> String in
                (word.contains("://") || word.hasPrefix("magnet:")) ? "[redacted]" : String(word)
            }
            let joined = words.joined(separator: " ").unicodeScalars.filter { !isIsoControl($0) }
            return String(String.UnicodeScalarView(joined).prefix(512))
        }
        return String(kept.joined(separator: "\n").prefix(512))
    }

    private static func isIsoControl(_ s: Unicode.Scalar) -> Bool {
        s.value <= 0x1F || (s.value >= 0x7F && s.value <= 0x9F)
    }

    public static func quality(_ text: String) -> String? {
        let tokens = text.split(whereSeparator: { !($0.isLetter || $0.isNumber) })
        if tokens.contains("4k") { return "2160p" }
        return ["2160p", "1080p", "720p", "480p"].first { text.contains($0) }
    }

    private static func markerWord(_ label: String, _ marker: String) -> String? {
        let head = String(label.prefix(2048))
        guard let first = head.range(of: marker) else { return nil }
        if head.range(of: marker, range: first.upperBound..<head.endIndex) != nil { return nil }
        return String(head[first.upperBound...]).trimmingLeadingWhitespace()
    }

    public static func markerSeeders(_ label: String) -> Int? {
        guard let word = markerWord(label, "👤")?.split(whereSeparator: { $0.isWhitespace }).first else { return nil }
        guard (1...10).contains(word.count), word.allSatisfy({ $0.isASCII && $0.isNumber }), let v = Int(word), v <= UINT_MAX else { return nil }
        return v
    }

    public static func markerSize(_ label: String) -> Int? {
        guard let words = markerWord(label, "💾")?.split(whereSeparator: { $0.isWhitespace }).map(String.init), let number = words.first else { return nil }
        guard number.count <= 20, number.range(of: #"^\d+(\.\d{1,3})?$"#, options: .regularExpression) != nil else { return nil }
        let unit: Decimal
        switch words.count > 1 ? words[1] : "" {
        case "B": unit = 1
        case "KB": unit = 1_000
        case "MB": unit = 1_000_000
        case "GB": unit = 1_000_000_000
        case "TB": unit = 1_000_000_000_000
        case "KiB": unit = 1024
        case "MiB": unit = 1024 * 1024
        case "GiB": unit = 1024 * 1024 * 1024
        case "TiB": unit = Decimal(1024) * 1024 * 1024 * 1024
        default: return nil
        }
        guard let n = Decimal(string: number, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        var bytes = n * unit
        guard bytes < Decimal(Int.max) else { return nil }
        var whole = Decimal()
        NSDecimalRound(&whole, &bytes, 0, .down)
        let v = NSDecimalNumber(decimal: whole).int64Value
        return v > 0 ? Int(v) : nil
    }
}

extension String {
    func trimmingLeadingWhitespace() -> String {
        String(drop(while: { $0.isWhitespace }))
    }
}

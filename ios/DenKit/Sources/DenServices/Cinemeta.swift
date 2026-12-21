// Ported from android/app/src/main/java/com/brionmario/den/providers/Cinemeta.kt at 5570daf.
import Foundation
import DenCore

/** Cinemeta: public Stremio metadata, keyed by IMDb ID. No credential. */
public final class Cinemeta: MetadataSource {
    public let name = "Cinemeta"
    public let active = true
    private let base: String

    public init(base: String = "https://v3-cinemeta.strem.io/") {
        self.base = base.hasSuffix("/") ? base : base + "/"
    }

    private func type(_ kind: Kind) -> String { kind == .movie ? "movie" : "series" }

    private func get(_ segments: String...) -> HttpRequest {
        // Segments are already safe or strictly percent-encoded; don't encode twice.
        Http.get(URL(string: base + segments.joined(separator: "/"))!)
    }

    public func popular(kind: Kind, page: Int) async throws -> [TitleRef] {
        let body = try await Http.getJson(get("catalog", type(kind), "top", "skip=\((page - 1) * 100).json"), service: name, maxBytes: Self.CAP, using: .catalog)
        return try parseMetas(body, kind)
    }

    public func genre(kind: Kind, genre: Genre) async throws -> [TitleRef] {
        let body = try await Http.getJson(get("catalog", type(kind), "top", "genre=\(Self.strictEncode(genre.cinemeta)).json"), service: name, maxBytes: Self.CAP, using: .catalog)
        return try parseMetas(body, kind)
    }

    /** By popularity, with a genre at most: IMDb has no movie genre called Reality-TV. */
    public func canFind(kind: Kind, filters: Filters, sort: Sort) -> Bool {
        sort == .popular && filters.genreOnly && !(filters.genre == .reality && kind == .movie)
    }

    public func find(kind: Kind, filters: Filters, sort: Sort, page: Int) async throws -> Page {
        let skip = (page - 1) * Self.PAGE
        let extra = [filters.genre.map { "genre=\(Self.strictEncode($0.cinemeta))" }, skip > 0 ? "skip=\(skip)" : nil]
            .compactMap { $0 }.joined(separator: "&")
        let request = extra.isEmpty ? get("catalog", type(kind), "top.json") : get("catalog", type(kind), "top", "\(extra).json")
        let items = try parseMetas(try await Http.getJson(request, service: name, maxBytes: Self.CAP, using: .catalog), kind)
        // A page a little short of 50 still has more after it; an empty one is the end.
        return Page(items: items, more: items.count >= Self.PAGE / 2 && page < Self.MAX_PAGES)
    }

    public func search(kind: Kind, query: String) async throws -> [TitleRef] {
        // Every non-alphanumeric byte is escaped, so `&` and `=` can't act as extras.
        let body = try await Http.getJson(get("catalog", type(kind), "top", "search=\(Self.strictEncode(query)).json"), service: name, maxBytes: Self.CAP, using: .catalog)
        return try parseMetas(body, kind)
    }

    public func detail(_ ref: TitleRef, episodes: Bool) async throws -> TitleDetail? {
        guard let imdb = ref.imdbId else { return nil }
        let body: JSON
        do {
            body = try await Http.getJson(get("meta", type(ref.kind), "\(imdb).json"), service: name, maxBytes: Self.CAP, using: .catalog)
        } catch ProviderException.service {
            return nil
        }
        guard let meta = body["meta"] else { return nil }
        if meta["id"].str() != imdb { throw ProviderException.malformed(service: name) }
        var seen = Set<[Int]>()
        let list: [EpisodeInfo] = (meta["videos"].arr() ?? []).compactMap { v -> EpisodeInfo? in
            guard let season = v["season"].long(), let episode = v["episode"].long(), episode > 0 else { return nil }
            return EpisodeInfo(
                season: season,
                episode: episode,
                title: v["name"].text() ?? v["title"].text() ?? "Episode \(episode)",
                overview: v["overview"].text(),
                thumbnail: imageUrl(v["thumbnail"].str()),
                released: v["released"].text().map { String($0.prefix(10)) }
            )
        }.filter { seen.insert([$0.season, $0.episode]).inserted }
        var r = ref
        r.name = meta["name"].text() ?? ref.name
        r.poster = imageUrl(meta["poster"].str()) ?? ref.poster
        r.year = meta["releaseInfo"].text() ?? ref.year
        r.released = meta["released"].text() ?? ref.released
        return TitleDetail(
            ref: r,
            description: meta["description"].text(),
            background: imageUrl(meta["background"].str()),
            genres: Array(meta["genres"].strings().prefix(8)),
            runtime: meta["runtime"].text(),
            rating: meta["imdbRating"].text().flatMap { Double($0) != nil ? "IMDb \($0)" : nil },
            episodes: list,
            sources: [name],
            countryLanguage: SourceRules.countryLanguage(meta["country"].text())
        )
    }

    private func parseMetas(_ body: JSON, _ kind: Kind) throws -> [TitleRef] {
        guard let metas = body["metas"].arr() else { throw ProviderException.malformed(service: name) }
        // Den rejects a whole page for one bad row; here a bad row is only
        // left out, since these are display-only cards.
        var seen = Set<String>()
        return metas.prefix(500).compactMap { m -> TitleRef? in
            guard let id = m["id"].str(), isImdbId(id) else { return nil }
            guard m["type"].str() == type(kind) else { return nil }
            guard let name = m["name"].text() else { return nil }
            let score = m["imdbRating"].text().flatMap(Double.init).flatMap { $0 > 0 && $0 <= 10 ? Score(value: $0, site: "IMDb") : nil }
            return TitleRef(
                id: id,
                kind: kind,
                name: String(name.prefix(500)),
                poster: imageUrl(m["poster"].str()),
                year: m["releaseInfo"].text(),
                released: m["released"].text(),
                score: score
            )
        }.filter { seen.insert($0.id).inserted }
    }

    public static let CAP = 2 * 1024 * 1024
    /** Titles in one page of a catalog. */
    static let PAGE = 50
    static let MAX_PAGES = 20

    public static func strictEncode(_ text: String) -> String {
        var out = ""
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for b in String(trimmed.prefix(200)).utf8 {
            switch b {
            case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "0")...UInt8(ascii: "9"):
                out.append(Character(UnicodeScalar(b)))
            default:
                out += String(format: "%%%02X", b)
            }
        }
        return out
    }
}

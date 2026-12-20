// Ported from android/app/src/main/java/com/yeshandev/kinematv/providers/Tmdb.kt at 5570daf.
import Foundation
import KinemaCore
import Observation

/**
 * TMDB with the user's own API key or API Read Access Token. Without a token, or with one
 * TMDB has turned down, it is inactive, so its rows, cast and filters are left
 * out rather than failing. "This product uses the TMDB API but is not endorsed or certified by TMDB."
 */
public final class Tmdb: MetadataSource, Observable {
    public let name = "TMDB"
    private let token: @Sendable () -> String?
    private let base: String
    /** The last token TMDB answered 401 or 403 to; a different token is tried again. */
    private let refused = Locked<String?>(nil)
    private let registrar = ObservationRegistrar()

    public init(token: @escaping @Sendable () -> String?, base: String = "https://api.themoviedb.org/3/") {
        self.token = token
        self.base = base.hasSuffix("/") ? base : base + "/"
    }

    public var active: Bool {
        registrar.access(self, keyPath: \.active)
        guard let t = token()?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return false }
        return refused.current != t
    }

    private func refuse(_ t: String) {
        guard refused.current != t else { return }
        registrar.withMutation(of: self, keyPath: \.active) { refused.withLock { $0 = t } }
    }

    public var seasonsSeparately: Bool { true }

    private func kindPath(_ kind: Kind) -> String { kind == .movie ? "movie" : "tv" }

    private func call(_ path: String, _ query: (String, String)...) async throws -> JSON {
        try await call(path, query)
    }

    private func call(_ path: String, _ query: [(String, String)]) async throws -> JSON {
        guard let t = token()?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else {
            throw ProviderException.credentialRejected(service: name)
        }
        guard isHeaderSafe(t) else {
            refuse(t)
            throw ProviderException.credentialRejected(service: name)
        }
        guard var c = URLComponents(string: base + path) else { throw ProviderException.malformed(service: name) }
        c.queryItems = [URLQueryItem(name: "language", value: "en-US")] + query.map { URLQueryItem(name: $0.0, value: $0.1) }
        // TMDB takes its short API key only in the address; the long token goes in a header.
        let short = Self.isApiKey(t)
        if short { c.queryItems?.append(URLQueryItem(name: "api_key", value: t)) }
        // URLComponents leaves `+` as is; a query value must not read as a space.
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        let request = HttpRequest(url: c.url!, headers: short ? ["Accept": "application/json"] : ["Authorization": "Bearer \(t)", "Accept": "application/json"])
        do {
            return try await Http.getJson(request, service: name, maxBytes: 2 * 1024 * 1024)
        } catch ProviderException.credentialRejected {
            refuse(t)
            throw ProviderException.credentialRejected(service: name)
        }
    }

    /** TMDB's "API Key" is 32 hex digits; its "API Read Access Token" is far longer. */
    static func isApiKey(_ s: String) -> Bool { s.utf8.count == 32 && s.allSatisfy(\.isHexDigit) }

    /** Checks the token authenticates. */
    public func check() async throws {
        if try await call("authentication")["success"].bool() != true {
            throw ProviderException.credentialRejected(service: name)
        }
    }

    public func popular(kind: Kind, page: Int) async throws -> [TitleRef] {
        try results(try await call("\(kindPath(kind))/popular", ("page", String(page))), kind)
    }

    public func genre(kind: Kind, genre: Genre) async throws -> [TitleRef] {
        guard let id = genre.tmdb(kind) else { return [] }
        return try results(
            try await call("discover/\(kindPath(kind))", ("with_genres", String(id)), ("sort_by", "popularity.desc"), ("include_adult", "false"), ("page", "1")),
            kind
        )
    }

    public func offers(_ listing: Listing) -> Bool { active }

    public func listing(kind: Kind, listing: Listing) async throws -> [TitleRef] {
        switch listing {
        case .trending:
            return try results(try await call("trending/\(kindPath(kind))/week"), kind)
        case .topRated:
            // Highest rated with enough votes to mean it: TMDB's own top list lets a new
            // title with a few hundred votes lead.
            return try results(
                try await call(
                    "discover/\(kindPath(kind))",
                    ("sort_by", "vote_average.desc"),
                    ("vote_count.gte", kind == .movie ? "5000" : "2000"),
                    ("include_adult", "false"),
                    ("page", "1")
                ),
                kind
            )
        }
    }

    public func search(kind: Kind, query: String) async throws -> [TitleRef] {
        let q = String(query.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        return try results(try await call("search/\(kindPath(kind))", ("query", q), ("page", "1"), ("include_adult", "false")), kind)
    }

    private func results(_ body: JSON, _ kind: Kind) throws -> [TitleRef] {
        guard let rows = body["results"].arr() else { throw ProviderException.malformed(service: name) }
        // Lists are keyed by ID, so a repeated row is dropped.
        var seen = Set<String>()
        return rows.prefix(20).compactMap { ref($0, kind) }.filter { seen.insert($0.id).inserted }
    }

    private func ref(_ r: JSON, _ kind: Kind) -> TitleRef? {
        guard let id = r["id"].long(), id > 0 else { return nil }
        guard let title = (kind == .movie ? r["title"] : r["name"]).text() else { return nil }
        let date = (kind == .movie ? r["release_date"] : r["first_air_date"]).text()
        // TMDB lists a score of 0 for a title nobody has voted on.
        var score: Score?
        if let v = r["vote_average"].double(), v > 0, v <= 10, (r["vote_count"].long() ?? 1) > 0 {
            score = Score(value: v, site: "TMDB")
        }
        return TitleRef(
            id: "tmdb:\(kindPath(kind)):\(id)",
            kind: kind,
            name: title,
            poster: Self.image(r["poster_path"].str()),
            year: date.map { String($0.prefix(4)) },
            released: date,
            score: score
        )
    }

    public func canFind(kind: Kind, filters: Filters, sort: Sort) -> Bool {
        active && (filters.genre == nil || filters.genre!.tmdb(kind) != nil)
    }

    public func sorts(category: KinemaCore.Category, kind: Kind) -> [Sort] {
        if !active { return [] }
        // A person's titles come in one list, most popular first.
        if case .person = category { return [.popular] }
        return defaultSorts(category: category, kind: kind)
    }

    public func browse(category: KinemaCore.Category, kind: Kind, sort: Sort, page: Int) async throws -> Page {
        if case .person(let id, _) = category {
            return Page(items: page == 1 ? try await credits(id, kind) : [], more: false)
        }
        return try await defaultBrowse(category: category, kind: kind, sort: sort, page: page)
    }

    public func find(kind: Kind, filters: Filters, sort: Sort, page: Int) async throws -> Page {
        let date = kind == .movie ? "primary_release_date" : "first_air_date"
        let today = Release.today()
        let (from, to) = filters.years.range(Int(today.prefix(4))!)
        var query: [(String, String)] = []
        if let g = filters.genre {
            guard let id = g.tmdb(kind) else { return Page(items: [], more: false) }
            query.append(("with_genres", String(id)))
        }
        if let l = filters.origin.language { query.append(("with_original_language", l)) }
        if let c = filters.origin.country { query.append(("with_origin_country", c)) }
        // Each limit below asks for a number of votes; the largest wins.
        var votes: [Int] = []
        // A score means little with a handful of votes.
        if let v = filters.rating.value {
            query.append(("vote_average.gte", String(v)))
            votes.append(kind == .movie ? 200 : 100)
        }
        var until = to
        switch sort {
        case .popular:
            query.append(("sort_by", "popularity.desc"))
        case .topRated:
            // Enough votes to mean something, fewer than the Top rated row asks: a genre is a smaller pool.
            query.append(("sort_by", "vote_average.desc"))
            votes.append(kind == .movie ? 500 : 200)
        case .newest:
            // Out already, and with a few votes, so the list isn't filled with titles nobody has seen.
            query.append(("sort_by", "\(date).desc"))
            until = min(until ?? today, today)
            votes.append(10)
        }
        if let from { query.append(("\(date).gte", from)) }
        if let until { query.append(("\(date).lte", until)) }
        query.append(("include_adult", "false"))
        query.append(("page", String(page)))
        let path = "discover/\(kindPath(kind))"
        func ask(_ floor: Int?) async throws -> JSON {
            try await call(path, query + (floor.map { [("vote_count.gte", String($0))] } ?? []))
        }
        let wanted = votes.max()
        let key = "\(kind)|\(filters.key)|\(sort)"
        let known = floors[key]
        let body: JSON
        if wanted == nil || known != nil || page > 1 {
            body = try await ask(known ?? wanted)
        } else {
            // A narrow search (one language, a few years) has few titles with that many votes:
            // ask for fewer until enough come back. Later pages keep the floor page 1 settled on.
            var floor = wanted!
            var reply = try await ask(floor)
            while (reply["total_results"].long() ?? 0) < Self.ENOUGH && floor > Self.FEWEST_VOTES {
                floor = max(Self.FEWEST_VOTES, floor / 5)
                reply = try await ask(floor)
            }
            floors[key] = floor
            body = reply
        }
        let pages = body["total_pages"].long() ?? 1
        return Page(items: try results(body, kind), more: page < pages && page < Self.MAX_PAGES, total: body["total_results"].long())
    }

    /** People whose names match [query], best known first: actors and directors only. */
    public func people(_ query: String) async throws -> [KinemaCore.Category] {
        if !active { return [] }
        let q = String(query.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        guard let rows = try await call("search/person", ("query", q), ("page", "1"), ("include_adult", "false"))["results"].arr() else {
            throw ProviderException.malformed(service: name)
        }
        var seen = Set<Int>()
        let people = rows.compactMap { r -> (Int, String)? in
            guard let id = r["id"].long(), id > 0, let person = r["name"].text() else { return nil }
            guard let dept = r["known_for_department"].text(), dept == "Acting" || dept == "Directing" else { return nil }
            // Someone people would search for, not every extra who shares a word of the name.
            if (r["popularity"].double() ?? 0) < Self.MIN_PERSON_POPULARITY { return nil }
            return (id, person)
        }.filter { seen.insert($0.0).inserted }
        return people.prefix(5).map { KinemaCore.Category.person(id: $0.0, name: $0.1) }
    }

    /** What one person acted in or directed, most popular first. */
    private func credits(_ person: Int, _ kind: Kind) async throws -> [TitleRef] {
        let body = try await call("person/\(person)/combined_credits")
        let media = kindPath(kind)
        let rows = (body["cast"].arr() ?? []) + (body["crew"].arr() ?? []).filter { $0["job"].text() == "Director" }
        func major(_ r: JSON) -> Bool {
            if r["job"].text() == "Director" { return true }
            return kind == .series ? (r["episode_count"].long() ?? 0) >= 3 : (r["order"].long() ?? Int.max) <= 10
        }
        let kept = rows
            .filter { $0["media_type"].text() == media }
            // Talk shows and award nights list everyone who sat on a couch once.
            .filter { r in !(kind == .series && (r["genre_ids"].arr() ?? []).contains { Self.TALK_GENRES.contains($0.long() ?? -1) }) }
            // Playing themselves: interviews, documentaries, award shows.
            .filter { r in !(r["character"].text().map(Self.playsSelf) ?? false) }
        // Real roles first (a few episodes, or high in the billing, or directing), then the most popular. Stable.
        let sorted = kept.enumerated().sorted { a, b in
            let ma = major(a.element) ? 0 : 1
            let mb = major(b.element) ? 0 : 1
            if ma != mb { return ma < mb }
            let pa = a.element["popularity"].double() ?? 0
            let pb = b.element["popularity"].double() ?? 0
            if pa != pb { return pa > pb }
            return a.offset < b.offset
        }.map(\.element)
        var seen = Set<String>()
        return Array(sorted.compactMap { ref($0, kind) }.filter { seen.insert($0.id).inserted }.prefix(60))
    }

    /** IMDb ID to TMDB ID. More than one match is an error, never "take the first". */
    private func find(imdb: String, kind: Kind) async throws -> Int? {
        let key = kind == .movie ? "movie_results" : "tv_results"
        guard let rows = try await call("find/\(imdb)", ("external_source", "imdb_id"))[key].arr() else {
            throw ProviderException.malformed(service: name)
        }
        switch rows.count {
        case 0: return nil
        case 1:
            guard let id = rows[0]["id"].long(), id > 0 else { throw ProviderException.malformed(service: name) }
            return id
        default: throw ProviderException.malformed(service: name)
        }
    }

    /** IMDb ID to TMDB ID and a series' season numbers, so loading episodes later needs no repeat. */
    private let ids = Locked<[String: Int]>([:])
    private let seasonNumbers = Locked<[Int: [Int]]>([:])

    /** The vote floor each recent filtered list settled on, so all its pages agree. */
    private let floors = BoundedCache<String, Int>(max: 50)

    private func tmdbId(_ ref: TitleRef) async throws -> Int? {
        let prefix = "tmdb:\(kindPath(ref.kind)):"
        if ref.id.hasPrefix(prefix), let id = Int(ref.id.dropFirst(prefix.count)) { return id }
        guard let imdb = ref.imdbId else { return nil }
        let key = "\(ref.kind)|\(imdb)"
        if let known = ids.withLock({ $0[key] }) { return known }
        guard let id = try await find(imdb: imdb, kind: ref.kind) else { return nil }
        ids.withLock { $0[key] = id }
        return id
    }

    public func episodes(_ ref: TitleRef) async throws -> [EpisodeInfo] {
        if !active || ref.kind != .series { return [] }
        guard let id = try await tmdbId(ref) else { return [] }
        guard let numbers = seasonNumbers.withLock({ $0[id] }) else {
            return try await detail(ref, episodes: true)?.episodes ?? []
        }
        return try await seasons(id, numbers)
    }

    public func episodes(_ ref: TitleRef, seasons wanted: Set<Int>) async throws -> [EpisodeInfo] {
        if !active || ref.kind != .series { return [] }
        guard let id = try await tmdbId(ref) else { return [] }
        var numbers = seasonNumbers.withLock { $0[id] }
        if numbers == nil {
            _ = try await detail(ref, episodes: false)
            numbers = seasonNumbers.withLock { $0[id] }
        }
        guard let numbers else { return [] }
        return try await seasons(id, numbers.filter { wanted.contains($0) })
    }

    public func detail(_ ref: TitleRef, episodes: Bool) async throws -> TitleDetail? {
        if !active { return nil }
        guard let tmdbId = try await tmdbId(ref) else { return nil }
        let kind = kindPath(ref.kind)
        // The video list is small, and says whether there is a trailer before the page draws its buttons.
        let body = try await call("\(kind)/\(tmdbId)", ("append_to_response", "external_ids,videos"))
        let top = body["imdb_id"].text()
        let external = body["external_ids"]["imdb_id"].text()
        if let top, let external, top != external { throw ProviderException.malformed(service: name) }
        let imdb = (top ?? external).flatMap { isImdbId($0) ? $0 : nil }
        // A title found by IMDb ID must map back to the same ID.
        if let own = ref.imdbId, let imdb, imdb != own { throw ProviderException.malformed(service: name) }
        // The page goes on under its IMDb ID: its episodes, cast and similar titles need no lookup.
        if let imdb { ids.withLock { $0["\(ref.kind)|\(imdb)"] = tmdbId } }
        let title = (ref.kind == .movie ? body["title"] : body["name"]).text() ?? ref.name
        let date = (ref.kind == .movie ? body["release_date"] : body["first_air_date"]).text()
        let minutes = body["runtime"].long() ?? body["episode_run_time"].arr()?.lazy.compactMap { $0.long() }.first { $0 > 0 }
        let runtime = minutes.flatMap { $0 > 0 ? "\($0) min" : nil }
        var list: [EpisodeInfo] = []
        if ref.kind == .series {
            let numbers = seasonList(body)
            seasonNumbers.withLock { $0[tmdbId] = numbers }
            if episodes { list = try await seasons(tmdbId, numbers) }
        }
        var r = ref
        r.id = imdb ?? ref.imdbId ?? ref.id
        r.name = title
        r.poster = Self.image(body["poster_path"].str()) ?? ref.poster
        r.year = date.map { String($0.prefix(4)) } ?? ref.year
        r.released = date ?? ref.released
        let language = body["original_language"].text()?.lowercased()
        return TitleDetail(
            ref: r,
            description: body["overview"].text(),
            background: Self.image(body["backdrop_path"].str(), size: "w1280"),
            genres: Array((body["genres"].arr() ?? []).compactMap { $0["name"].text() }.prefix(8)),
            runtime: runtime,
            rating: body["vote_average"].double().flatMap { $0 > 0 ? "TMDB " + String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), $0) : nil },
            episodes: list,
            sources: [name],
            originalLanguage: language.flatMap { Self.isLanguage($0) ? $0 : nil },
            trailer: Self.trailer(body["videos"]["results"].arr() ?? [])
        )
    }

    /** The main cast in billing order, up to twelve. Empty when TMDB has none. */
    public func cast(_ ref: TitleRef) async throws -> [CastMember] {
        if !active { return [] }
        guard let id = try await tmdbId(ref) else { return [] }
        let rows = try await call("\(kindPath(ref.kind))/\(id)/credits")["cast"].arr() ?? []
        let ordered = rows.enumerated().sorted { a, b in
            let oa = a.element["order"].long() ?? Int.max
            let ob = b.element["order"].long() ?? Int.max
            return oa != ob ? oa < ob : a.offset < b.offset
        }.map(\.element)
        var seen = Set<String>()
        let members = ordered.compactMap { c -> CastMember? in
            guard let name = c["name"].text() else { return nil }
            return CastMember(name: name, role: c["character"].text(), photo: Self.image(c["profile_path"].str(), size: "w185"))
        }.filter { seen.insert($0.name).inserted }
        return Array(members.prefix(12))
    }

    /** TMDB's recommendations for the title, else its similar titles. */
    public func similar(_ ref: TitleRef) async throws -> [TitleRef] {
        if !active { return [] }
        guard let id = try await tmdbId(ref) else { return [] }
        let path = "\(kindPath(ref.kind))/\(id)"
        let recommended = try results(try await call("\(path)/recommendations", ("page", "1")), ref.kind)
        if !recommended.isEmpty { return recommended }
        return try results(try await call("\(path)/similar", ("page", "1")), ref.kind)
    }

    private func seasonList(_ body: JSON) -> [Int] {
        var seen = Set<Int>()
        return (body["seasons"].arr() ?? [])
            .compactMap { s -> Int? in
                guard let n = s["season_number"].long(), (s["episode_count"].long() ?? 0) > 0 else { return nil }
                return n
            }
            .filter { (0...1000).contains($0) && seen.insert($0).inserted }
    }

    private struct SeasonKey: Hashable {
        let show: Int
        let season: Int
    }

    /** Seasons already loaded, so the title page reuses the one the Resume screen loaded. */
    private let seasonCache = Locked<[SeasonKey: [EpisodeInfo]]>([:])

    private func seasons(_ tvId: Int, _ numbers: [Int]) async throws -> [EpisodeInfo] {
        // Six at a time: a long show's seasons arrive in two rounds instead of four.
        let parts = try await withThrowingTaskGroup(of: (Int, [EpisodeInfo]).self) { group in
            var results: [Int: [EpisodeInfo]] = [:]
            var next = 0
            func add() {
                guard next < numbers.count else { return }
                let i = next
                let n = numbers[i]
                next += 1
                group.addTask { [self] in (i, try await season(tvId, n)) }
            }
            for _ in 0..<min(6, numbers.count) { add() }
            while let (i, list) = try await group.next() {
                results[i] = list
                add()
            }
            return results
        }
        var seen = Set<[Int]>()
        return numbers.indices.flatMap { parts[$0] ?? [] }.filter { seen.insert([$0.season, $0.episode]).inserted }
    }

    private func season(_ tvId: Int, _ n: Int) async throws -> [EpisodeInfo] {
        let key = SeasonKey(show: tvId, season: n)
        if let cached = seasonCache.withLock({ $0[key] }) { return cached }
        let season = try await call("tv/\(tvId)/season/\(n)")
        let list = (season["episodes"].arr() ?? []).compactMap { e -> EpisodeInfo? in
            guard let number = e["episode_number"].long(), (1...1000).contains(number) else { return nil }
            return EpisodeInfo(
                season: n,
                episode: number,
                title: e["name"].text() ?? "Episode \(number)",
                overview: e["overview"].text(),
                thumbnail: Self.image(e["still_path"].str()),
                released: e["air_date"].text()
            )
        }
        seasonCache.withLock { $0[key] = list }
        return list
    }

    /**
     * The trailer to open: a YouTube video, a trailer before a teaser, an
     * official one first. Nil when there is none.
     */
    public static func trailer(_ videos: [JSON]) -> String? {
        let usable = videos.filter { v in
            v["site"].text() == "YouTube" && (v["key"].text().map(isYoutubeId) ?? false) &&
                (v["type"].text() == "Trailer" || v["type"].text() == "Teaser")
        }
        let best = usable.enumerated().min { a, b in
            let ta = a.element["type"].text() == "Trailer" ? 0 : 1
            let tb = b.element["type"].text() == "Trailer" ? 0 : 1
            if ta != tb { return ta < tb }
            let oa = a.element["official"].isTrue ? 0 : 1
            let ob = b.element["official"].isTrue ? 0 : 1
            if oa != ob { return oa < ob }
            return a.offset < b.offset
        }
        return best?.element["key"].text()
    }

    static func isYoutubeId(_ s: String) -> Bool {
        s.utf8.count == 11 && s.unicodeScalars.allSatisfy { ($0.isASCII && ($0.properties.isAlphabetic || ("0"..."9").contains($0))) || $0 == "_" || $0 == "-" }
    }

    static func playsSelf(_ character: String) -> Bool {
        character.range(of: #"^(self|himself|herself|themselves)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func isLanguage(_ s: String) -> Bool {
        s.utf8.count == 2 && s.utf8.allSatisfy { $0 >= 97 && $0 <= 122 }
    }

    static let MIN_PERSON_POPULARITY = 2.0
    /** A filtered list with fewer titles than this asks again with a lower vote floor. */
    static let ENOUGH = 20
    /** The lowest vote floor: below it, a score is one or two people's opinion. */
    static let FEWEST_VOTES = 10
    /** Pages of a category, at 20 titles each. */
    static let MAX_PAGES = 20
    /** TMDB's TV genres News and Talk. */
    static let TALK_GENRES: Set<Int> = [10763, 10767]

    /**
     * Only plain `.jpg`/`.png` paths. w500 suits posters and episode stills;
     * a backdrop shown full screen takes w1280.
     */
    public static func image(_ path: String?, size: String = "w500") -> String? {
        guard let path, path.range(of: #"^/[A-Za-z0-9_.-]{1,255}$"#, options: .regularExpression) != nil, !path.contains("..") else { return nil }
        guard path.hasSuffix(".jpg") || path.hasSuffix(".png") else { return nil }
        return "https://image.tmdb.org/t/p/\(size)\(path)"
    }
}

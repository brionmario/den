// Ported from android/app/src/main/java/com/brionmario/den/data/Catalog.kt at 5570daf.
import Foundation
import DenCore

/** Runs [block]; any failure but cancellation reads as nil. */
func quiet<T>(_ block: () async throws -> T) async throws -> T? {
    do {
        return try await block()
    } catch is CancellationError {
        throw CancellationError()
    } catch {
        if Task.isCancelled { throw CancellationError() }
        return nil
    }
}

/**
 * Metadata from the ordered provider list: the first active provider is
 * primary (search and browse); the others only fill in what is missing.
 */
public final class Catalog: Sendable {
    private let settings: Settings
    private let cinemeta: Cinemeta
    private let tmdb: Tmdb
    /** TMDB as an open private account may ask it. Inactive for everyone else. */
    private let openTmdb: Tmdb
    // Each title's page, kept for the last titles opened or rested on, so a long
    // session of browsing doesn't keep every title it passed over.
    private let details = BoundedCache<String, TitleDetail>(max: Catalog.TITLES_KEPT)

    public init(settings: Settings, cinemeta: Cinemeta = Cinemeta(), tmdb via: @escaping @Sendable () -> Via?, open: @escaping @Sendable () -> Via? = { nil }) {
        self.settings = settings
        self.cinemeta = cinemeta
        tmdb = Tmdb(via: via)
        openTmdb = Tmdb(adult: true, via: open)
    }

    private func source(_ p: MetadataProvider) -> MetadataSource {
        switch p {
        case .cinemeta: return cinemeta
        case .tmdb: return tmdb
        }
    }

    private func ordered() -> [MetadataSource] {
        settings.state.providers.map(source).filter(\.active)
    }

    private func orderedOrCinemeta() -> [MetadataSource] {
        let o = ordered()
        return o.isEmpty ? [cinemeta] : o
    }

    public var primaryName: String { ordered().first?.name ?? cinemeta.name }

    private struct Stamped<T> {
        let at: Int
        let value: T
    }

    /**
     * Browse rows are kept in memory for [ROW_TTL_MS], so switching tabs or coming
     * back from a title shows them at once instead of downloading them again.
     */
    private let rows = BoundedCache<String, Stamped<[TitleRef]>>(max: Catalog.ROWS_KEPT)

    private func fresh<T>(_ s: Stamped<T>?, _ ttl: Int) -> T? {
        guard let s, uptimeMs() - s.at < ttl else { return nil }
        return s.value
    }

    /** The cached row, if it is still fresh. Lets a screen draw it on the first frame. */
    public func cachedRow(_ kind: Kind, genre: Genre? = nil) -> [TitleRef]? {
        fresh(rows[rowKey(kind, genre)], Self.ROW_TTL_MS)
    }

    /** Popular titles, or popular titles of one genre. */
    public func row(_ kind: Kind, genre: Genre? = nil) async throws -> [TitleRef] {
        if let cached = cachedRow(kind, genre: genre) { return cached }
        let primary = ordered().first ?? cinemeta
        let list = out(genre == nil ? try await primary.popular(kind: kind, page: 1) : try await primary.genre(kind: kind, genre: genre!))
        rows[rowKey(kind, genre)] = Stamped(at: uptimeMs(), value: list)
        return list
    }

    /** Browse rows hold only titles that are out: one that isn't has no sources yet. Search keeps them. */
    private func out(_ list: [TitleRef]) -> [TitleRef] {
        let today = Release.today()
        return list.filter { !Release.notOutYet($0, today) }
    }

    private func rowKey(_ kind: Kind, _ genre: Genre?) -> String { "\(primaryName)|\(kind.name)|\(genre?.name ?? "popular")" }

    /** The provider that gives [listing]: the primary if it can, else the first other active one. Nil hides the row. */
    public func listingSource(_ listing: Listing) -> String? { ordered().first { $0.offers(listing) }?.name }

    public func cachedListing(_ kind: Kind, _ listing: Listing) -> [TitleRef]? {
        guard let key = listingKey(kind, listing) else { return nil }
        return fresh(rows[key], Self.ROW_TTL_MS)
    }

    /** Trending or Top rated; empty when no active provider offers it. */
    public func listing(_ kind: Kind, _ listing: Listing) async throws -> [TitleRef] {
        if let cached = cachedListing(kind, listing) { return cached }
        guard let source = ordered().first(where: { $0.offers(listing) }) else { return [] }
        let list = out(try await source.listing(kind: kind, listing: listing))
        rows["\(source.name)|\(kind.name)|\(listing.name)"] = Stamped(at: uptimeMs(), value: list)
        return list
    }

    private func listingKey(_ kind: Kind, _ listing: Listing) -> String? {
        listingSource(listing).map { "\($0)|\(kind.name)|\(listing.name)" }
    }

    /** The provider that lists [category]'s [kind] in [sort]: the primary when it can. */
    private func browser(_ category: DenCore.Category, _ kind: Kind, _ sort: Sort? = nil) -> MetadataSource? {
        orderedOrCinemeta().first { s in
            let sorts = s.sorts(category: category, kind: kind)
            return sort.map { sorts.contains($0) } ?? !sorts.isEmpty
        }
    }

    /** The orders [category]'s [kind] can be listed in, the default first; empty when no provider has it. */
    public func sorts(_ category: DenCore.Category, _ kind: Kind) -> [Sort] {
        browser(category, kind)?.sorts(category: category, kind: kind) ?? []
    }

    /** Movies, then shows: the kinds [category] has. Empty hides it. */
    public func kinds(_ category: DenCore.Category) -> [Kind] {
        [Kind.movie, .series].filter { browser(category, $0) != nil }
    }

    /** The category tiles to show: those some active provider can list. */
    public func categories() -> [DenCore.Category] {
        DenCore.Category.tiles.filter { !kinds($0).isEmpty }
    }

    private func browseKey(_ category: DenCore.Category, _ kind: Kind, _ sort: Sort, _ page: Int) -> String? {
        browser(category, kind, sort).map { "\($0.name)|\(category.key)|\(kind.name)|\(sort.name)|\(page)" }
    }

    private let pages = BoundedCache<String, Stamped<Page>>(max: Catalog.ROWS_KEPT)

    public func cachedPage(_ category: DenCore.Category, _ kind: Kind, _ sort: Sort, _ page: Int) -> Page? {
        guard let key = browseKey(category, kind, sort, page) else { return nil }
        return fresh(pages[key], Self.ROW_TTL_MS)
    }

    /** One page of a category page; an empty last page when no provider lists it. */
    public func browse(_ category: DenCore.Category, _ kind: Kind, _ sort: Sort, _ page: Int) async throws -> Page {
        if let cached = cachedPage(category, kind, sort, page) { return cached }
        guard let source = browser(category, kind, sort) else { return Page(items: [], more: false) }
        var result = try await source.browse(category: category, kind: kind, sort: sort, page: page)
        result.items = out(result.items)
        pages["\(source.name)|\(category.key)|\(kind.name)|\(sort.name)|\(page)"] = Stamped(at: uptimeMs(), value: result)
        return result
    }

    /**
     * The provider that lists [kind] narrowed by [filters] in [sort]: the first in the
     * user's order that can, so a plain genre page stays with the primary and a
     * filtered one goes to TMDB.
     */
    private func finder(_ kind: Kind, _ filters: Filters, _ sort: Sort) -> MetadataSource? {
        orderedOrCinemeta().first { $0.canFind(kind: kind, filters: filters, sort: sort) }
    }

    /** Whether Year, Rating and Language can be set: only TMDB lists by them. */
    public var filtersActive: Bool { tmdb.active }

    /** The genres [kind] can be narrowed to. */
    public func genres(_ kind: Kind) -> [Genre] {
        Genre.allCases.filter { finder(kind, Filters(genre: $0), .popular) != nil }
    }

    /** The orders [kind] with [filters] can be listed in, Popular first; empty when no provider can list it. */
    public func findSorts(_ kind: Kind, _ filters: Filters) -> [Sort] {
        Sort.allCases.filter { finder(kind, filters, $0) != nil }
    }

    private func findKey(_ kind: Kind, _ filters: Filters, _ sort: Sort, _ page: Int) -> String? {
        finder(kind, filters, sort).map { "\($0.name)|find|\(kind.name)|\(filters.key)|\(sort.name)|\(page)" }
    }

    public func cachedFind(_ kind: Kind, _ filters: Filters, _ sort: Sort, _ page: Int) -> Page? {
        guard let key = findKey(kind, filters, sort, page) else { return nil }
        return fresh(pages[key], Self.ROW_TTL_MS)
    }

    /** One page of [kind] narrowed by [filters]; an empty last page when no provider can list it. */
    public func find(_ kind: Kind, _ filters: Filters, _ sort: Sort, _ page: Int) async throws -> Page {
        if let cached = cachedFind(kind, filters, sort, page) { return cached }
        guard let source = finder(kind, filters, sort) else { return Page(items: [], more: false) }
        var result = try await source.find(kind: kind, filters: filters, sort: sort, page: page)
        result.items = out(result.items)
        pages["\(source.name)|find|\(kind.name)|\(filters.key)|\(sort.name)|\(page)"] = Stamped(at: uptimeMs(), value: result)
        return result
    }

    private let peopleFound = BoundedCache<String, [DenCore.Category]>(max: 20)

    /** People (`Category.person`) whose names match [query], for search suggestions; empty without TMDB. */
    public func people(_ query: String) async throws -> [DenCore.Category] {
        if !tmdb.active { return [] }
        let key = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let known = peopleFound[key] { return known }
        let found = try await tmdb.people(query)
        peopleFound[key] = found
        return found
    }

    /**
     * Our genres of a title, from the page already loaded or else one light request
     * to the first provider that knows it. Empty when none of its genres are ours.
     */
    public func genresOf(_ ref: TitleRef) async throws -> [Genre] {
        var names = knownDetail(ref)?.genres
        if names == nil {
            for s in asked(ref) {
                if let g = try await quiet({ try await s.detail(ref, episodes: false) })??.genres, !g.isEmpty {
                    names = g
                    break
                }
            }
        }
        var seen = Set<Genre>()
        return (names ?? []).compactMap(Genre.fromName).filter { seen.insert($0).inserted }
    }

    /** Movies and shows found for one query. */
    public struct SearchResults: Sendable {
        public let movies: [TitleRef]
        public let series: [TitleRef]
    }

    /** The last few searches, so going back to the results doesn't search again. */
    private let searches = BoundedCache<String, Stamped<SearchResults>>(max: 12)

    private func searchKey(_ query: String) -> String { "\(primaryName)|\(query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())" }

    public func cachedSearch(_ query: String) -> SearchResults? {
        fresh(searches[searchKey(query)], Self.SEARCH_TTL_MS)
    }

    /** Searches movies and series in parallel on the primary provider. */
    public func search(_ query: String) async throws -> SearchResults {
        if let cached = cachedSearch(query) { return cached }
        let primary = ordered().first ?? cinemeta
        async let movies = primary.search(kind: .movie, query: query)
        async let series = primary.search(kind: .series, query: query)
        let result = SearchResults(movies: try await movies, series: try await series)
        searches[searchKey(query)] = Stamped(at: uptimeMs(), value: result)
        return result
    }

    /** What TMDB finds for an open private account, movies and shows in turn. Never kept. */
    public func searchOpen(_ query: String) async throws -> [TitleRef] {
        async let movies = openTmdb.search(kind: .movie, query: query)
        async let series = openTmdb.search(kind: .series, query: query)
        let (m, s) = try await (movies, series)
        return (0..<max(m.count, s.count)).flatMap { i in [m, s].compactMap { $0.indices.contains(i) ? $0[i] : nil } }
    }

    /** Who may be asked about a title: an adult one is only for an open account. */
    private func asked(_ ref: TitleRef) -> [MetadataSource] { ref.adult == true ? [openTmdb] : orderedOrCinemeta() }

    /**
     * The title a file in the viewer's folder is, or nil when that isn't certain. A provider
     * that doesn't have it (Cinemeta lacks many short films) leaves it to the next one. The
     * title goes by its IMDb ID when it has one, as everywhere else in the app.
     */
    public func match(_ name: FolderName) async throws -> TitleRef? {
        var failure: Error?
        for p in orderedOrCinemeta() {
            do {
                guard var hit = FolderName.pick(name, from: try await p.search(kind: name.kind, query: name.title)) else { continue }
                if hit.imdbId == nil, let id = try await p.detail(hit, episodes: false)?.ref.imdbId { hit.id = id }
                return hit
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if Task.isCancelled { throw CancellationError() }
                failure = failure ?? error
            }
        }
        // Not "no such title": it is asked for again next time.
        if let failure { throw failure }
        return nil
    }

    /** A title's page as far as it has loaded: the full detail, else the first provider's answer. */
    public func knownDetail(_ ref: TitleRef) -> TitleDetail? {
        details[ref.id] ?? loads.withLock { $0[ref.id] }?.partial.current
    }

    /** True once [detail] would return at once. */
    public func hasDetail(_ ref: TitleRef) -> Bool { details.containsKey(ref.id) }

    /** The full detail: every provider merged. */
    public func detail(_ ref: TitleRef) async throws -> TitleDetail {
        if let d = details[ref.id] { return d }
        return try await load(ref).task.value
    }

    /**
     * The detail as it arrives: the primary provider's answer first, so the page
     * can draw, then the merged one. Ends after the merged one; fails only when
     * no provider knows the title.
     */
    public func detailUpdates(_ ref: TitleRef) -> AsyncThrowingStream<TitleDetail, Error> {
        AsyncThrowingStream { continuation in
            if let d = details[ref.id] {
                continuation.yield(d)
                continuation.finish()
                return
            }
            let load = load(ref)
            let id = UUID()
            load.listen(id, continuation)
            let waiter = Task {
                do {
                    let full = try await load.task.value
                    load.unlisten(id)
                    continuation.yield(full)
                    continuation.finish()
                } catch {
                    load.unlisten(id)
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                waiter.cancel()
                load.unlisten(id)
            }
        }
    }

    /**
     * Starts loading a title in the background, such as when its card is shown for
     * a moment, and hands the result to [loaded] (to fetch its backdrop, say).
     */
    public func prefetch(_ ref: TitleRef, loaded: @escaping @Sendable (TitleDetail) -> Void = { _ in }) {
        if details.containsKey(ref.id) { return }
        let load = load(ref)
        Task.detached(priority: .utility) {
            if let d = try? await load.task.value { loaded(d) }
        }
    }

    private final class Partial: Sendable {
        let detail: TitleDetail
        let seasons: Set<Int>
        init(_ detail: TitleDetail, _ seasons: Set<Int>) {
            self.detail = detail
            self.seasons = seasons
        }
    }

    private let partial = BoundedCache<String, Partial>(max: Catalog.TITLES_KEPT)
    private let partialGates = BoundedCache<String, AsyncMutex>(max: Catalog.TITLES_KEPT)

    /**
     * A show as far as playing one episode needs: its details and the episode's season,
     * plus the next season when the episode ends its season (for Next episode). Opening
     * Continue watching or the player costs a request or two, not one per season. The
     * full detail is used when it is already loaded.
     */
    public func around(_ ref: TitleRef, season: Int?, episode: Int?) async throws -> TitleDetail {
        if let d = details[ref.id] { return d }
        // A provider that sends every episode with the title (Cinemeta) makes the whole load cheap already.
        guard ref.kind == .series, let season, let episode, ordered().first?.seasonsSeparately == true else {
            return try await detail(ref)
        }
        let gate = partialGates.getOrPut(ref.id) { AsyncMutex() }
        return try await gate.withLock { [self] in
            if let d = details[ref.id] { return d }
            var part: Partial
            if let known = partial[ref.id] {
                part = known
            } else {
                // A season counts as loaded only once it has episodes: one that failed to load is
                // asked for again, not taken for an empty season.
                let d = try await mergeDetail(asked(ref), ref, primaryName: primaryName, seasons: [season])
                part = Partial(d, Set(d.episodes.map(\.season)))
            }
            func add(_ s: Int) async throws {
                if part.seasons.contains(s) { return }
                let more = try await quiet { try await firstWithEpisodes(part.detail.ref, [s]) } ?? []
                if more.isEmpty { return }
                var seen = Set<[Int]>()
                var d = part.detail
                d.episodes = (d.episodes + more).filter { seen.insert([$0.season, $0.episode]).inserted }
                part = Partial(d, part.seasons.union([s]))
            }
            try await add(season)
            // The next season only when this one is known to have ended: without its episodes,
            // the next season's first would pass for the next episode.
            if season > 0 && part.seasons.contains(season) && part.detail.episodeAfter(season, episode) == nil { try await add(season + 1) }
            partial[ref.id] = part
            return part.detail
        }
    }

    /** Starts [around] in the background, as [prefetch] does for the whole title. */
    public func prefetchAround(_ ref: TitleRef, season: Int?, episode: Int?, loaded: @escaping @Sendable (TitleDetail) -> Void = { _ in }) {
        if details.containsKey(ref.id) { return }
        Task.detached(priority: .utility) { [self] in
            if let d = try? await around(ref, season: season, episode: episode) { loaded(d) }
        }
    }

    private func firstWithEpisodes(_ ref: TitleRef, _ seasons: Set<Int>) async throws -> [EpisodeInfo] {
        for p in asked(ref) {
            let list = try await quiet { try await p.episodes(ref, seasons: seasons) } ?? []
            if !list.isEmpty { return list }
        }
        return []
    }

    /** One title's load, shared by the page, the player and prefetching. */
    private final class Load: Sendable {
        let partial = Locked<TitleDetail?>(nil)
        private let listeners = Locked<[UUID: AsyncThrowingStream<TitleDetail, Error>.Continuation]>([:])
        private let taskBox = Locked<Task<TitleDetail, Error>?>(nil)

        var task: Task<TitleDetail, Error> { taskBox.current! }

        func start(_ task: Task<TitleDetail, Error>) { taskBox.withLock { $0 = task } }

        /** The first provider's answer: kept, and sent to everyone waiting. */
        func publish(_ d: TitleDetail) {
            partial.withLock { $0 = d }
            for c in listeners.current.values { c.yield(d) }
        }

        func listen(_ id: UUID, _ c: AsyncThrowingStream<TitleDetail, Error>.Continuation) {
            let known = listeners.withLock { map -> TitleDetail? in
                map[id] = c
                return partial.current
            }
            if let known { c.yield(known) }
        }

        func unlisten(_ id: UUID) { listeners.withLock { $0[id] = nil } }
    }

    /** One load per title at a time. */
    private let loads = Locked<[String: Load]>([:])

    private func load(_ ref: TitleRef) -> Load {
        loads.withLock { map in
            if let existing = map[ref.id] { return existing }
            let l = Load()
            map[ref.id] = l
            l.start(Task.detached(priority: .userInitiated) { [self] in
                defer { loads.withLock { if $0[ref.id] === l { $0[ref.id] = nil } } }
                return try await merged(ref) { l.publish($0) }
            })
            return l
        }
    }

    private func merged(_ ref: TitleRef, _ first: @Sendable (TitleDetail) -> Void) async throws -> TitleDetail {
        let merged = try await mergeDetail(asked(ref), ref, primaryName: primaryName, first: first)
        // A show whose episodes didn't load is not kept, so opening it again asks again.
        if merged.ref.kind != .series || !merged.episodes.isEmpty {
            details[ref.id] = merged
            details[merged.ref.id] = merged
        }
        return merged
    }

    /** The computer was asked again: its TMDB key may be new, or replaced. */
    public func retryTmdb() {
        tmdb.retry()
        openTmdb.retry()
    }

    /** Whether cast and More like this can be shown: they come from TMDB. */
    public var extrasActive: Bool { tmdb.active }

    private let casts = BoundedCache<String, [CastMember]>(max: Catalog.TITLES_KEPT)
    private let similars = BoundedCache<String, [TitleRef]>(max: Catalog.TITLES_KEPT)

    /** The main cast, loaded the first time it is asked for and kept for recent titles. */
    public func cast(_ ref: TitleRef) async throws -> [CastMember] {
        if let known = casts[ref.id] { return known }
        let list = try await (ref.adult == true ? openTmdb : tmdb).cast(ref)
        casts[ref.id] = list
        return list
    }

    /** Titles like this one, loaded the first time they are asked for and kept for recent titles. */
    public func similar(_ ref: TitleRef) async throws -> [TitleRef] {
        if let known = similars[ref.id] { return known }
        let list = try await (ref.adult == true ? openTmdb : tmdb).similar(ref)
        similars[ref.id] = list
        return list
    }

    public static let ROW_TTL_MS = 30 * 60 * 1000
    public static let SEARCH_TTL_MS = 10 * 60 * 1000
    /** Titles whose details stay in memory. */
    public static let TITLES_KEPT = 60
    /** Browse rows and category pages that stay in memory: every row of Home, Shows and Movies, and more. */
    public static let ROWS_KEPT = 120
}

/**
 * Primary detail first, then each other provider fills only missing fields.
 * Enrichment and the episode list load in parallel, after [first] has the
 * primary answer; their failures are quiet.
 */
func mergeDetail(
    _ providers: [MetadataSource],
    _ ref: TitleRef,
    primaryName: String,
    /** Only these seasons' episodes, for a provider that loads them separately; nil for all. */
    seasons: Set<Int>? = nil,
    first: @Sendable (TitleDetail) -> Void = { _ in }
) async throws -> TitleDetail {
    var base: TitleDetail?
    var from: MetadataSource?
    var firstError: Error?
    for p in providers {
        do {
            guard let d = try await p.detail(ref, episodes: false) else { continue }
            base = d
            from = p
            break
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if Task.isCancelled { throw CancellationError() }
            if firstError == nil { firstError = error }
        }
    }
    guard let primary = base, let from else {
        throw firstError ?? ProviderException.service(service: primaryName, detail: "this title wasn't found")
    }
    first(primary)

    let others = providers.filter { $0 !== from && !primary.sources.contains($0.name) }
    // The primary's own episodes first; another provider's only if it has none.
    async let own: [EpisodeInfo] = {
        if primary.ref.kind == .series && primary.episodes.isEmpty {
            return try await quiet { try await from.loadEpisodes(primary.ref, seasons) } ?? []
        }
        return primary.episodes
    }()
    let extras: [(MetadataSource, TitleDetail?)] = try await withThrowingTaskGroup(of: (Int, TitleDetail?).self) { group in
        for (i, p) in others.enumerated() {
            group.addTask { (i, try await quiet { try await p.detail(primary.ref, episodes: false) } ?? nil) }
        }
        var found: [Int: TitleDetail] = [:]
        for try await (i, d) in group { found[i] = d }
        return others.indices.map { (others[$0], found[$0]) }
    }

    var merged = primary
    for (p, pending) in extras {
        guard let extra = pending else { continue }
        if let a = extra.ref.imdbId, let b = merged.ref.imdbId, a != b { continue }
        merged.ref.id = merged.ref.imdbId ?? extra.ref.imdbId ?? merged.ref.id
        merged.ref.poster = merged.ref.poster ?? extra.ref.poster
        merged.ref.year = merged.ref.year ?? extra.ref.year
        merged.ref.released = merged.ref.released ?? extra.ref.released
        merged.description = merged.description ?? extra.description
        merged.background = merged.background ?? extra.background
        if merged.genres.isEmpty { merged.genres = extra.genres }
        merged.runtime = merged.runtime ?? extra.runtime
        merged.rating = joinRatings(merged.rating, extra.rating)
        if merged.episodes.isEmpty { merged.episodes = extra.episodes }
        merged.sources.append(p.name)
        merged.originalLanguage = merged.originalLanguage ?? extra.originalLanguage
        merged.countryLanguage = merged.countryLanguage ?? extra.countryLanguage
        merged.trailer = merged.trailer ?? extra.trailer
    }
    var episodes = try await own
    if episodes.isEmpty { episodes = merged.episodes }
    if merged.ref.kind == .series && episodes.isEmpty {
        for (p, _) in extras {
            episodes = try await quiet { try await p.loadEpisodes(merged.ref, seasons) } ?? []
            if !episodes.isEmpty { break }
        }
    }
    merged.episodes = episodes
    return merged
}

/** Each site's rating once, IMDb first: "IMDb 7.8 · TMDB 7.5". Nil when there is none. */
func joinRatings(_ ratings: String?...) -> String? {
    var seen = Set<String>()
    let parts = ratings.compactMap { $0 }
        .flatMap { $0.components(separatedBy: " · ") }
        .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        .filter { seen.insert(String($0.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false).first ?? "")).inserted }
    let sorted = parts.enumerated().sorted { a, b in
        let pa = a.element.hasPrefix("IMDb ") ? 0 : 1
        let pb = b.element.hasPrefix("IMDb ") ? 0 : 1
        return pa != pb ? pa < pb : a.offset < b.offset
    }.map(\.element)
    return sorted.isEmpty ? nil : sorted.joined(separator: " · ")
}

extension MetadataSource {
    func loadEpisodes(_ ref: TitleRef, _ seasons: Set<Int>?) async throws -> [EpisodeInfo] {
        if let seasons { return try await episodes(ref, seasons: seasons) }
        return try await episodes(ref)
    }
}

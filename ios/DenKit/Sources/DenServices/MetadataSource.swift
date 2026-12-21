// Ported from android/app/src/main/java/com/brionmario/den/providers/MetadataSource.kt at 5570daf.
import Foundation
import DenCore

/** A metadata provider. Inactive providers (missing credential) are skipped, not errors. */
public protocol MetadataSource: AnyObject, Sendable {
    var name: String { get }
    var active: Bool { get }
    func popular(kind: Kind, page: Int) async throws -> [TitleRef]
    /** Popular titles of one genre; empty when this provider has no such genre for [kind]. */
    func genre(kind: Kind, genre: Genre) async throws -> [TitleRef]
    func search(kind: Kind, query: String) async throws -> [TitleRef]

    /** Whether this provider can give [listing] now. Most offer none. */
    func offers(_ listing: Listing) -> Bool
    /** The titles of [listing]; only called when [offers] says so. */
    func listing(kind: Kind, listing: Listing) async throws -> [TitleRef]

    /** Whether this provider can list [kind] narrowed by [filters], in [sort]. */
    func canFind(kind: Kind, filters: Filters, sort: Sort) -> Bool
    /** One page of [kind] narrowed by [filters], counted from 1; only called when [canFind] says so. */
    func find(kind: Kind, filters: Filters, sort: Sort, page: Int) async throws -> Page

    /** The orders this provider can list [category]'s [kind] in, the default first. Empty: it can't list it. */
    func sorts(category: DenCore.Category, kind: Kind) -> [Sort]
    /** One page of [category], counted from 1; only called with a sort [sorts] gives. */
    func browse(category: DenCore.Category, kind: Kind, sort: Sort, page: Int) async throws -> Page

    /**
     * Nil when this provider doesn't know the title. With [episodes] false a
     * provider that needs extra requests for them may leave them out; get them
     * with [episodes] then.
     */
    func detail(_ ref: TitleRef, episodes: Bool) async throws -> TitleDetail?

    /** A series' episodes, for a detail that was loaded without them. */
    func episodes(_ ref: TitleRef) async throws -> [EpisodeInfo]

    /** True when episodes cost a request per season, so loading fewer seasons is worth it. */
    var seasonsSeparately: Bool { get }

    /**
     * Only the episodes of [seasons]. A provider that loads a season per request
     * (TMDB) asks for just those; others filter their whole list.
     */
    func episodes(_ ref: TitleRef, seasons: Set<Int>) async throws -> [EpisodeInfo]
}

public extension MetadataSource {
    func offers(_ listing: Listing) -> Bool { false }
    func listing(kind: Kind, listing: Listing) async throws -> [TitleRef] { [] }
    func canFind(kind: Kind, filters: Filters, sort: Sort) -> Bool { false }
    func find(kind: Kind, filters: Filters, sort: Sort, page: Int) async throws -> Page { Page(items: [], more: false) }
    func sorts(category: DenCore.Category, kind: Kind) -> [Sort] { defaultSorts(category: category, kind: kind) }
    func browse(category: DenCore.Category, kind: Kind, sort: Sort, page: Int) async throws -> Page {
        try await defaultBrowse(category: category, kind: kind, sort: sort, page: page)
    }
    func episodes(_ ref: TitleRef) async throws -> [EpisodeInfo] { try await detail(ref, episodes: true)?.episodes ?? [] }
    var seasonsSeparately: Bool { false }
    func episodes(_ ref: TitleRef, seasons: Set<Int>) async throws -> [EpisodeInfo] {
        try await episodes(ref).filter { seasons.contains($0.season) }
    }
    func popular(kind: Kind) async throws -> [TitleRef] { try await popular(kind: kind, page: 1) }
    func detail(_ ref: TitleRef) async throws -> TitleDetail? { try await detail(ref, episodes: true) }

    /** The interface's own `sorts`, for a provider that overrides it and falls back (Kotlin's `super.sorts`). */
    func defaultSorts(category: DenCore.Category, kind: Kind) -> [Sort] {
        guard let f = Filters.of(category) else { return [] }
        return Sort.allCases.filter { canFind(kind: kind, filters: f, sort: $0) }
    }

    /** The interface's own `browse` (Kotlin's `super.browse`). */
    func defaultBrowse(category: DenCore.Category, kind: Kind, sort: Sort, page: Int) async throws -> Page {
        guard let f = Filters.of(category) else { return Page(items: [], more: false) }
        return try await find(kind: kind, filters: f, sort: sort, page: page)
    }
}

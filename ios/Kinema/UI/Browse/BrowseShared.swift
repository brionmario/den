import KinemaCore
import KinemaServices
import SwiftUI
import Perception

// Pieces shared by Home, the Movies and Shows tabs, Watchlist, Search and the
// category pages. Ported from android/.../ui/HomeScreens.kt and Categories.kt.

/// A bar for how far, the episode, and the time left, for a title with an unfinished playback.
func resumeInfo(_ library: LibraryData, _ title: TitleRef) -> PosterInfo {
    guard let r = library.resumePoint(title.id) else { return PosterInfo() }
    return PosterInfo(progress: r.fraction, badge: r.episodeLabel, caption: r.leftMs.map(timeLeft))
}

/// "Crime shows", "Keanu Reeves movies": what a page or suggestion of a category lists.
func categoryTitle(_ category: Category, _ kind: Kind) -> String {
    "\(category.label) \(kind == .movie ? "movies" : "shows")"
}

/// "Movies" or "Shows".
func kindLabel(_ kind: Kind) -> String { kind == .movie ? "Movies" : "Shows" }

/// The long-press menu of a poster: keep it in, or take it out of, the watchlist.
struct WatchlistMenu: View {
    let title: TitleRef
    @Environment(AppModel.self) private var app

    var body: some View {
        WithPerceptionTracking {
            let saved = app.library.state.titles.contains { $0.title.id == title.id }
            Button {
                app.library.toggle(title)
            } label: {
                Label(saved ? "Remove from Watchlist" : "Add to Watchlist", systemImage: saved ? "bookmark.slash" : "bookmark")
            }
        }
    }
}

/**
 * A browse row from the catalog. It draws from the in-memory cache at once when
 * it can, so coming back to a tab doesn't flash "Loading". A list no active
 * provider offers is left out, not filled with something else.
 */
struct CatalogShelf: View {
    let title: String
    let kind: Kind
    var genre: Genre? = nil
    var listing: Listing? = nil
    var exclude: Set<String> = []
    /// Its first ten, numbered.
    var ranked = false
    var onLoaded: ([TitleRef]) -> Void = { _ in }

    @Environment(AppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var items: [TitleRef]?
    @State private var error: String?
    @State private var attempt = 0

    var body: some View {
        WithPerceptionTracking {
            let providers = app.settings.state.providers
            let source = listing.flatMap { app.catalog.listingSource($0) }
            let library = app.library.state
            Group {
                if listing != nil && source == nil {
                    EmptyView()
                } else if let list = (items ?? cached())?.filter({ !exclude.contains($0.id) }) {
                    if ranked && list.count >= 10 {
                        TopTenShelf(title: title, items: list)
                    } else if !list.isEmpty {
                        Shelf(title: title, items: list, open: app.openTitle, info: { resumeInfo(library, $0) }) { WatchlistMenu(title: $0) }
                    }
                } else if let error {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(title).font(.title3.weight(.semibold)).foregroundStyle(Palette.text)
                        Text("Couldn't load: \(error)").font(.footnote).foregroundStyle(Palette.muted)
                        Button("Try again") { attempt += 1 }.buttonStyle(.bordered)
                    }
                    .padding(.horizontal, Spacing.page)
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(title).font(.title3.weight(.semibold)).foregroundStyle(Palette.text)
                        // Same height as a shelf, so rows don't jump when posters arrive.
                        Text("Loading…").foregroundStyle(Palette.muted).frame(height: PosterSize.width(sizeClass) * 1.5, alignment: .leading)
                    }
                    .padding(.horizontal, Spacing.page)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .task(id: "\(providers.map(\.rawValue))|\(source ?? "")|\(attempt)") {
                if let hit = cached() {
                    items = hit
                    onLoaded(hit)
                    return
                }
                items = nil
                error = nil
                do {
                    let loaded = try await load()
                    items = loaded
                    onLoaded(loaded)
                } catch is CancellationError {
                } catch {
                    self.error = error.localizedDescription
                }
            }
        }
    }

    private func cached() -> [TitleRef]? {
        if let listing { return app.catalog.cachedListing(kind, listing) }
        return app.catalog.cachedRow(kind, genre: genre)
    }

    private func load() async throws -> [TitleRef] {
        let catalog = app.catalog
        let kind = kind, genre = genre, listing = listing
        if let listing { return try await catalog.listing(kind, listing) }
        return try await catalog.row(kind, genre: genre)
    }
}

/// Where the catalog comes from, at the bottom of a browse page.
struct CatalogCredit: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        WithPerceptionTracking {
            let _ = app.settings.state.providers
            let primary = app.catalog.primaryName
            let lists = app.catalog.listingSource(.trending).flatMap { $0 == primary ? nil : $0 }
            Text("Catalog from \(primary)" + (lists.map { "  ·  Trending and Top rated from \($0)" } ?? ""))
                .font(.caption)
                .foregroundStyle(Palette.muted)
                .padding(.horizontal, Spacing.page)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: Grid of pages

/**
 * Titles as a grid that loads the next page as you near the end. Give it an
 * `.id` of what it lists, so a new list starts from its first page; that page
 * comes from the cache at once when it is there.
 */
struct TitleGrid: View {
    let load: @Sendable (Int) async throws -> Page
    let failed: String
    let empty: String
    var info: (TitleRef) -> PosterInfo
    var onTotal: (Int?) -> Void
    /// A button for the empty page, such as Clear filters.
    var emptyAction: (String, () -> Void)?

    @Environment(AppModel.self) private var app
    @State private var items: [TitleRef]?
    @State private var loaded: Int
    @State private var more: Bool
    @State private var error: String?
    @State private var wanted = 1
    @State private var attempt = 0
    private let firstTotal: Int??

    init(
        cached: (Int) -> Page?,
        load: @escaping @Sendable (Int) async throws -> Page,
        failed: String,
        empty: String,
        info: @escaping (TitleRef) -> PosterInfo = { _ in PosterInfo() },
        onTotal: @escaping (Int?) -> Void = { _ in },
        emptyAction: (String, () -> Void)? = nil
    ) {
        self.load = load
        self.failed = failed
        self.empty = empty
        self.info = info
        self.onTotal = onTotal
        self.emptyAction = emptyAction
        let first = cached(1)
        _items = State(initialValue: first?.items)
        _loaded = State(initialValue: first == nil ? 0 : 1)
        _more = State(initialValue: first.map { $0.more && !$0.items.isEmpty } ?? true)
        firstTotal = first.map { $0.total }
    }

    var body: some View {
        WithPerceptionTracking {
            Group {
                if let list = items {
                    if list.isEmpty {
                        Message("Nothing here yet", body: empty, action: emptyAction?.0, onAction: emptyAction?.1)
                    } else {
                        PosterGrid(items: list, open: app.openTitle, info: info, onAppearLast: {
                            if more && error == nil { wanted = max(wanted, loaded + 1) }
                        }) {
                            if let error {
                                Message("Couldn't load more", body: error, action: "Try again") { attempt += 1 }
                            } else if more {
                                Loading(label: "Loading more…")
                            }
                        }
                    }
                } else if let error {
                    Message(failed, body: error, action: "Try again") { attempt += 1 }
                } else {
                    Loading()
                }
            }
            .onAppear { if let firstTotal { onTotal(firstTotal) } }
            .task(id: "\(wanted)|\(attempt)") { await fill() }
        }
    }

    private func fill() async {
        error = nil
        while loaded < wanted && more {
            let page: Page
            do {
                page = try await load(loaded + 1)
            } catch is CancellationError {
                return
            } catch {
                self.error = error.localizedDescription
                return
            }
            guard !Task.isCancelled else { return }
            if loaded == 0 { onTotal(page.total) }
            var seen = Set((items ?? []).map(\.id))
            items = (items ?? []) + page.items.filter { seen.insert($0.id).inserted }
            more = page.more && !page.items.isEmpty
            loaded += 1
        }
    }
}

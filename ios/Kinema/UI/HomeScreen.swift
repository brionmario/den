import KinemaCore
import KinemaServices
import SwiftUI
import Perception

/// Home: pick something to watch. Ported from HomeScreen in android/.../ui/HomeScreens.kt.
struct HomeScreen: View {
    @Environment(AppModel.self) private var app
    // Genre rows leave out what the Popular rows already show, as on the Shows and Movies tabs.
    @State private var popularShows: Set<String> = []
    @State private var popularMovies: Set<String> = []
    @State private var shown: String?
    @State private var popular: [TitleRef] = []
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var heightClass
    @State private var pageHeight: CGFloat = 0

    /// What the banner shows: the newest in the folder, else what is popular.
    private var featured: [TitleRef] {
        let own = app.folder.titles()
        let pictured = own.filter { !FolderLibrary.isUnmatched($0) }
        if app.folderOnly { return Array((pictured.isEmpty ? own : pictured).prefix(6)) }
        var seen = Set<String>()
        return Array((pictured.prefix(3) + popular).filter { seen.insert("\($0.kind)|\(FolderName.key($0.name))").inserted }.prefix(7))
    }

    var body: some View {
        WithPerceptionTracking {
            let library = app.library.state
            let _ = app.settings.state.providers
            let only = app.folderOnly
            let own = app.folder.titles()
            let ownIds = Set(own.map(\.id))
            let continuing = library.continueWatching().filter { !only || ownIds.contains($0.id) }
            let saved = library.titles.map(\.title).filter { !only || ownIds.contains($0.id) }
            let featured = self.featured
            // Trending and Top rated need a provider that has them (TMDB); without one they are left out.
            let trending = app.catalog.listingSource(.trending) != nil
            let topRated = app.catalog.listingSource(.topRated) != nil
            let categories = app.catalog.categories()
            // Rows from what was watched: titles like the last one, and the genres watched most.
            let watched = library.historyTitles()
            let genreRows = library.genreRows()
            let alreadyPopular: (Kind) -> Set<String> = { $0 == .movie ? popularMovies : popularShows }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: Spacing.section) {
                    if !only && !categories.isEmpty { CategoryChips(categories: categories) }
                    if !featured.isEmpty { FeaturedBanner(items: featured, height: bannerHeight, shown: $shown) }
                    FolderNotice()
                    if only && own.isEmpty { FolderEmpty(what: "videos") }
                    ContinueShelf(items: continuing)
                    if !own.isEmpty {
                        WideShelf(title: "Recently added to your folder", items: Array(own.prefix(20)), open: app.openTitle, info: { resumeInfo(library, $0) }) { WatchlistMenu(title: $0) }
                    }
                    if only {
                        ForEach([Kind.movie, .series], id: \.self) { kind in
                            WithPerceptionTracking {
                                let list = app.folder.titles(kind)
                                if !list.isEmpty {
                                    Shelf(title: kindLabel(kind), items: Array(list.prefix(30)), open: app.openTitle, info: { resumeInfo(library, $0) },
                                          more: { app.tab = kind == .movie ? .movies : .shows }) { WatchlistMenu(title: $0) }
                                }
                            }
                        }
                    }
                    if !saved.isEmpty {
                        Shelf(title: "Watchlist", items: saved, open: app.openTitle, info: { resumeInfo(library, $0) }) { WatchlistMenu(title: $0) }
                    }
                    if !only {
                        if trending {
                            CatalogShelf(title: "Top 10 shows this week", kind: .series, listing: .trending, ranked: true)
                            CatalogShelf(title: "Top 10 movies this week", kind: .movie, listing: .trending, ranked: true)
                        }
                        if let last = watched.first, app.catalog.extrasActive {
                            SimilarShelf(title: last).id("because-\(last.id)")
                        }
                        CatalogShelf(title: trending ? "Popular shows" : "Top 10 shows", kind: .series, ranked: !trending, onLoaded: { popularShows = Set($0.map(\.id)) })
                        if let row = genreRows.first {
                            CatalogShelf(title: row.title, kind: row.kind, genre: row.genre, exclude: alreadyPopular(row.kind)).id("taste-\(row.genre)-\(row.kind)")
                        }
                        CatalogShelf(title: trending ? "Popular movies" : "Top 10 movies", kind: .movie, ranked: !trending, onLoaded: { popularMovies = Set($0.map(\.id)) })
                        if genreRows.count > 1 {
                            let row = genreRows[1]
                            CatalogShelf(title: row.title, kind: row.kind, genre: row.genre, exclude: alreadyPopular(row.kind)).id("taste-\(row.genre)-\(row.kind)")
                        }
                        if topRated {
                            CatalogShelf(title: "Top rated shows", kind: .series, listing: .topRated)
                            CatalogShelf(title: "Top rated movies", kind: .movie, listing: .topRated)
                        }
                        CatalogCredit()
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, 16)
                .background(alignment: .top) { ArtWash(title: featured.first { $0.id == shown } ?? featured.first) }
            }
            .softTopEdge()
            .compatOnGeometryChange({ $0.size.height + $0.safeAreaInsets.top + $0.safeAreaInsets.bottom }) { pageHeight = $0 }
            .refreshable { await app.refreshFolder(now: true) }
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .bareToolbarItem(.compatLeading) { HomeLogo() }
            .task(id: "\(only)|\(app.catalog.primaryName)") {
                guard !only else { return }
                async let shows = try? app.catalog.row(.series)
                async let movies = try? app.catalog.row(.movie)
                let (s, m) = await (shows ?? [], movies ?? [])
                // One of each in turn.
                popular = (0..<4).flatMap { i in [s, m].compactMap { $0.indices.contains(i) ? $0[i] : nil } }
            }
            .task(id: watched.map(\.id)) {
                // Genres of titles played before they were kept: one light request each, once.
                for ref in watched where app.library.state.genres[ref.id] == nil {
                    guard let genres = try? await app.catalog.genresOf(ref) else { continue }
                    app.library.noteGenres(ref.id, genres)
                }
            }
        }
    }
}

/// The logo at the top of Home, in line with the page's content and the gear across from it.
private struct HomeLogo: View {
    var body: some View {
        WithPerceptionTracking {
            DenLogo(width: 54).shadow(color: .black.opacity(0.45), radius: 6).padding(.leading, Spacing.page - 16).fixedSize()
        }
    }
}

private extension HomeScreen {
    /// A tall card on a phone and a wide one on an iPad, with the first row showing under it.
    /// A phone on its side has room only for a low one.
    var bannerHeight: CGFloat { heightClass == .compact ? 230 : max(340, min(pageHeight * (sizeClass == .compact ? 0.52 : 0.56), 640)) }
}

/// Titles like the last one watched, from TMDB. Left out until it has some.
private struct SimilarShelf: View {
    let title: TitleRef
    @Environment(AppModel.self) private var app
    @State private var items: [TitleRef]?

    var body: some View {
        WithPerceptionTracking {
            let library = app.library.state
            let saved = Set(library.titles.map(\.title.id))
            let list = items?.filter { $0.id != title.id && !saved.contains($0.id) } ?? []
            Group {
                if !list.isEmpty {
                    Shelf(title: "Because you watched \(title.name)", items: list, open: app.openTitle, info: { resumeInfo(library, $0) }) { WatchlistMenu(title: $0) }
                }
            }
            .task(id: title.id) {
                items = (try? await app.catalog.similar(title)) ?? []
            }
        }
    }
}

/// Shortcuts into the catalog in a row of glass: every category in a menu, then the first few by name.
private struct CategoryChips: View {
    let categories: [Category]
    @Environment(AppModel.self) private var app

    var body: some View {
        WithPerceptionTracking {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Menu {
                        ForEach(categories, id: \.key) { c in WithPerceptionTracking { Button(c.label) { app.open(.category(c, nil)) } } }
                    } label: {
                        HStack(spacing: 6) { Text("Categories"); Image(systemName: "chevron.down").font(.caption.weight(.bold)) }.modifier(GlassChip())
                    }
                    ForEach(categories.filter { $0 != .all }.prefix(8), id: \.key) { c in
                        Button { app.open(.category(c, nil)) } label: { Text(c.label).modifier(GlassChip()) }.buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, Spacing.page)
            }
            .compatScrollClipDisabled()
        }
    }
}

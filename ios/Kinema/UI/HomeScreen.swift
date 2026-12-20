import KinemaCore
import KinemaServices
import SwiftUI

/// Home: pick something to watch. Ported from HomeScreen in android/.../ui/HomeScreens.kt.
struct HomeScreen: View {
    @Environment(AppModel.self) private var app
    // Genre rows leave out what the Popular rows already show, as on the Shows and Movies tabs.
    @State private var popularShows: Set<String> = []
    @State private var popularMovies: Set<String> = []
    @State private var removing: TitleRef?
    @State private var popular: [TitleRef] = []
    @Environment(\.horizontalSizeClass) private var sizeClass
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
                if !featured.isEmpty {
                    FeaturedBanner(items: featured, height: bannerHeight)
                } else {
                    // The bar is clear over the banner; without one, the rows start under it.
                    Color.clear.frame(height: 80)
                }
                FolderNotice()
                if only && own.isEmpty { FolderEmpty(what: "videos") }
                if !continuing.isEmpty {
                    // A card opens the Resume screen, not the title page.
                    WideShelf(title: "Continue watching", items: continuing, open: { app.open(.resume($0)) }, info: { resumeInfo(library, $0) }) { title in
                        Button(role: .destructive) {
                            removing = title
                        } label: {
                            Label("Remove from Continue watching", systemImage: "xmark.circle")
                        }
                        Button {
                            app.openTitle(title)
                        } label: {
                            Label("Episodes and more", systemImage: "info.circle")
                        }
                    }
                }
                if !own.isEmpty {
                    WideShelf(title: "Recently added to your folder", items: Array(own.prefix(20)), open: app.openTitle, info: { resumeInfo(library, $0) }) { WatchlistMenu(title: $0) }
                }
                if only {
                    ForEach([Kind.movie, .series], id: \.self) { kind in
                        let list = app.folder.titles(kind)
                        if !list.isEmpty {
                            Shelf(title: kindLabel(kind), items: Array(list.prefix(30)), open: app.openTitle, info: { resumeInfo(library, $0) },
                                  more: { app.tab = kind == .movie ? .movies : .shows }) { WatchlistMenu(title: $0) }
                        }
                    }
                }
                if !saved.isEmpty {
                    Shelf(title: "Watchlist", items: saved, open: app.openTitle, info: { resumeInfo(library, $0) }) { WatchlistMenu(title: $0) }
                }
                if !only {
                    if !categories.isEmpty {
                        CategoryRow(categories: categories)
                    }
                    if trending {
                        CatalogShelf(title: "Trending shows", kind: .series, listing: .trending)
                        CatalogShelf(title: "Trending movies", kind: .movie, listing: .trending)
                    }
                    if let last = watched.first, app.catalog.extrasActive {
                        SimilarShelf(title: last).id("because-\(last.id)")
                    }
                    CatalogShelf(title: "Popular shows", kind: .series, onLoaded: { popularShows = Set($0.map(\.id)) })
                    if let row = genreRows.first {
                        CatalogShelf(title: row.title, kind: row.kind, genre: row.genre, exclude: alreadyPopular(row.kind)).id("taste-\(row.genre)-\(row.kind)")
                    }
                    CatalogShelf(title: "Popular movies", kind: .movie, onLoaded: { popularMovies = Set($0.map(\.id)) })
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
            .padding(.bottom, 16)
        }
        .ignoresSafeArea(edges: .top)
        .onGeometryChange(for: CGFloat.self) { $0.size.height + $0.safeAreaInsets.top + $0.safeAreaInsets.bottom } action: { pageHeight = $0 }
        .refreshable { await app.refreshFolder(now: true) }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .clearTopBar()
        .toolbar { HomeLogo() }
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
        .confirmationDialog(
            removing.map { "Remove \($0.name)?" } ?? "",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible,
            presenting: removing
        ) { title in
            Button("Remove", role: .destructive) { app.library.hideFromContinue(title.id) }
            Button("Keep it", role: .cancel) {}
        } message: { _ in
            Text("It leaves Continue watching but keeps its place and watched episodes. Playing it brings it back.")
        }
    }
}

/// The logo at the top of Home, in line with the page's content and the gear across from it.
private struct HomeLogo: ToolbarContent {
    var body: some ToolbarContent {
        if #available(iOS 26, *) {
            ToolbarItem(placement: .topBarLeading) { logo }.sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .topBarLeading) { logo }
        }
    }

    private var logo: some View {
        DenLogo(width: 54).shadow(color: .black.opacity(0.45), radius: 6).padding(.leading, Spacing.page - 16).fixedSize()
    }
}

private extension HomeScreen {
    /// Tall enough to fill the screen's top, with the first row showing under it.
    var bannerHeight: CGFloat { max(360, min(pageHeight * (sizeClass == .compact ? 0.62 : 0.74), 820)) }
}

/// Titles like the last one watched, from TMDB. Left out until it has some.
private struct SimilarShelf: View {
    let title: TitleRef
    @Environment(AppModel.self) private var app
    @State private var items: [TitleRef]?

    var body: some View {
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

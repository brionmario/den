import DenCore
import DenServices
import SwiftUI
import Perception

/**
 * Movies or Shows: the filters, popular, trending and top rated titles, then
 * one row per genre. Once a filter or an order is chosen, the rows give way to
 * a grid of the titles that match, on this tab; Clear brings the rows back.
 * Ported from BrowseScreen in android/.../ui/HomeScreens.kt.
 */
struct BrowseScreen: View {
    let kind: Kind

    @Environment(AppModel.self) private var app
    // Genre rows leave out what the Popular row already shows, so rows don't repeat.
    @State private var popularIds: Set<String> = []
    @State private var filters = Filters()
    @State private var chosenSort: Sort?
    @State private var total: Int?

    var body: some View {
        WithPerceptionTracking {
            let _ = app.settings.state.providers
            let library = app.library.state
            let noun = kind == .movie ? "movies" : "shows"
            let trending = app.catalog.listingSource(.trending) != nil
            let topRated = app.catalog.listingSource(.topRated) != nil
            let filters = self.filters
            let sorts = app.catalog.findSorts(kind, filters)
            let sort = chosenSort.flatMap { sorts.contains($0) ? $0 : nil } ?? sorts.first
            let filtering = !filters.isEmpty || chosenSort != nil
            ScrollView {
                LazyVStack(alignment: .leading, spacing: filtering ? 16 : Spacing.section) {
                    FilterBar(
                        kind: kind, filters: filters, sorts: sorts, sort: sort,
                        onFilters: { self.filters = $0; total = nil },
                        onSort: { chosenSort = $0; total = nil },
                        clearable: filtering,
                        onClear: clear
                    )
                    if filtering {
                        // TMDB's totals for wide searches are rough (20,001 for every movie), so big ones are only "10,000+".
                        let count = total.map { "\(min($0, 10_000).formatted())\($0 > 10_000 ? "+" : "") \(noun)" }
                        let summary = [filters.isEmpty ? nil : filters.summary, chosenSort == nil ? nil : sort?.label, count]
                        Text(summary.compactMap { $0 }.joined(separator: " · "))
                            .font(.subheadline)
                            .foregroundStyle(Palette.muted)
                            .padding(.horizontal, Spacing.page)
                        if let sort {
                            TitleGrid(
                                cached: { app.catalog.cachedFind(kind, filters, sort, $0) },
                                load: { [catalog = app.catalog] in try await catalog.find(kind, filters, sort, $0) },
                                failed: "Couldn't load \(noun)",
                                empty: "No \(noun) match these filters.",
                                info: { resumeInfo(library, $0) },
                                onTotal: { total = $0 },
                                emptyAction: ("Clear filters", clear)
                            )
                            .id("\(filters.key)|\(sort.rawValue)")
                        } else {
                            let why = filters.genre.flatMap { app.catalog.genres(kind).contains($0) ? nil : "There is no \($0.label) genre for \(noun) here." }
                                ?? "These filters aren't available right now."
                            Message("Nothing to show", body: why, action: "Clear filters", onAction: clear)
                        }
                    } else {
                        let own = app.folder.titles(kind)
                        if !own.isEmpty {
                            Shelf(title: "In your folder", items: own, open: app.openTitle, info: { resumeInfo(library, $0) }) { WatchlistMenu(title: $0) }
                        }
                        CatalogShelf(title: "Popular \(noun)", kind: kind, onLoaded: { popularIds = Set($0.map(\.id)) })
                        if trending { CatalogShelf(title: "Trending \(noun)", kind: kind, listing: .trending) }
                        if topRated { CatalogShelf(title: "Top rated \(noun)", kind: kind, listing: .topRated) }
                        ForEach(Genre.rows(kind), id: \.self) { genre in
                            WithPerceptionTracking {
                                CatalogShelf(title: genre.label, kind: kind, genre: genre, exclude: popularIds)
                            }
                        }
                        CatalogCredit()
                    }
                }
                .padding(.vertical, 16)
            }
            .refreshable { await app.refreshFolder(now: true) }
            .navigationTitle(kindLabel(kind))
        }
    }

    private func clear() {
        filters = Filters()
        chosenSort = nil
        total = nil
    }
}

import KinemaCore
import KinemaServices
import SwiftUI
import Perception

/**
 * Movies or shows narrowed by genre, years, rating and language, in an order.
 * A category tile on Home or in Search opens it with that already set (the
 * Movies and Shows tabs filter in place, in BrowseScreen). Year, Rating and Language need TMDB; without
 * it only Genre shows. Ported from android/.../ui/FindScreen.kt.
 */
struct FindScreen: View {
    let filters: Filters
    let kind: Kind?

    @Environment(AppModel.self) private var app
    @State private var current: Filters
    @State private var chosenKind: Kind
    @State private var chosenSort: Sort
    @State private var total: Int?

    init(filters: Filters, kind: Kind?) {
        self.filters = filters
        self.kind = kind
        _current = State(initialValue: filters)
        _chosenKind = State(initialValue: kind ?? .movie)
        _chosenSort = State(initialValue: .popular)
    }

    var body: some View {
        WithPerceptionTracking {
            let _ = app.settings.state.providers
            let library = app.library.state
            let kind = chosenKind
            let filters = current
            let genres = app.catalog.genres(kind)
            let sorts = app.catalog.findSorts(kind, filters)
            let sort = sorts.contains(chosenSort) ? chosenSort : sorts.first
            let noun = kind == .movie ? "movies" : "shows"
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 4) {
                            // TMDB's totals for wide searches are rough (20,001 for every movie), so big ones are only "10,000+".
                            let count = total.map { "\(min($0, 10_000).formatted())\($0 > 10_000 ? "+" : "") \(noun)" }
                            Text([filters.summary, count].compactMap { $0 }.joined(separator: " · "))
                                .font(.subheadline)
                                .foregroundStyle(Palette.muted)
                        }
                        Spacer()
                        ChipPicker(options: [Kind.movie, .series], selection: Binding(get: { chosenKind }, set: { chosenKind = $0; total = nil }), label: kindLabel)
                    }
                    .padding(.horizontal, Spacing.page)

                    FilterBar(kind: kind, filters: filters, sorts: sorts, sort: sort, onFilters: change, onSort: { chosenSort = $0 })

                    if let sort {
                        TitleGrid(
                            cached: { app.catalog.cachedFind(kind, filters, sort, $0) },
                            load: { [catalog = app.catalog] in try await catalog.find(kind, filters, sort, $0) },
                            failed: "Couldn't load \(noun)",
                            empty: "No \(noun) match these filters.",
                            info: { resumeInfo(library, $0) },
                            onTotal: { total = $0 },
                            emptyAction: filters.isEmpty ? nil : ("Clear filters", { change(Filters()) })
                        )
                        .id("\(kind.rawValue)|\(filters.key)|\(sort.rawValue)")
                    } else {
                        let why = filters.genre.flatMap { genres.contains($0) ? nil : "There is no \($0.label) genre for \(noun) here." }
                            ?? "These filters need TMDB. Add a TMDB key on your computer's admin page."
                        Message("Nothing to show", body: why, action: "Clear filters") { change(Filters()) }
                    }
                }
                .padding(.vertical, 12)
            }
            .navigationTitle(kind == .movie ? "Find a movie" : "Find a show")
        }
    }

    private func change(_ f: Filters) {
        current = f
        total = nil
    }
}

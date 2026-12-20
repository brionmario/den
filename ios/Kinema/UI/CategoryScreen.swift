import KinemaCore
import KinemaServices
import SwiftUI
import Perception

/**
 * One category. A genre or region is the Find page with it set; a person's
 * page lists their shows or movies, in an order when the provider has more
 * than one. Ported from CategoryScreen in android/.../ui/Categories.kt.
 */
struct CategoryScreen: View {
    let category: Category
    let kind: Kind?

    var body: some View {
        WithPerceptionTracking {
            if let filters = Filters.of(category) {
                FindScreen(filters: filters, kind: kind)
            } else {
                PersonPage(category: category, firstKind: kind)
            }
        }
    }
}

private struct PersonPage: View {
    let category: Category
    let firstKind: Kind?

    @Environment(AppModel.self) private var app
    @State private var chosenKind: Kind?
    @State private var chosenSort: Sort = .popular

    var body: some View {
        WithPerceptionTracking {
            let _ = app.settings.state.providers
            let library = app.library.state
            let kinds = app.catalog.kinds(category)
            let wanted = chosenKind ?? firstKind
            Group {
                if let k = (wanted.flatMap { kinds.contains($0) ? $0 : nil }) ?? kinds.first {
                    let sorts = app.catalog.sorts(category, k)
                    let sort = sorts.contains(chosenSort) ? chosenSort : (sorts.first ?? .popular)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            if kinds.count > 1 || sorts.count > 1 {
                                HStack(spacing: Spacing.buttons) {
                                    if kinds.count > 1 {
                                        ChipPicker(options: kinds, selection: Binding(get: { k }, set: { chosenKind = $0 }), label: kindLabel)
                                    }
                                    if kinds.count > 1 && sorts.count > 1 {
                                        Rectangle().fill(Palette.outline).frame(width: 1, height: 24)
                                    }
                                    if sorts.count > 1 {
                                        ChipPicker(options: sorts, selection: Binding(get: { sort }, set: { chosenSort = $0 }), label: \.label)
                                    }
                                }
                                .padding(.horizontal, Spacing.page)
                            }
                            TitleGrid(
                                cached: { app.catalog.cachedPage(category, k, sort, $0) },
                                load: { [catalog = app.catalog, category] in try await catalog.browse(category, k, sort, $0) },
                                failed: "Couldn't load \(categoryTitle(category, k).lowercased())",
                                empty: "Try \(k == .movie ? "Shows" : "Movies") or another order.",
                                info: { resumeInfo(library, $0) }
                            )
                            .id("\(k.rawValue)|\(sort.rawValue)")
                        }
                        .padding(.vertical, 12)
                    }
                } else {
                    Message("Nothing to show", body: "\(category.label) needs TMDB. Add a TMDB key on your computer's admin page.")
                }
            }
            .navigationTitle(category.label)
        }
    }
}

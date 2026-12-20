import KinemaCore
import SwiftUI
import Perception

/**
 * The filters in a row: Genre, and with TMDB Year, Rating and Language, then
 * Clear when something is set, and Sort on the right when there is a choice.
 * Each chip opens its choices as a menu; `onFilters` or `onSort` gets the pick.
 * Ported from FilterBar in android/.../ui/FindScreen.kt.
 */
struct FilterBar: View {
    let kind: Kind
    let filters: Filters
    let sorts: [Sort]
    let sort: Sort?
    let onFilters: (Filters) -> Void
    let onSort: (Sort) -> Void
    /// Whether Clear shows; by default when a filter is set.
    var clearable: Bool?
    /// What Clear does; by default it drops the filters.
    var onClear: (() -> Void)?

    @Environment(AppModel.self) private var app

    var body: some View {
        WithPerceptionTracking {
            let _ = app.settings.state.providers
            let full = app.catalog.filtersActive
            let genres = app.catalog.genres(kind)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Spacing.buttons) {
                    FacetMenu(label: "Genre", value: filters.genre?.label ?? "Any", set: filters.genre != nil) {
                        choice("Any", filters.genre == nil) { onFilters(with { $0.genre = nil }) }
                        ForEach(genres, id: \.self) { g in
                            WithPerceptionTracking {
                                choice(g.label, filters.genre == g) { onFilters(with { $0.genre = g }) }
                            }
                        }
                    }
                    if full {
                        FacetMenu(label: "Year", value: filters.years == .all ? "Any" : filters.years.label, set: filters.years != .all) {
                            ForEach(Years.allCases, id: \.self) { y in
                                WithPerceptionTracking {
                                    choice(y.label, filters.years == y) { onFilters(with { $0.years = y }) }
                                }
                            }
                        }
                        FacetMenu(label: "Rating", value: filters.rating == .all ? "Any" : filters.rating.label, set: filters.rating != .all) {
                            ForEach(MinRating.allCases, id: \.self) { r in
                                WithPerceptionTracking {
                                    choice(r.label, filters.rating == r) { onFilters(with { $0.rating = r }) }
                                }
                            }
                        }
                        FacetMenu(label: "Language", value: filters.origin.label, set: filters.origin != .all) {
                            choice("Any", filters.origin == .all) { onFilters(with { $0.origin = .all }) }
                            Section("Language") {
                                ForEach(Origin.languages, id: \.self) { o in
                                    WithPerceptionTracking {
                                        choice(o.label, filters.origin == o) { onFilters(with { $0.origin = o }) }
                                    }
                                }
                            }
                            Section("Made in") {
                                ForEach(Origin.countries, id: \.self) { o in
                                    WithPerceptionTracking {
                                        choice(o.label, filters.origin == o) { onFilters(with { $0.origin = o }) }
                                    }
                                }
                            }
                        }
                    }
                    if clearable ?? !filters.isEmpty {
                        Button("Clear") { if let onClear { onClear() } else { onFilters(Filters()) } }
                            .buttonStyle(ChipStyle(selected: false))
                    }
                    Spacer(minLength: 0)
                    if let sort, sorts.count > 1 {
                        FacetMenu(label: "Sort", value: sort.label, set: false) {
                            ForEach(sorts, id: \.self) { o in
                                WithPerceptionTracking {
                                    choice(o.label, o == sort) { onSort(o) }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, Spacing.page)
                .padding(.vertical, 2)
            }
        }
    }

    private func with(_ change: (inout Filters) -> Void) -> Filters {
        var f = filters
        change(&f)
        return f
    }

    @ViewBuilder private func choice(_ label: String, _ selected: Bool, _ pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            if selected { Label(label, systemImage: "checkmark") } else { Text(label) }
        }
    }
}

/// A filter and its value as a chip ("Year 2010s"), filled when set, opening its choices.
private struct FacetMenu<Choices: View>: View {
    let label: String
    let value: String
    let set: Bool
    @ViewBuilder let choices: () -> Choices

    var body: some View {
        WithPerceptionTracking {
            Menu {
                choices()
            } label: {
                HStack(spacing: 6) {
                    Text(label).opacity(0.7)
                    Text(value)
                    Image(systemName: "chevron.down").font(.caption2.weight(.semibold)).opacity(0.7)
                }
            }
            .buttonStyle(ChipStyle(selected: set))
        }
    }
}

/// A rounded chip, filled with the accent when selected.
private struct ChipGround: ViewModifier {
    let selected: Bool
    func body(content: Content) -> some View {
        WithPerceptionTracking {
            if selected { content.background(Palette.accent, in: Capsule()) } else { content.glass(Capsule()) }
        }
    }
}

struct ChipStyle: ButtonStyle {
    let selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.medium))
            .foregroundStyle(selected ? Palette.onAccent : Palette.text)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .modifier(ChipGround(selected: selected))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Capsule())
    }
}

/// A row of chips where one is chosen: Movies or Shows, All or History.
struct ChipPicker<Value: Hashable>: View {
    let options: [Value]
    @Binding var selection: Value
    let label: (Value) -> String

    var body: some View {
        WithPerceptionTracking {
            HStack(spacing: Spacing.buttons) {
                ForEach(options, id: \.self) { option in
                    WithPerceptionTracking {
                        Button(label(option)) { selection = option }
                            .buttonStyle(ChipStyle(selected: option == selection))
                    }
                }
            }
        }
    }
}

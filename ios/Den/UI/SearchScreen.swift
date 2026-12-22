import DenCore
import DenServices
import SwiftUI
import Perception

/**
 * Search as you type: suggestions (recent searches, categories, people, best
 * titles) and the results under the field. Before typing, recent searches and
 * the categories to browse. Ported from android/.../ui/SearchScreen.kt; the
 * iPad keyboard (with dictation) stands in for the TV's own keys and microphone.
 */
struct SearchScreen: View {
    @Environment(AppModel.self) private var app
    @State private var query = ""
    @State private var results: Catalog.SearchResults?
    @State private var people: [Category] = []
    @State private var error: String?
    @State private var busy = false
    @State private var filter: Kind?
    @State private var suggested: [TitleRef] = []
    /// TMDB found something for an open private account.
    @State private var more = false

    private var text: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var searching: Bool { text.count >= 2 }

    var body: some View {
        WithPerceptionTracking {
            let _ = app.settings.state.providers
            let recent = app.recentSearches.state
            // "All genres" is a tile, not something to search for.
            let categories = app.catalog.categories().filter { $0 != .all }
            let kinds = categories.map { ($0, app.catalog.kinds($0)) }
            let merged = results.map { mergeResults($0.movies, $0.series, query: text) }
            let list = suggestions(text, recent: recent, kinds: kinds, titles: merged ?? [], people: people)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if !searching {
                        if !recent.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("Recent searches").font(.headline).foregroundStyle(Palette.text)
                                    Spacer()
                                    Button("Clear recent searches") { app.recentSearches.clear() }.font(.subheadline)
                                }
                                FlowChips(items: list, label: suggestionLabel, pick: pick)
                            }
                            .padding(.horizontal, Spacing.page)
                        }
                        CategoryRow(categories: categories)
                        if !suggested.isEmpty { TitleRows(title: "Popular right now", items: suggested) }
                    } else {
                        if !list.isEmpty {
                            FlowChips(items: list, label: suggestionLabel, pick: pick)
                                .padding(.horizontal, Spacing.page)
                        }
                        ChipPicker(options: [Kind?.none, .movie, .series], selection: $filter) { $0.map(kindLabel) ?? "All" }
                            .padding(.horizontal, Spacing.page)
                        MoreFromTmdb(text: text, known: merged ?? [], found: $more) { keep() }
                        let shown = merged?.filter { filter == nil || $0.kind == filter }
                        if let shown {
                            if shown.isEmpty && (merged ?? []).isEmpty {
                                if !more {
                                Message("No titles match \"\(text)\"", body: "Check the spelling, or try a category or a person.")
                                }
                            } else if shown.isEmpty {
                                Message("No \(filter == .movie ? "movies" : "shows") match \"\(text)\"", body: "Try All.")
                            } else {
                                PosterGrid(items: shown, open: { keep(); app.openTitle($0) }, info: { PosterInfo(caption: resultCaption($0)) })
                                    .id("\(text)|\(filter?.rawValue ?? "all")")
                            }
                        } else if let error {
                            Message("Search failed", body: error)
                        } else {
                            Loading(label: busy ? "Searching…" : "")
                        }
                    }
                }
                .padding(.vertical, 12)
            }
            .compatDismissKeyboardOnScroll()
            .navigationTitle("Search")
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Title, category or person")
            .onSubmit(of: .search) { keep() }
            .task(id: app.catalog.primaryName) {
                async let shows = try? app.catalog.row(.series)
                async let movies = try? app.catalog.row(.movie)
                let (s, m) = await (shows ?? [], movies ?? [])
                // One of each in turn.
                suggested = (0..<10).flatMap { i in [s, m].compactMap { $0.indices.contains(i) ? $0[i] : nil } }
            }
            .task(id: "\(text)|\(app.settings.state.providers.map(\.rawValue))") { await search(text) }
        }
    }

    private func search(_ text: String) async {
        guard text.count >= 2 else {
            results = nil
            people = []
            error = nil
            return
        }
        let catalog = app.catalog
        if let hit = catalog.cachedSearch(text) {
            results = hit
            error = nil
        } else {
            // How long typing must pause before a search goes out.
            try? await sleep(seconds: 0.35)
            guard !Task.isCancelled else { return }
        }
        async let found: [Category] = (try? await catalog.people(text)) ?? []
        if catalog.cachedSearch(text) == nil {
            busy = true
            defer { busy = false }
            do {
                let r = try await catalog.search(text)
                guard !Task.isCancelled else { return }
                results = r
                error = nil
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                results = nil
                self.error = error.localizedDescription
            }
        }
        // People only add suggestions; a failure there is quiet.
        let p = await found
        guard !Task.isCancelled else { return }
        people = p
    }

    /// A search that led somewhere is kept, so it is one tap next time.
    private func keep() {
        if searching { app.recentSearches.add(text) }
    }

    private func pick(_ s: Suggestion) {
        switch s {
        case .recent(let t): query = t
        case .ofCategory(let c, let kind): keep(); app.open(.category(c, kind))
        case .person(let p): keep(); app.open(.category(p, nil))
        case .title(let ref): keep(); app.openTitle(ref)
        }
    }

    private func suggestionLabel(_ s: Suggestion) -> (icon: String, text: String, kind: String?) {
        switch s {
        case .recent(let t): ("clock.arrow.circlepath", t, nil)
        case .ofCategory(let c, let kind): ("tag", categoryTitle(c, kind), "Category")
        case .person(let p): ("person", p.label, "Person")
        // The year tells apart titles of the same name (three Dunes).
        case .title(let ref): (ref.kind == .movie ? "film" : "tv", ref.name, [ref.year.map { String($0.prefix(4)) }, ref.kind == .movie ? "Movie" : "Show"].compactMap { $0 }.joined(separator: " · "))
        }
    }

    /// "2018 · Show · TMDB 7.2". With a score there is room for only one kind, so a movie is "2006 · IMDb 7.5".
    private func resultCaption(_ t: TitleRef) -> String {
        let kind: String? = t.kind == .series ? "Show" : (t.score == nil ? "Movie" : nil)
        return [t.year.map { String($0.prefix(4)) }, kind, t.score?.label].compactMap { $0 }.joined(separator: " · ")
    }
}

/// Every category, in a row that scrolls.
struct CategoryRow: View {
    let categories: [Category]
    @Environment(AppModel.self) private var app

    var body: some View {
        WithPerceptionTracking {
            VStack(alignment: .leading, spacing: 10) {
                ShelfTitle("Browse by category")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(categories, id: \.key) { c in
                            WithPerceptionTracking {
                                Button { app.open(.category(c, nil)) } label: { Text(c.label).modifier(GlassChip()) }.buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.horizontal, Spacing.page)
                }
                .compatScrollClipDisabled()
            }
        }
    }
}

/// What TMDB finds beyond the results and the folder, for a private account that may have it, while it is open.
struct MoreFromTmdb: View {
    let text: String
    let known: [TitleRef]
    @Binding var found: Bool
    let opened: () -> Void
    @Environment(AppModel.self) private var app
    @State private var items: [TitleRef] = []
    @State private var failed = false
    @State private var tries = 0

    var body: some View {
        WithPerceptionTracking {
            let adult = app.account.state.adult
            let ids = Set(known.map(\.id))
            let extra = adult ? items.filter { !ids.contains($0.id) && !app.folder.has($0) } : []
            VStack(alignment: .leading, spacing: 10) {
                if !extra.isEmpty {
                    TitleRows(title: "More from TMDB", items: extra, opened: opened)
                    Text("This product uses the TMDB API but is not endorsed or certified by TMDB.")
                        .font(.caption).foregroundStyle(Palette.muted).padding(.horizontal, Spacing.page)
                } else if adult, failed {
                    HStack {
                        Text("TMDB couldn't be searched.").foregroundStyle(Palette.muted)
                        Button("Try again") { tries += 1 }
                    }
                    .font(.subheadline).padding(.horizontal, Spacing.page)
                }
            }
            .task(id: "\(text)|\(adult)|\(tries)") { await search(adult) }
            .task(id: extra.isEmpty) { found = !extra.isEmpty }
        }
    }

    private func search(_ adult: Bool) async {
        failed = false
        guard adult, text.count >= 2 else { items = []; return }
        try? await sleep(seconds: 0.35)
        guard !Task.isCancelled else { return }
        do {
            let hits = try await app.catalog.searchOpen(text)
            if !Task.isCancelled { items = hits }
        } catch {
            guard !Task.isCancelled else { return }
            items = []
            failed = true
        }
    }
}

/// Suggestions as chips that wrap onto more lines.
private struct FlowChips: View {
    let items: [Suggestion]
    let label: (Suggestion) -> (icon: String, text: String, kind: String?)
    let pick: (Suggestion) -> Void

    var body: some View {
        WithPerceptionTracking {
            FlowWrap(spacing: 8) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, s in
                    WithPerceptionTracking {
                        let l = label(s)
                        Button { pick(s) } label: {
                            HStack(spacing: 6) {
                                Image(systemName: l.icon).font(.caption)
                                Text(l.text).lineLimit(1)
                                if let kind = l.kind {
                                    Text(kind).font(.caption).foregroundStyle(Palette.muted)
                                }
                            }
                        }
                        .buttonStyle(ChipStyle(selected: false))
                    }
                }
            }
        }
    }
}

/// Chips that wrap onto more lines; on iPadOS 15, which has no custom layouts, one row that scrolls.
struct FlowWrap<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        WithPerceptionTracking {
            if #available(iOS 16, *) {
                WrapLayout(spacing: spacing) { content }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: spacing) { content }
                }
            }
        }
    }
}

/// Lays children out left to right, starting a new line when one doesn't fit.
@available(iOS 16, *)
struct WrapLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > width { x = 0; y += line + spacing; line = 0 }
            x += s.width + spacing
            line = max(line, s.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: min(widest, width), height: y + line)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, line: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX { x = bounds.minX; y += line + spacing; line = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            line = max(line, s.height)
        }
    }
}

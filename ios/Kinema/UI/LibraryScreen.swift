import KinemaCore
import KinemaServices
import SwiftUI
import Perception

private enum LibraryView: String, CaseIterable {
    case all = "All", movies = "Movies", shows = "Shows", history = "History"
    var kind: Kind? {
        switch self {
        case .movies: .movie
        case .shows: .series
        default: nil
        }
    }
}

/**
 * Watchlist: titles the user saved, with where each one stands, and the watch
 * history. Ported from LibraryScreen in android/.../ui/HomeScreens.kt.
 */
struct LibraryScreen: View {
    /// Opens on the history instead of the saved titles.
    var history = false
    @Environment(AppModel.self) private var app
    @State private var view: LibraryView?
    @State private var confirmClear = false
    // Show details give the next episode and its release date; usually cached.
    @State private var details: [String: TitleDetail] = [:]
    @State private var now = Int(Date().timeIntervalSince1970 * 1000)

    var body: some View {
        WithPerceptionTracking {
            let library = app.library.state
            let saved = library.titles.map(\.title)
            Group {
                if saved.isEmpty && library.history.isEmpty {
                    Message(
                        "Your watchlist is empty",
                        body: "Open a title and tap Watchlist to keep it here. What you watch is listed here too.",
                        action: "Browse titles"
                    ) { app.tab = .home }
                    .frame(maxHeight: .infinity)
                } else {
                    let current = view ?? (history || saved.isEmpty ? .history : .all)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            ScrollView(.horizontal, showsIndicators: false) {
                                ChipPicker(options: LibraryView.allCases, selection: Binding(get: { current }, set: { view = $0 })) { v in
                                    v == .history ? v.rawValue : "\(v.rawValue) · \(saved.filter { v.kind == nil || $0.kind == v.kind }.count)"
                                }
                                .padding(.horizontal, Spacing.page)
                            }
                            if current == .history {
                                HistoryList(library: library, now: now) { confirmClear = true }
                            } else {
                                let shown = saved.filter { current.kind == nil || $0.kind == current.kind }
                                if shown.isEmpty {
                                    Text(current == .movies ? "No movies in your watchlist yet." : current == .shows ? "No shows in your watchlist yet." : "Your watchlist is empty. Open a title and tap Watchlist to keep it here.")
                                        .foregroundStyle(Palette.muted)
                                        .padding(.horizontal, Spacing.page)
                                } else {
                                    WatchlistGrid(items: shown, info: { watchlistInfo(library, $0, details[$0.id], now) })
                                }
                            }
                        }
                        .padding(.vertical, 12)
                    }
                }
            }
            .navigationTitle("Watchlist")
            .onAppear { now = Int(Date().timeIntervalSince1970 * 1000) }
            .task(id: saved.filter { $0.kind == .series }.map(\.id)) {
                for t in saved where t.kind == .series && !FolderLibrary.isUnmatched(t) && details[t.id] == nil {
                    if let d = try? await app.catalog.detail(t) { details[t.id] = d }
                }
            }
            .confirmationDialog("Clear watch history?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Clear history", role: .destructive) { app.library.clearHistory() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The list is emptied. Where you are in each title, and what is marked watched, stay.")
            }
        }
    }
}

/// The saved titles as posters; a long press takes one out.
private struct WatchlistGrid: View {
    let items: [TitleRef]
    let info: (TitleRef) -> PosterInfo
    @Environment(AppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var page: CGFloat = 0

    var body: some View {
        WithPerceptionTracking {
            let (columns, width) = PosterSize.grid(sizeClass, page: page)
            LazyVGrid(columns: columns, alignment: .leading, spacing: 22) {
                ForEach(items, id: \.id) { t in
                    WithPerceptionTracking {
                        PosterButton(title: t, info: info(t), width: width, open: app.openTitle) {
                            Button(role: .destructive) { app.library.toggle(t) } label: {
                                Label("Remove from Watchlist", systemImage: "bookmark.slash")
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, Spacing.page)
            .frame(maxWidth: .infinity, alignment: .leading)
            .compatOnGeometryChange({ $0.size.width }) { page = $0 }
        }
    }
}

/// The watch history under its day headings, newest first, with Clear at the top.
private struct HistoryList: View {
    let library: LibraryData
    let now: Int
    let onClear: () -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        WithPerceptionTracking {
            if library.history.isEmpty {
                Text("Nothing watched yet. Titles you play are listed here with the day and time.")
                    .foregroundStyle(Palette.muted)
                    .padding(.horizontal, Spacing.page)
            } else {
                let days = groupedByDay(library.history, now)
                LazyVStack(alignment: .leading, spacing: 2) {
                    Button("Clear history", action: onClear)
                        .buttonStyle(.bordered)
                        .padding(.bottom, 8)
                    ForEach(days, id: \.day) { group in
                        WithPerceptionTracking {
                            Text(group.day)
                                .font(.headline)
                                .foregroundStyle(Palette.text)
                                .padding(.top, 18)
                                .padding(.bottom, 6)
                            ForEach(group.entries, id: \.key) { item in
                                WithPerceptionTracking {
                                    HistoryRow(entry: item.entry, library: library) { app.openTitle(item.entry.title) }
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: 760, alignment: .leading)
                .padding(.horizontal, Spacing.page)
            }
        }
    }

    private struct Day {
        let day: String
        let entries: [(key: String, entry: HistoryEntry)]
    }

    /// Entries under their day ("Today", "Yesterday", "Monday 7 December"), keeping the order.
    private func groupedByDay(_ history: [HistoryEntry], _ now: Int) -> [Day] {
        var out: [Day] = []
        for e in history {
            let day = historyDay(e.at, now: now)
            let item = (key: "h-\(e.title.id):\(e.season.map(String.init) ?? ""):\(e.episode.map(String.init) ?? "")", entry: e)
            if let last = out.last, last.day == day {
                out[out.count - 1] = Day(day: day, entries: last.entries + [item])
            } else {
                out.append(Day(day: day, entries: [item]))
            }
        }
        return out
    }
}

/// One history line: a small poster, the name and episode, where it stands, and the time.
private struct HistoryRow: View {
    let entry: HistoryEntry
    let library: LibraryData
    let open: () -> Void

    var body: some View {
        WithPerceptionTracking {
            Button(action: open) {
                HStack(spacing: 14) {
                    RemoteImage(url: entry.title.poster.flatMap(URL.init(string:)), points: 60)
                        .frame(width: 40, height: 60)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.title.name).foregroundStyle(Palette.text).lineLimit(1)
                        let line = [episodeLabel(entry.season, entry.episode), library.historyStatus(entry)].compactMap { $0 }.joined(separator: " · ")
                        if !line.isEmpty {
                            Text(line).font(.subheadline).foregroundStyle(Palette.muted)
                        }
                    }
                    Spacer()
                    Text(historyTime(entry.at)).font(.footnote).foregroundStyle(Palette.muted)
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
        }
    }
}

/**
 * Where a saved title stands, for the Watchlist tab: the unfinished episode and
 * time left, else the next episode (marked when it came out in the last two
 * weeks), else Watched or Not started. `detail` is nil until it loads.
 */
func watchlistInfo(_ library: LibraryData, _ title: TitleRef, _ detail: TitleDetail?, _ nowMs: Int) -> PosterInfo {
    let resume = library.resumePoint(title.id)
    let last = library.lastPlayed(title.id)
    if title.kind == .movie {
        if let resume { return PosterInfo(progress: resume.fraction, caption: resume.leftMs.map(timeLeft)) }
        if last?.watched == true { return PosterInfo(caption: "Watched") }
        return PosterInfo(caption: "Not started")
    }
    guard let last else { return PosterInfo(caption: "Not started") }
    let at = detail.flatMap { continuePoint($0, library) }
    if let resume, at == nil || (at?.season == resume.season && at?.episode == resume.episode) {
        let left = resume.leftMs.map(timeLeft)
        return PosterInfo(progress: resume.fraction, caption: [resume.episodeLabel, left].compactMap { $0 }.joined(separator: " · "))
    }
    if let at {
        let released = detail?.episodes.first { $0.season == at.season && $0.episode == at.episode }?.released
        let fresh = releasedRecently(released, nowMs: nowMs)
        return PosterInfo(badge: fresh ? "New episode" : nil, caption: "Next: \(episodeLabel(at.season, at.episode) ?? "")", highlight: fresh)
    }
    return PosterInfo(caption: detail != nil ? "Watched" : last.episodeLabel.map { "Last: \($0)" })
}


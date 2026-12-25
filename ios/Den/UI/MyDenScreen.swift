// My Den: the viewer's own tab. Their folder, what they are in the middle of, their watchlist and history.
import DenCore
import DenServices
import SwiftUI
import Perception

struct MyDenScreen: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        WithPerceptionTracking {
            let library = app.library.state
            let profile = app.profiles.state.current
            let own = Set(app.folder.titles().map(\.id))
            let continuing = library.continueWatching().filter { !app.folderOnly || own.contains($0.id) }
            let saved = library.titles.map(\.title)
            let watched = library.historyTitles(limit: 20)
            let asked = app.requests.asked.map(\.ref).reduce(into: [TitleRef]()) { all, t in if !all.contains(where: { $0.id == t.id }) { all.append(t) } }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Spacing.section) {
                    FolderCard()
                    ContinueShelf(items: continuing)
                    if !saved.isEmpty {
                        Shelf(title: "Watchlist", items: saved, open: app.openTitle, info: { resumeInfo(library, $0) },
                              more: { app.open(.library(history: false)) }) { WatchlistMenu(title: $0) }
                    }
                    if !asked.isEmpty {
                        Shelf(title: "Asked for", items: asked.reversed(), open: app.openTitle) { WatchlistMenu(title: $0) }
                    }
                    if !watched.isEmpty {
                        Shelf(title: "Recently watched", items: watched, open: app.openTitle,
                              more: { app.open(.library(history: true)) }) { WatchlistMenu(title: $0) }
                    }
                    if continuing.isEmpty && saved.isEmpty && watched.isEmpty && asked.isEmpty {
                        Message("Make it yours", body: "Titles you add to your watchlist, and what you watch, are kept here.", action: "Find something") { app.tab = .home }
                    }
                }
                .padding(.vertical, 12)
            }
            .navigationTitle(profile.name == ProfileStore.guest ? "My Den" : "\(profile.name)'s Den")
        }
    }
}

/// The viewer's folder in a line, and the way to connect one.
private struct FolderCard: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        WithPerceptionTracking {
            let count = app.folder.titles().count
            Button { app.openSettings(.folder) } label: {
                HStack(spacing: 14) {
                    Image(systemName: "folder.fill").font(.title3).foregroundStyle(Palette.accent)
                        .frame(width: 44, height: 44).background(Palette.accentWash, in: RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("My folder").font(.headline).foregroundStyle(Palette.text)
                        Text(line(count)).font(.subheadline).foregroundStyle(Palette.muted).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.muted)
                }
                .padding(14)
                .contentShape(RoundedRectangle(cornerRadius: 22))
                .glass(RoundedRectangle(cornerRadius: 22))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, Spacing.page)
        }
    }

    private func line(_ count: Int) -> String {
        guard app.folder.connected else { return "Play videos from your own computer" }
        let name = app.folder.state.address?.name ?? "your computer"
        if case .failed = app.folderStatus { return "Can't reach \(name)" }
        return "\(count) \(count == 1 ? "title" : "titles") on \(name)"
    }
}

// Movies, Shows and Search when only the viewer's folder is shown.
import DenCore
import DenServices
import SwiftUI
import Perception

/// The folder's movies or shows, as a grid.
struct FolderGrid: View {
    let kind: Kind
    @Environment(AppModel.self) private var app

    var body: some View {
        WithPerceptionTracking {
            let items = app.folder.titles(kind)
            let library = app.library.state
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    FolderNotice()
                    if items.isEmpty {
                        FolderEmpty(what: kind == .movie ? "movies" : "shows")
                    } else {
                        PosterGrid(items: items, open: app.openTitle, info: { resumeInfo(library, $0) })
                    }
                }
                .padding(.vertical, 16)
            }
            .refreshable { await app.refreshFolder(now: true) }
            .navigationTitle(kindLabel(kind))
        }
    }
}

/// Search in the folder, as you type; under it, titles that aren't there, to ask for.
struct FolderSearch: View {
    @Environment(AppModel.self) private var app
    @State private var query = ""
    @State private var others: [TitleRef] = []
    @State private var busy = false

    private var text: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        WithPerceptionTracking {
            let wanted = FolderName.key(query)
            let found = app.folder.titles().filter { wanted.isEmpty || FolderName.key($0.name).contains(wanted) }
            let missing = text.count < 2 ? [] : others.filter { !app.folder.has($0) }
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if !found.isEmpty {
                        TitleRows(title: wanted.isEmpty ? "In your folder" : "Found in your folder", items: found)
                    } else if wanted.isEmpty {
                        FolderEmpty(what: "videos")
                    } else if missing.isEmpty {
                        if busy { Loading(label: "Searching…") } else {
                            Message("Nothing matches \"\(query)\"", body: "Check the spelling, or try fewer words.")
                        }
                    }
                    if !missing.isEmpty { TitleRows(title: "Not in your folder", items: missing) }
                }
                .padding(.vertical, 12)
            }
            .compatDismissKeyboardOnScroll()
            .navigationTitle("Search")
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Movies and shows")
            .task(id: text) { await search(text) }
        }
    }

    /// The catalog's titles. With no internet, the folder's own still show.
    private func search(_ text: String) async {
        guard text.count >= 2 else {
            others = []
            busy = false
            return
        }
        busy = true
        if app.catalog.cachedSearch(text) == nil {
            try? await sleep(seconds: 0.35)
            guard !Task.isCancelled else { return }
        }
        let hits = try? await app.catalog.search(text)
        guard !Task.isCancelled else { return }
        others = hits.map { Array(mergeResults($0.movies, $0.series, query: text).prefix(40)) } ?? []
        busy = false
    }
}

struct FolderEmpty: View {
    let what: String
    @Environment(AppModel.self) private var app

    var body: some View {
        WithPerceptionTracking {
            if app.folderStatus == .loading {
                Loading(label: "Reading your folder…")
            } else if app.folderStatus == .idle {
                Message("No \(what) in your folder yet", body: "Add some on your computer, then pull down here to look again.", action: "Look again") {
                    Task { await app.refreshFolder(now: true) }
                }
            }
        }
    }
}

/// Says when the computer can't be reached. Nothing while all is well.
struct FolderNotice: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        WithPerceptionTracking {
            if case .failed(let message) = app.folderStatus {
                HStack(spacing: 14) {
                    Image(systemName: "wifi.exclamationmark").foregroundStyle(Palette.error)
                    Text(message).font(.footnote).foregroundStyle(Palette.text)
                    Spacer(minLength: 0)
                    Button("Try again") { Task { await app.refreshFolder(now: true) } }.buttonStyle(.bordered)
                }
                .padding(14)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 14))
                .padding(.horizontal, Spacing.page)
            }
        }
    }
}

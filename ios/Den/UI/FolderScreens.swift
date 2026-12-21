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

/// Search in the folder: names only, as you type.
struct FolderSearch: View {
    @Environment(AppModel.self) private var app
    @State private var query = ""

    var body: some View {
        WithPerceptionTracking {
            let wanted = FolderName.key(query)
            let found = app.folder.titles().filter { wanted.isEmpty || FolderName.key($0.name).contains(wanted) }
            ScrollView {
                Group {
                    if found.isEmpty && !wanted.isEmpty {
                        Message("Nothing in your folder matches \"\(query)\"", body: "To search online titles too, choose an online account under Play from on your computer's admin page.")
                    } else if found.isEmpty {
                        FolderEmpty(what: "videos")
                    } else {
                        TitleRows(title: wanted.isEmpty ? "In your folder" : "Found in your folder", items: found)
                    }
                }
                .padding(.vertical, 12)
            }
            .compatDismissKeyboardOnScroll()
            .navigationTitle("Search")
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Movies and shows in your folder")
        }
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

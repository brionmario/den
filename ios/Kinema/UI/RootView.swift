import KinemaCore
import KinemaServices
import SwiftUI

/// The tabs: along the bottom on iPhone; on iPad along the top, or as a sidebar from the button
/// beside them. Each has its own stack of pages; Settings as a sheet from the gear on each tab's first page; the player over everything.
struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var app = app
        TabView(selection: $app.tab) {
            ForEach(AppTab.allCases.filter { $0 != .search }) { tab in
                Tab(tab.rawValue, systemImage: tab.icon, value: tab) { stack(tab) }
            }
            Tab(value: AppTab.search, role: .search) { stack(.search) }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tint(Palette.accent)
        .task(id: scenePhase) { if scenePhase == .active { await app.refreshFolder() } }
        .sheet(isPresented: $app.settingsOpen) {
            SettingsSheet()
                .presentationSizing(.page)
                .presentationBackground(Palette.background)
        }
        .fullScreenCover(item: $app.playing, onDismiss: { app.playerGone() }) { request in
            PlayerScreen(request: request)
        }
    }

    private func stack(_ tab: AppTab) -> some View {
        NavigationStack(path: Binding(get: { app.paths[tab] ?? [] }, set: { app.paths[tab] = $0 })) {
            page(tab)
                .toolbar { SettingsGear(needsSetup: needsSetup) { app.openSettings() } }
                .navigationDestination(for: Route.self, destination: destination)
                .background(Palette.background.ignoresSafeArea())
        }
    }

    /// No folder and no debrid account, or its last check failed: Filora can't play yet, and the gear says so.
    private var needsSetup: Bool {
        let _ = app.secrets.revision
        if app.folder.connected { return false }
        let secret = app.settings.state.debrid.secret
        if !app.secrets.has(secret) { return true }
        if case .failed = app.accountChecks[secret] { return true }
        return false
    }

    @ViewBuilder private func page(_ tab: AppTab) -> some View {
        switch tab {
        case .home: HomeScreen()
        case .movies: if app.folderOnly { FolderGrid(kind: .movie) } else { BrowseScreen(kind: .movie) }
        case .shows: if app.folderOnly { FolderGrid(kind: .series) } else { BrowseScreen(kind: .series) }
        case .watchlist: LibraryScreen()
        case .search: if app.folderOnly { FolderSearch() } else { SearchScreen() }
        }
    }

    @ViewBuilder private func destination(_ route: Route) -> some View {
        Group {
            switch route {
            case .title(let ref): DetailScreen(ref: ref)
            case .resume(let ref): ResumeScreen(ref: ref)
            case .sources(let target, let autoPlay, let fromStart, let choose): SourcesScreen(target: target, autoPlay: autoPlay, fromStart: fromStart, choose: choose)
            case .category(let category, let kind): CategoryScreen(category: category, kind: kind)
            }
        }
        .background(Palette.background.ignoresSafeArea())
        // A page that takes another's place in the stack, as the next episode's sources do,
        // starts afresh instead of carrying on with what the page before it had loaded.
        .id(route)
    }
}

/// The gear on each tab's first page. The bar would put it in the screen's corner;
/// it sits in from the edge instead, in line with the page's content. A dot on it
/// says there is nothing to play from yet.
private struct SettingsGear: ToolbarContent {
    let needsSetup: Bool
    let open: () -> Void
    private let inset = Spacing.page - 12

    var body: some ToolbarContent {
        if #available(iOS 26, *) {
            ToolbarItem(placement: .topBarTrailing) {
                gear.buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.large).padding(.trailing, inset)
            }
            .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .topBarTrailing) { gear.padding(.trailing, inset) }
        }
    }

    private var gear: some View {
        Button(action: open) { Image(systemName: "gearshape") }
            .accessibilityLabel(needsSetup ? "Settings, nothing to play from yet" : "Settings")
            .overlay(alignment: .topTrailing) {
                if needsSetup {
                    Circle()
                        .fill(Palette.accent)
                        .frame(width: 10, height: 10)
                        .overlay(Circle().stroke(Palette.background, lineWidth: 2))
                        // On the round button's rim, not in the corner of its square frame.
                        .offset(x: -8, y: 6)
                        .allowsHitTesting(false)
                }
            }
    }
}

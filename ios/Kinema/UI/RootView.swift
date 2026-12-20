import KinemaCore
import KinemaServices
import SwiftUI

/// The tabs: along the bottom on iPhone; on iPad along the top, or as a sidebar from the button
/// beside them. Each has its own stack of pages; profiles and Settings behind the picture on each tab's first page; the player over everything.
struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var app = app
        ZStack {
            tabs($app.tab)
                // Another profile starts every page afresh.
                .id(app.profiles.state.currentId)
                .accessibilityHidden(app.choosingProfile)
            if app.choosingProfile { WhoScreen().transition(.opacity) }
        }
        .animation(.easeOut(duration: 0.25), value: app.choosingProfile)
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

    private func tabs(_ selection: Binding<AppTab>) -> some View {
        TabView(selection: selection) {
            ForEach(AppTab.allCases.filter { $0 != .search }) { tab in
                Tab(tab.rawValue, systemImage: tab.icon, value: tab) { stack(tab) }
            }
            Tab(value: AppTab.search, role: .search) { stack(.search) }
        }
        .tabViewStyle(.sidebarAdaptable)
    }

    private func stack(_ tab: AppTab) -> some View {
        NavigationStack(path: Binding(get: { app.paths[tab] ?? [] }, set: { app.paths[tab] = $0 })) {
            page(tab)
                .toolbar { ProfileButton(needsSetup: needsSetup) }
                .navigationDestination(for: Route.self, destination: destination)
                .background(Palette.background.ignoresSafeArea())
        }
    }

    /// No folder and no debrid account, or its last check failed: the app can't play yet, and the profile button says so.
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
        case .myDen: MyDenScreen()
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
            case .library(let history): LibraryScreen(history: history)
            }
        }
        .background(Palette.background.ignoresSafeArea())
        // A page that takes another's place in the stack, as the next episode's sources do,
        // starts afresh instead of carrying on with what the page before it had loaded.
        .id(route)
    }
}

/// The profile menu on each tab's first page: who is watching, and the way to Settings. It sits in
/// from the edge, in line with the page's content. A dot on it says there is nothing to play from yet.
private struct ProfileButton: ToolbarContent {
    let needsSetup: Bool
    @Environment(AppModel.self) private var app

    var body: some ToolbarContent {
        if #available(iOS 26, *) {
            ToolbarItem(placement: .topBarTrailing) { menu }.sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .topBarTrailing) { menu }
        }
    }

    private var menu: some View {
        let profile = app.profiles.state.current
        return Menu { ProfileMenu(needsSetup: needsSetup) } label: {
            AvatarTile(profile: profile, size: 36)
                .overlay(alignment: .topTrailing) {
                    if needsSetup {
                        Circle().fill(Palette.accent).frame(width: 11, height: 11)
                            .overlay(Circle().stroke(Palette.background, lineWidth: 2)).offset(x: 4, y: -4)
                    }
                }
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("\(profile.name), profile and Settings\(needsSetup ? ", nothing to play from yet" : "")")
        .padding(.trailing, Spacing.page - 20)
    }
}

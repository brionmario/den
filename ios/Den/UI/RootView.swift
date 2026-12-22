import DenCore
import DenServices
import SwiftUI
import Perception

/// The tabs: along the bottom on iPhone; on iPad along the top, or as a sidebar from the button
/// beside them. Each has its own stack of pages; profiles and Settings behind the picture on each tab's first page; the player over everything.
struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        WithPerceptionTracking {
            // The bindings below are read by SwiftUI later, outside this tracking; reading them
            // here too redraws the view when they change, which iPadOS 15 needs.
            let _ = (app.tab, app.settingsOpen, app.playing?.id, app.editing?.id)
            // Under Settings, the player, the bell's panel or "Who's watching?" it waits until they have closed.
            let notice = app.playing == nil && !app.settingsOpen && !app.newsUp && !app.choosingProfile && app.editing == nil ? app.notice : nil
            ZStack {
                tabs(Binding(get: { app.tab }, set: { app.tab = $0 }))
                    // Another profile starts every page afresh.
                    .id(app.profiles.state.currentId)
                    .accessibilityHidden(app.choosingProfile || notice != nil)
                if app.choosingProfile { WhoScreen().transition(.opacity) }
                if let notice { NoticeCard(notice: notice).transition(.opacity) }
            }
            .animation(.easeOut(duration: 0.25), value: app.choosingProfile)
            .animation(.easeOut(duration: 0.2), value: notice)
            .tint(Palette.accent)
            .task(id: scenePhase) { if scenePhase == .active { await app.refreshFolder() } }
            .task(id: Following(app, active: scenePhase == .active)) { if scenePhase == .active { await app.followRequests() } }
            .task(id: Telling(app, active: scenePhase == .active)) { if scenePhase == .active { await app.followAccount() } }
            .compatOnChange(of: scenePhase) { if $0 == .background { app.leave() } }
            .sheet(item: Binding(get: { app.editing }, set: { app.editing = $0 })) { p in WithPerceptionTracking { ProfileEditor(profile: p) } }
            .sheet(isPresented: Binding(get: { app.settingsOpen }, set: { app.settingsOpen = $0 })) {
                WithPerceptionTracking {
                    SettingsSheet()
                        .compatPageSized()
                        .compatPresentationBackground(Palette.background)
                }
            }
            .fullScreenCover(item: Binding(get: { app.playing }, set: { app.playing = $0 }), onDismiss: { app.playerGone() }) { request in
                PlayerScreen(request: request)
            }
        }
    }

    @ViewBuilder private func tabs(_ selection: Binding<AppTab>) -> some View {
        if #available(iOS 18, *) {
            TabView(selection: selection) {
                ForEach(AppTab.allCases.filter { $0 != .search }) { tab in
                    Tab(tab.rawValue, systemImage: tab.icon, value: tab) { stack(tab) }
                }
                Tab(value: AppTab.search, role: .search) { stack(.search) }
            }
            .tabViewStyle(.sidebarAdaptable)
        } else {
            // iPadOS 15: the classic tab bar along the bottom, Search last.
            TabView(selection: selection) {
                ForEach(AppTab.allCases) { tab in
                    stack(tab)
                        .tabItem { Label(tab.rawValue, systemImage: tab.icon) }
                        .tag(tab)
                }
            }
        }
    }

    /// Each tab's pages. Its own tracking: the tab view builds it later, outside the body's.
    private func stack(_ tab: AppTab) -> some View {
        WithPerceptionTracking {
            // Read here so a change to the path redraws the stack; the binding is read later.
            let path = app.paths[tab] ?? []
            PathStack(path: Binding(get: { path }, set: { app.paths[tab] = $0 }), destination: destination) {
                page(tab)
                    .bareToolbarItem(.compatTrailing) {
                        HStack(spacing: 4) {
                            if !needsSetup { BellButton() }
                            ProfileButton(needsSetup: needsSetup)
                        }
                    }
                    .background(Palette.background.ignoresSafeArea())
            }
        }
    }

    /// No computer connected: the app can't play yet, and the profile button says so.
    private var needsSetup: Bool { !app.folder.connected }

    @ViewBuilder private func page(_ tab: AppTab) -> some View {
        switch tab {
        case .home: HomeScreen()
        case .movies: BrowseScreen(kind: .movie)
        case .shows: BrowseScreen(kind: .series)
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

/// What the request list is followed for. When it changes, the computer is asked again at once.
private struct Following: Equatable {
    let active: Bool
    let profile: String
    let computer: String?
    let waiting: [String]
    let open: String?
    let quiet: Bool

    @MainActor init(_ app: AppModel, active: Bool) {
        self.active = active
        profile = app.profiles.state.currentId
        computer = app.folder.state.address?.id
        waiting = app.requests.asked.map(\.ref.id)
        open = app.notice?.asked?.id
        quiet = app.notice == nil
    }
}

/// Who shares what they keep with which computer. When it changes, they do so at once.
private struct Telling: Equatable {
    let active: Bool
    let current: String
    let computer: String?

    @MainActor init(_ app: AppModel, active: Bool) {
        self.active = active
        current = app.profiles.state.currentId
        computer = app.folder.connected ? app.folder.state.address?.id : nil
    }
}

/// The profile menu on each tab's first page: who is watching, and the way to Settings. It sits in
/// from the edge, in line with the page's content. A dot on it says there is nothing to play from yet.
private struct ProfileButton: View {
    let needsSetup: Bool
    @Environment(AppModel.self) private var app

    var body: some View {
        WithPerceptionTracking { menu }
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

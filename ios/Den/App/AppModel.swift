#if !CLASSIC
import AetherEngine
#endif
import Foundation
import DenCore
import DenServices
import Perception
import UIKit

/**
 * What the player needs. `url` is the debrid link: memory only, never logged,
 * saved or put in a route. `fallbacks` are the sources to try in turn if this
 * one won't start; `triedBefore` how many were tried before this one, and
 * `failed` the keys of those that wouldn't start.
 */
struct PlayRequest: Identifiable {
    let id = UUID()
    let target: PlayTarget
    let url: URL
    let stream: StreamCandidate
    let fileName: String
    var fromStart = false
    var fallbacks: [StreamCandidate] = []
    var triedBefore = 0
    var failed: Set<String> = []
    /// Set when it plays from the viewer's own folder, with the headers that open the file.
    var folder: FolderFile?
    var headers: [String: String] = [:]
}

/// One source of one torrent: its info hash and file index.
func streamKey(_ s: StreamCandidate) -> String { "\(s.infoHash):\(s.fileIndex.map(String.init) ?? "nil")" }

/// A source the player left: `stream` is its `streamKey`; `failed` when it couldn't play.
struct Switched {
    let target: PlayTarget
    let stream: String
    let failed: Bool
    var failedKeys: Set<String> = []
}

/// Pages a tab can open on top of itself.
enum Route: Hashable {
    case title(TitleRef)
    case resume(TitleRef)
    /// The sources of a film or episode. `autoPlay`: start the best one at once (next-episode countdown).
    /// `choose`: only the list, even when Play is set to start a source by itself.
    case sources(PlayTarget, autoPlay: Bool = false, fromStart: Bool = false, choose: Bool = false)
    case category(Category, Kind?)
    /// The whole watchlist, or the watch history.
    case library(history: Bool)
}

/// The tabs. Search is drawn apart, as the round button at the end of the tab bar;
/// Settings is not a tab but a sheet, from the profile menu on every tab's first page.
enum AppTab: String, CaseIterable, Identifiable {
    case home = "Home", movies = "Movies", shows = "Shows", myDen = "My Den", search = "Search"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .home: "house"
        case .movies: "film"
        case .shows: "tv"
        case .myDen: if #available(iOS 16, *) { "sofa" } else { "heart.text.square" }
        case .search: "magnifyingglass"
        }
    }
}

/// The app's single instances, and what screens hand each other. There is no DI framework.
@MainActor
@Perceptible
final class AppModel {
    let secrets: SecretStore
    let settings: Settings
    let profiles: ProfileStore
    /// The profile's own; another profile brings its own.
    private(set) var library: Library
    let catalog: Catalog
    private(set) var recentSearches: RecentSearches
    let playback: Playback
    let openSubtitles: OpenSubtitles
    /// The viewer's own folder, shared from their computer.
    let folder: FolderLibrary
    let introDb = IntroDb()
    #if !CLASSIC
    /// One engine for the app's lifetime, as AetherEngine asks. The iPadOS 15 app plays with AVPlayer.
    let engine: AetherEngine
    #endif

    var tab: AppTab = .home
    /// Each tab's own stack of pages.
    var paths: [AppTab: [Route]] = [:]
    /// "Who's watching?" is up: when the app opens with more than one profile, and from the profile menu.
    var choosingProfile: Bool
    /// Settings, shown as a sheet over every tab, and the pages open in it.
    var settingsOpen = false
    var settingsPath: [SettingsPage] = []
    /// The video playing, shown full screen over everything.
    var playing: PlayRequest?

    /// The source the player left for the list (Other sources, or after it failed). Read once by that list.
    var switched: Switched?
    /// The audio and subtitle tracks of the episode just left for the next one, by title ID.
    var carriedTracks: (titleId: String, tracks: [Track])?
    /// The playback speed of the episode just left for the next one, by title ID.
    var carriedSpeed: (titleId: String, speed: Float)?


    init() {
        let support = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            .map { $0.appendingPathComponent("Den", isDirectory: true) }
        if let support { try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true) }
        let secrets = SecretStore()
        let settings = Settings(dir: support)
        self.secrets = secrets
        self.settings = settings
        let profiles = ProfileStore(dir: support, theme: settings.state.theme)
        self.profiles = profiles
        choosingProfile = profiles.state.profiles.count > 1
        let own = profiles.folder(profiles.state.currentId)
        Palette.current.colors = profiles.state.current.theme.colors
        library = Library(dir: own)
        let folder = FolderLibrary(dir: support, secrets: secrets, device: UIDevice.current.name, app: "Den")
        folder.setLocator { await FolderFinder.locate($0) }
        self.folder = folder
        catalog = Catalog(settings: settings, tmdb: { folder.via(FolderLibrary.tmdb) })
        recentSearches = RecentSearches(dir: own)
        playback = Playback(settings: settings, folder: folder)
        openSubtitles = OpenSubtitles(
            via: { folder.via(FolderLibrary.openSubtitles) }
        )
        #if !CLASSIC
        do {
            engine = try AetherEngine()
        } catch {
            fatalError("The video engine could not start: \(error)")
        }
        #endif
        // The Keychain is slow to answer the first time; read it off the main thread.
        Task.detached(priority: .utility) {
            secrets.forgetServiceKeys()
            secrets.warm()
        }
        hadTmdb = folder.state.settings.keys.tmdb
        folder.setSettingsListener { [weak self] in await self?.follow($0) }
    }

    // MARK: Navigation

    /// Opens Settings, at `page` when one is given.
    func openSettings(_ page: SettingsPage? = nil) {
        settingsPath = page.map { [$0] } ?? []
        settingsOpen = true
    }

    @PerceptionIgnored private var hadTmdb = false

    /// Takes over what the computer decides for every device, and the keys it has.
    private func follow(_ server: ServerSettings) {
        let now = settings.state
        let debrid = server.service ?? now.debrid
        // TMDB was added: it runs browse and search, and Cinemeta fills in what it lacks.
        let tmdbFirst = server.keys.tmdb && !hadTmdb
        hadTmdb = server.keys.tmdb
        if now.folderOnly != server.folderOnly || now.debrid != debrid || tmdbFirst {
            settings.update {
                var p = $0
                p.folderOnly = server.folderOnly
                p.debrid = debrid
                if tmdbFirst { p.providers = [.tmdb] + p.providers.filter { $0 != .tmdb } }
                return p
            }
        }
        if now.debrid != debrid { playback.onCredentialChanged() }
        catalog.retryTmdb()
    }

    /// The profile's colour theme, applied to the whole app at once.
    var theme: AppTheme {
        get { profiles.state.current.theme }
        set {
            var p = profiles.state.current
            p.theme = newValue
            saveProfile(p)
        }
    }

    // MARK: Profiles

    /// Changes to the profile with its own watchlist, history, searches and theme, and starts it at Home.
    func use(_ id: String) {
        choosingProfile = false
        guard id != profiles.state.currentId, profiles.state.profiles.contains(where: { $0.id == id }) else { return }
        library.flush()
        profiles.select(id)
        let own = profiles.folder(id)
        library = Library(dir: own)
        recentSearches = RecentSearches(dir: own)
        carriedTracks = nil
        carriedSpeed = nil
        switched = nil
        paths = [:]
        tab = .home
        Palette.current.colors = profiles.state.current.theme.colors
    }

    func saveProfile(_ profile: Profile) {
        profiles.save(profile)
        Palette.current.colors = profiles.state.current.theme.colors
    }

    // MARK: The viewer's folder

    enum FolderStatus: Equatable { case idle, loading, failed(String) }
    private(set) var folderStatus: FolderStatus = .idle
    @PerceptionIgnored private var folderRead: Date?

    /// Only the folder is shown: asked for on the computer, while one is connected.
    var folderOnly: Bool { settings.state.folderOnly && folder.connected }

    var debridConnected: Bool { folder.debrid != nil }

    /// Reads the folder again, at most every half minute unless [now].
    func refreshFolder(now: Bool = false) async {
        guard folder.connected, folderStatus != .loading else { return }
        if !now, let folderRead, Date().timeIntervalSince(folderRead) < 30 { return }
        folderStatus = .loading
        do {
            let catalog = self.catalog
            try await folder.refresh { try await catalog.match($0) }
            folderRead = Date()
            folderStatus = .idle
            sayArrived()
        } catch is CancellationError {
            folderStatus = .idle
        } catch ProviderException.credentialRejected {
            folderStatus = .failed("This device needs pairing again. Disconnect, then connect with the new code.")
        } catch {
            folderStatus = .failed("Can't reach \(folder.state.address?.name ?? "your computer"). Check that the folder server is running there and both are on the same network.")
        }
    }

    /// A title's page, with only the folder's episodes when nothing else could play.
    func shaped(_ detail: TitleDetail) -> TitleDetail {
        folderOnly || (!debridConnected && folder.title(detail.ref.id) != nil) ? folder.narrowed(detail) : detail
    }

    func canPlay(_ target: PlayTarget) -> Bool { folder.file(target) != nil || target.title.imdbId != nil }

    func folderRequest(_ target: PlayTarget, fromStart: Bool = false) -> PlayRequest? {
        guard let file = folder.file(target), let link = folder.link(file.id, ext: (file.name as NSString).pathExtension) else { return nil }
        let stream = StreamCandidate(infoHash: "folder:\(file.id)", name: file.name, size: file.size)
        return PlayRequest(target: target, url: link.url, stream: stream, fileName: file.name, fromStart: fromStart, folder: file, headers: link.headers)
    }

    /// Plays from the folder when the file is there, else goes to the online sources.
    func start(_ target: PlayTarget, fromStart: Bool = false) {
        if let request = folderRequest(target, fromStart: fromStart) {
            library.touch(target.title)
            play(request)
        } else if folder.connected, !debridConnected {
            ask(for: target.title)
        } else {
            open(.sources(target, fromStart: fromStart))
        }
    }

    /// What a small popup over the pages says. It closes with a tap.
    struct Notice: Equatable {
        let title: String
        let message: String
        /// Set when there is something new to watch.
        var ready: TitleRef?
    }
    var notice: Notice?
    @PerceptionIgnored private var asking = false

    /// A title that isn't in the folder goes on the computer's request list, and a popup says so.
    private func ask(for title: TitleRef) {
        guard !asking else { return }
        asking = true
        Task {
            defer { asking = false }
            let name = title.year.map { "\(title.name) (\($0.prefix(4)))" } ?? title.name
            do {
                let added = try await folder.request(title)
                let list = "the request list on \(folder.state.address?.name ?? "your computer")"
                notice = Notice(title: "This isn't in your folder yet", message: added ? "We've added \(name) to \(list)." : "\(name) is already on \(list).")
            } catch {
                notice = Notice(title: "This isn't in your folder yet", message: "\(name) couldn't be added to the request list. \(error.localizedDescription)")
            }
        }
    }

    /// Says so when something asked for is in the folder now.
    private func sayArrived() {
        let new = folder.arrived
        guard let first = new.first else { return }
        folder.seenArrived()
        notice = Notice(title: "Ready to watch", message: new.count == 1 ? "\(first.name) is in your folder now." : "\(new.map(\.name).joined(separator: ", ")) are in your folder now.", ready: first)
    }

    /// Straight to the video when it is clear what plays: a film, or where a show was left. Else the title's page.
    func playTitle(_ title: TitleRef, detail: TitleDetail? = nil) {
        if let r = library.state.resumePoint(title.id) {
            start(PlayTarget(title: title, season: r.season, episode: r.episode))
        } else if title.kind == .movie {
            start(PlayTarget(title: title))
        } else if let d = detail.map(shaped), !d.episodes.isEmpty {
            let first = d.episodes.filter { $0.season > 0 }.min { ($0.season, $0.episode) < ($1.season, $1.episode) }
            let at = continuePoint(d, library.state) ?? first.map { Episode(season: $0.season, episode: $0.episode) }
            if let at { start(PlayTarget(title: title, season: at.season, episode: at.episode)) } else { openTitle(title) }
        } else {
            openTitle(title)
        }
    }

    func open(_ route: Route, in tab: AppTab? = nil) {
        paths[tab ?? self.tab, default: []].append(route)
    }

    func openTitle(_ ref: TitleRef) { open(.title(ref)) }

    /// The player's cover is up: from a request until the cover has left the screen.
    @PerceptionIgnored private var playerUp = false
    /// Asked for while the last player was still leaving; shown once it has gone.
    @PerceptionIgnored private var playNext: PlayRequest?

    func play(_ request: PlayRequest) {
        // The next episode can be ready before the last player has left the screen. A cover
        // given a new video on its way out keeps the closed player, so the new one waits.
        guard !playerUp else {
            playNext = request
            return
        }
        playerUp = true
        playing = request
    }

    /// The player's cover has left the screen.
    func playerGone() {
        playerUp = false
        guard let next = playNext else { return }
        playNext = nil
        play(next)
    }

    /// Starts loading a title, so opening it is quick.
    func prefetch(_ ref: TitleRef) {
        guard !FolderLibrary.isUnmatched(ref) else { return }
        guard !catalog.hasDetail(ref) else { return }
        catalog.prefetch(ref) { _ in }
    }
}

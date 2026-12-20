import AetherEngine
import Foundation
import KinemaCore
import KinemaServices
import Observation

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
        case .myDen: "sofa"
        case .search: "magnifyingglass"
        }
    }
}

/// What the last check of a saved key found.
enum AccountCheck: Equatable {
    case checking, ok, failed(String)
}

/// The app's single instances, and what screens hand each other. There is no DI framework.
@MainActor
@Observable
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
    /// One engine for the app's lifetime, as AetherEngine asks.
    let engine: AetherEngine

    var tab: AppTab = .home
    /// Each tab's own stack of pages.
    var paths: [AppTab: [Route]] = [:]
    /// "Who's watching?" is up: when the app opens with more than one profile, and from the profile menu.
    var choosingProfile: Bool
    /// Settings, shown as a sheet over every tab, and the pages open in it.
    var settingsOpen = false
    var settingsPath: [SettingsPage] = []
    /// Each saved key's last check, so the Settings list and the key's own page agree. Nil: not checked yet.
    var accountChecks: [Secret: AccountCheck] = [:]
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
            .map { $0.appendingPathComponent("Kinema", isDirectory: true) }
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
        catalog = Catalog(settings: settings, secrets: secrets)
        recentSearches = RecentSearches(dir: own)
        folder = FolderLibrary(dir: support, secrets: secrets)
        folder.setLocator { await FolderFinder.locate($0) }
        playback = Playback(settings: settings, secrets: secrets)
        openSubtitles = OpenSubtitles(
            apiKey: { secrets.get(.openSubtitlesKey) },
            login: {
                guard let user = secrets.get(.openSubtitlesUser), !user.isEmpty,
                      let password = secrets.get(.openSubtitlesPassword), !password.isEmpty else { return nil }
                return (user, password)
            }
        )
        do {
            engine = try AetherEngine()
        } catch {
            fatalError("The video engine could not start: \(error)")
        }
        // The Keychain is slow to answer the first time; read the keys off the main thread.
        Task.detached(priority: .utility) { secrets.warm() }
    }

    // MARK: Navigation

    /// Opens Settings, at `page` when one is given.
    func openSettings(_ page: SettingsPage? = nil) {
        settingsPath = page.map { [$0] } ?? []
        settingsOpen = true
    }

    /// Checks a saved key with its service and keeps what it found in `accountChecks`.
    func checkAccount(_ secret: Secret) async {
        guard let token = secrets.get(secret), secrets.has(secret) else {
            accountChecks[secret] = nil
            return
        }
        accountChecks[secret] = .checking
        let found: AccountCheck?
        do {
            switch secret {
            case .realDebrid: try await playback.check(.realDebrid)
            case .allDebrid: try await playback.check(.allDebrid)
            case .torBox: try await playback.check(.torBox)
            case .tmdb: try await catalog.checkTmdb()
            case .openSubtitlesKey: try await openSubtitles.checkKey()
            case .openSubtitlesUser, .openSubtitlesPassword, .folderToken: break
            }
            found = .ok
        } catch is CancellationError {
            found = nil
        } catch {
            found = .failed(error.localizedDescription.isEmpty ? "The service didn't accept it." : error.localizedDescription)
        }
        // A key replaced while this one was checked gets its own check.
        if secrets.get(secret) == token { accountChecks[secret] = found }
    }

    /// TMDB was added or removed. Added, it runs browse and search; Cinemeta fills in what it lacks.
    func tmdbChanged() {
        guard secrets.has(.tmdb) else { return }
        settings.update { var p = $0; p.providers = [.tmdb] + p.providers.filter { $0 != .tmdb }; return p }
        folder.retryMissed()
        Task { await refreshFolder(now: true) }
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
    @ObservationIgnored private var folderRead: Date?

    /// Only the folder is shown: asked for in Settings, while one is connected.
    var folderOnly: Bool { settings.state.folderOnly && folder.connected }

    var debridConnected: Bool {
        _ = secrets.revision
        return secrets.has(settings.state.debrid.secret)
    }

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
        } else {
            open(.sources(target, fromStart: fromStart))
        }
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
    @ObservationIgnored private var playerUp = false
    /// Asked for while the last player was still leaving; shown once it has gone.
    @ObservationIgnored private var playNext: PlayRequest?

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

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
    /// All that the profile keeps: the four below. Another profile brings its own.
    @PerceptionIgnored private var shelf: KeptStore
    private(set) var library: Library
    let catalog: Catalog
    private(set) var recentSearches: RecentSearches
    /// What this profile asked for that isn't in the folder yet, and what became ready.
    private(set) var requests: RequestList
    /// What the owner lets this profile keep and show.
    private(set) var account: Account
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
    /// The profile being changed from the profile menu.
    var editing: Profile?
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
        let profiles = ProfileStore(dir: support, accent: settings.state.accent)
        self.profiles = profiles
        choosingProfile = profiles.state.profiles.count > 1
        let own = profiles.folder(profiles.state.currentId)
        Palette.current.colors = profiles.state.current.colors
        let shelf = KeptStore(dir: own)
        self.shelf = shelf
        library = shelf.library
        let folder = FolderLibrary(dir: support, secrets: secrets, device: UIDevice.current.name, app: "Den")
        folder.setLocator { await FolderFinder.locate($0) }
        self.folder = folder
        catalog = Catalog(settings: settings, tmdb: { folder.via(FolderLibrary.tmdb) }, open: { folder.openTmdb() })
        recentSearches = shelf.searches
        let requests = shelf.requests
        self.requests = requests
        account = shelf.account
        let earlier = folder.takeEarlierRequests()
        if !earlier.isEmpty {
            let first = profiles.state.currentId == ProfileStore.firstId ? requests : RequestList(dir: profiles.folder(ProfileStore.firstId))
            first.belong(to: folder.state.address?.id)
            earlier.forEach { first.add($0, by: "") }
        }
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
        limit()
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

    // MARK: Profiles

    /// Changes to the profile with its own watchlist, history, searches and accent colour, and starts it at Home.
    func use(_ id: String) {
        choosingProfile = false
        guard id != profiles.state.currentId, profiles.state.profiles.contains(where: { $0.id == id }) else { return }
        library.flush()
        closeAccount()
        profiles.select(id)
        load()
        startOver()
        Task { await refreshFolder(now: true) }
    }

    /// What the profile in use keeps.
    private func load() {
        shelf = KeptStore(dir: profiles.folder(profiles.state.currentId))
        library = shelf.library
        recentSearches = shelf.searches
        requests = shelf.requests
        account = shelf.account
        limit()
    }

    private func startOver() {
        notice = nil
        carriedTracks = nil
        carriedSpeed = nil
        switched = nil
        paths = [:]
        tab = .home
        Palette.current.colors = profiles.state.current.colors
    }

    func saveProfile(_ profile: Profile) {
        profiles.save(profile)
        Palette.current.colors = profiles.state.current.colors
    }

    // MARK: The account

    /// What was watched is kept and shows, so it can be marked too.
    var keepsHistory: Bool { account.state.rules.history && account.state.showing.history }

    /// Puts what the account may keep and show into effect. True when the folder has to be read again.
    @discardableResult
    private func limit(again: Bool = false) -> Bool {
        let a = account.state
        library.limit(LibraryLimits(keep: a.rules.history, history: a.showing.history, adult: a.adult))
        recentSearches.limit(keep: a.rules.searches, show: a.showing.searches)
        requests.hide(!a.showing.downloads)
        return folder.watch(profiles.state.currentId, token: a.token, downloads: a.showing.downloads, again: again)
    }

    /// Keeps the profiles, and what this one keeps, the same as the computer's, for as long as the task runs.
    func followAccount() async {
        while !Task.isCancelled, folder.connected {
            // The computer isn't answering: asked again soon.
            try? await share()
            // Its time can be up, or what it may see changed.
            if !Task.isCancelled, account.state.open { await lookQuietly() }
            // Something changed here goes soon after. A video keeps its place every few seconds, so it waits longer.
            var waited = 0.0
            repeat {
                try? await sleep(seconds: 2)
                waited += 2
            } while !Task.isCancelled && waited < 30 && !((waited >= 14 || !playerUp) && (shelf.waiting || !profiles.unsent.isEmpty))
        }
    }

    /// The app is leaving the screen: someone may go on with another device.
    func leave() {
        library.flush()
        guard folder.connected, shelf.waiting || !profiles.unsent.isEmpty else { return }
        let task = UIApplication.shared.beginBackgroundTask()
        Task {
            try? await share()
            UIApplication.shared.endBackgroundTask(task)
        }
    }

    /// One round with the computer: the profiles changed here, then what this one keeps, there and back.
    private func share() async throws {
        guard let computer = folder.state.address?.id else { return }
        if profiles.state.computer != computer {
            // Not stopped halfway when the app leaves the screen.
            try await Task { try await meet(computer) }.value
        }
        for one in profiles.unsent {
            let answer = try await folder.send(one)
            profiles.sent(one)
            if let answer { took(answer) }
        }
        let shelf = self.shelf, id = profiles.state.currentId
        shelf.belong(to: computer)
        var more = true
        while more, !Task.isCancelled, shelf === self.shelf {
            let answer = try await folder.share(shelf, as: id, pass: account.state.token)
            guard shelf === self.shelf else { return }
            more = answer.more
            took(answer.everyone)
        }
    }

    @PerceptionIgnored private var meeting = false

    /// This device's own profiles become the computer's, once.
    private func meet(_ computer: String) async throws {
        guard !meeting else { throw CancellationError() }
        meeting = true
        defer { meeting = false }
        library.flush()
        let profiles = self.profiles, own = profiles.state, shelf = self.shelf
        let locked = Set(own.profiles.filter { p in
            (p.id == own.currentId ? account : Account(dir: profiles.folder(p.id))).state.rules.private
        }.map(\.id))
        let joined = try await folder.join(own.profiles, locked: locked) { id in
            id == own.currentId ? shelf : KeptStore(dir: profiles.folder(id))
        }
        // Something was changed meanwhile: once more, from there.
        guard profiles.state == own, shelf === self.shelf, folder.state.address?.id == computer else { throw CancellationError() }
        library.flush()
        profiles.become(joined.ids, aside: joined.aside, of: computer)
        load()
        if profiles.state.currentId != own.currentId { startOver() }
        took(joined.everyone)
    }

    /// The computer's profiles, and what each may do.
    private func took(_ everyone: Everyone) {
        let account = self.account
        for (id, rules) in everyone.accounts where id != profiles.state.currentId && everyone.profiles.contains(where: { $0.id == id }) {
            // The others' too, so a private one shows nothing from the moment it is chosen.
            Account.keep(rules, dir: profiles.folder(id))
        }
        if !profiles.adopt(everyone) {
            // The one in use was removed on another device.
            load()
            startOver()
            choosingProfile = true
            Task { await refreshFolder(now: true) }
        } else if let rules = everyone.accounts[profiles.state.currentId], rules != account.state.rules {
            let before = account.state.rules
            account.follow(rules)
            if limit(again: before.private != rules.private) { Task { await lookQuietly() } }
        }
        let colors = profiles.state.current.colors
        if Palette.current.colors != colors { Palette.current.colors = colors }
    }

    /// The Guest stays, and so do the one in use and a private one.
    func removable(_ id: String) -> Bool {
        id != ProfileStore.firstId && id != profiles.state.currentId && profiles.state.profiles.contains { $0.id == id }
            && !Account(dir: profiles.folder(id)).state.rules.private
    }

    /// Opens the private account of whoever is watching. Gives the problem, or nil.
    func openAccount(_ password: String) async -> String? {
        let account = self.account
        do {
            let token = try await folder.open(profiles.state.currentId, password: password)
            guard account === self.account else { return nil }
            account.unlocked(token)
            if limit() { await lookQuietly() }
            return nil
        } catch ProviderException.network {
            return "Your computer isn't answering."
        } catch {
            return error.localizedDescription
        }
    }

    /// What it showed goes at once, even when the computer doesn't answer.
    func closeAccount() {
        let id = profiles.state.currentId
        guard let token = account.state.token else { return }
        account.locked()
        // A page or popup may be about something that is hidden now.
        paths = [:]
        notice = nil
        let reread = limit()
        Task {
            try? await folder.close(id, token)
            if reread { await lookQuietly() }
        }
    }

    func showInAccount(_ change: (inout Account.Showing) -> Void) {
        account.show(change)
        if limit() { Task { await lookQuietly() } }
    }

    /// What the computer said when the folder was read for an open account.
    private func heard(_ seen: FolderLibrary.Seen?) {
        guard let seen, account.state.open else { return }
        guard seen.open else { return closeAccount() }
        account.allow(adult: seen.adult)
        limit()
    }

    // MARK: The viewer's folder

    enum FolderStatus: Equatable { case idle, loading, failed(String) }
    private(set) var folderStatus: FolderStatus = .idle
    @PerceptionIgnored private var folderRead: Date?
    @PerceptionIgnored private var readAgain = false

    /// Only the folder plays: asked for on the computer, while one is connected.
    var folderOnly: Bool { settings.state.folderOnly && folder.connected }

    var debridConnected: Bool { folder.debrid != nil }

    /// Reads the folder again, at most every half minute unless [now].
    func refreshFolder(now: Bool = false) async {
        // Whoever is watching now is asked for again once the read under way has ended.
        if folderStatus == .loading { readAgain = readAgain || now }
        guard folder.connected, folderStatus != .loading else { return }
        if !now, let folderRead, Date().timeIntervalSince(folderRead) < 30 { return }
        folderStatus = .loading
        defer {
            if readAgain {
                readAgain = false
                Task { await refreshFolder(now: true) }
            }
        }
        do {
            let catalog = self.catalog
            heard(try await folder.refresh { try await catalog.match($0) })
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
            want(target)
        } else {
            open(.sources(target, fromStart: fromStart))
        }
    }

    /// What isn't in the folder is asked for on the computer, as nothing else could play it.
    var asksInstead: Bool { folder.connected && !debridConnected }

    /// A title's page for its list of episodes: with the ones to ask for too.
    func listed(_ detail: TitleDetail) -> TitleDetail { asksInstead ? folder.withMissing(detail) : shaped(detail) }

    /// A movie is asked for at once. Of a show the popup asks how much, unless this episode is on its way.
    private func want(_ target: PlayTarget) {
        guard target.title.kind == .series else { return ask(for: Wanted(target.title)) }
        let part = Part(season: target.season, episode: target.episode)
        if let coming = requests.coming(target.title, part) {
            notice = .following(coming.wanted)
        } else {
            notice = Notice(title: "This isn't in your folder yet", message: "\(part.named(target.title.name)) can be added to the request list. How much do you want?", want: Wanted(target.title, part))
        }
    }

    /// What a small popup over the pages says.
    struct Notice: Equatable {
        let title: String
        let message: String
        /// Set when there is something new to watch.
        var ready: Wanted?
        /// The title on the request list that it follows.
        var asked: Wanted?
        /// An episode that isn't in the folder: it asks how much of the show to get.
        var want: Wanted?

        static func following(_ title: Wanted, failed: Bool = false) -> Notice {
            Notice(title: "On the request list", message: failed ? title.name : "Den is getting \(title.name).", asked: title)
        }
    }
    var notice: Notice?
    /// The bell's panel is on screen. The popup waits until it has gone.
    var newsUp = false
    @PerceptionIgnored private var asking = false

    /// A title that isn't in the folder goes on the computer's request list, and a popup follows it.
    func ask(for wanted: Wanted) {
        guard !asking else { return }
        asking = true
        let list = requests
        let profile = profiles.state.current
        // "Guest" says nothing more than the device's name does.
        let by = profile.name == ProfileStore.guest ? "" : profile.name
        let rules = account.state.rules
        Task {
            defer { asking = false }
            var title = wanted.ref
            let part = wanted.part
            let name = part.named(title.year.map { "\(title.name) (\($0.prefix(4)))" } ?? title.name)
            do {
                // The computer knows whose a title is by IMDb's ID. Without one it couldn't keep it from everyone else's list.
                if title.imdbId == nil, !FolderLibrary.isUnmatched(title) {
                    let own = rules.private || !rules.share || title.adult == true
                    do {
                        if let id = try await catalog.detail(title).ref.imdbId { title.id = id }
                    } catch where !own {}
                    if own, title.imdbId == nil {
                        guard list === requests else { return }
                        notice = Notice(title: "This isn't in your folder yet", message: "\(name) can't be asked for, as it isn't on IMDb.")
                        return
                    }
                }
                let answer = try await folder.request(title, part, profile: by)
                if answer == .here {
                    await lookQuietly()
                    guard list === requests else { return }
                    notice = Notice(title: "Ready to watch", message: "\(part.named(title.name)) is in your folder now.", ready: Wanted(title, part))
                    return
                }
                list.belong(to: folder.state.address?.id)
                let own = folder.state.titles.first { FolderLibrary.same($0.ref, title) }
                list.add(title, part, by: by, had: title.kind == .series ? part.count(in: own) : 0)
                guard list === requests else { return }
                let place = "the request list on \(folder.state.address?.name ?? "your computer")"
                notice = Notice(title: "This isn't in your folder yet", message: answer == .added ? "We've added \(name) to \(place)." : "\(name) is already on \(place).", asked: Wanted(title, part))
            } catch {
                guard list === requests else { return }
                notice = Notice(title: "This isn't in your folder yet", message: "\(name) couldn't be added to the request list. \(error.localizedDescription)")
            }
        }
    }

    /// Follows what was asked for until all of it is here, for as long as the task runs.
    func followRequests() async {
        let list = requests
        list.belong(to: folder.state.address?.id)
        sayArrived()
        guard folder.connected else { return }
        // While a private account isn't open, only what was just asked for.
        while !Task.isCancelled, !list.asked.isEmpty || notice?.asked != nil {
            var pause = 10.0
            do {
                let queue = try await folder.queue()
                guard !Task.isCancelled else { return }
                list.follow(queue)
                sayLost(list.forgetLost())
                offerChoice()
                let read = list.worthALook ? await lookQuietly() : true
                guard !Task.isCancelled else { return }
                // What is ready is said after the video, and needs its request until then.
                if read, !playerUp { list.looked() }
                pause = list.pause(following: notice?.asked != nil)
            } catch ProviderException.credentialRejected {
                // Says that this device needs pairing again.
                await refreshFolder(now: true)
                return
            } catch {
                // The computer isn't answering: asked again soon.
            }
            try? await sleep(seconds: pause)
        }
    }

    /// Reads the folder without saying so on the page. Whether it could.
    private func lookQuietly() async -> Bool {
        let catalog = self.catalog
        do {
            heard(try await folder.refresh { try await catalog.match($0) })
        } catch {
            return false
        }
        folderRead = Date()
        if case .failed = folderStatus { folderStatus = .idle }
        sayArrived()
        return true
    }

    /// The popup may be about something that was taken off the computer's list.
    private func sayLost(_ lost: [Wanted]) {
        guard let title = notice?.asked, lost.contains(where: { $0.key == title.key }) else { return }
        notice = Notice(title: "No longer on the request list", message: "\(title.name) was taken off it. Press Play to ask for it again.")
    }

    /// Says so when something asked for is in the folder now. A video isn't disturbed; it is said after.
    private func sayArrived() {
        guard !playerUp else { return }
        let here = requests.arrive(folder.state.titles)
        guard let first = here.first?.ready else { return }
        for (by, part) in Dictionary(grouping: here, by: \.asked.by) {
            // Its own task: this one may end with the list it follows.
            Task { try? await folder.ready(part.map(\.asked.key), profile: by) }
        }
        let names = here.map(\.ready.name).joined(separator: ", ")
        notice = Notice(title: "Ready to watch", message: "\(names) \(here.count == 1 ? "is" : "are") in your folder now.", ready: first)
    }

    /// Asks which one to get when the computer can't decide, once.
    private func offerChoice() {
        guard let title = requests.choiceToOffer(open: notice?.asked?.key, busy: notice != nil || playerUp) else { return }
        if notice == nil { notice = .following(title) }
    }

    /// Says which one to get. Gives the problem, or nil.
    func choose(_ id: String, _ key: String) async -> String? {
        let list = requests
        do {
            try await folder.choose(id, key)
            list.chosen(id)
            // It can be another title than the one asked for.
            if let title = notice?.asked, title.key == id {
                notice = Notice(title: "On the request list", message: "Den is getting the one you chose.", asked: title)
            }
            return nil
        } catch {
            return error.localizedDescription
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
        guard let next = playNext else {
            sayArrived()
            offerChoice()
            return
        }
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

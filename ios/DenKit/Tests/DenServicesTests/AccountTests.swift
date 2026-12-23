import Foundation
import DenCore
@testable import DenServices
import Testing

@Suite struct AccountTests {
    private let film = TitleRef(id: "tt0113277", kind: .movie, name: "Heat", year: "1995")
    private let secret = TitleRef(id: "tt0087182", kind: .movie, name: "Dune", year: "1984")
    private var grown: TitleRef { var t = TitleRef(id: "tmdb:movie:9", kind: .movie, name: "Nine"); t.adult = true; return t }

    private func scratch() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }

    private func paired(_ server: StubServer, dir: URL? = nil) async throws -> FolderLibrary {
        let folder = FolderLibrary(dir: dir, secrets: SecretStore(backend: MemoryBackend(["folder_token": "t0ken"])))
        server.reply(#"{"app":"den-server","id":"abc","name":"My Mac","token":"t0ken"}"#)
        try await folder.pair(host: server.host, port: 80, code: "123456")
        _ = server.takeRequest()
        return folder
    }

    private func library(_ server: StubServer, _ titles: [TitleRef], open: Bool = true, adult: Bool = false) {
        let items = titles.map { #"{"id":"\#($0.id)","path":"\#($0.name) {imdb-\#($0.id)}.mkv","size":1,"modified":1,"subtitles":[],"match":"\#($0.id)","matchName":"\#($0.name)"}"# }
        server.reply("{\"open\":\(open),\"items\":[\(items.joined(separator: ","))]}")
        server.reply("{\"keys\":{\"tmdb\":true,\"opensubtitles\":false},\"folderOnly\":true\(adult ? ",\"adult\":true" : "")}")
    }

    @Test func showsNothingOfAPrivateProfileUntilItIsOpened() {
        let dir = scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let account = Account(dir: dir)
        #expect(account.state.showing == .all && !account.state.open)
        account.follow(.init(private: true))
        #expect(account.state.showing == .none)
        account.unlocked("pass")
        account.allow(adult: true)
        #expect(account.state.open && account.state.showing == .all && account.state.adult)
        account.show { $0.history = false }
        #expect(!account.state.showing.history && account.state.showing.downloads)
        // The password is asked for again when the app starts; what was chosen holds.
        let again = Account(dir: dir)
        #expect(again.state.rules.private && !again.state.open && !again.state.adult)
        again.unlocked("pass")
        #expect(!again.state.showing.history && again.state.showing.searches)
        account.locked()
        #expect(account.state.showing == .none && !account.state.adult)
        account.follow(.init())
        #expect(account.state.showing == .all)
    }

    @Test func theRulesOfAProfileThatIsNotInUseAreKept() {
        let dir = scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        Account.keep(.init(searches: false, private: true), dir: dir)
        #expect(Account(dir: dir).state.rules == .init(searches: false, private: true))
    }

    @Test func tellsTheComputerOfTheProfilesAndOpensOne() async throws {
        let server = StubServer()
        let folder = try await paired(server)
        let sam = Profile(id: "abc", name: "Sam", avatar: .fox, accent: .ink)
        let rules = #"{"history":true,"share":true,"searches":true,"private":false}"#
        let everyone = #""profiles":[{"id":"main","name":"Guest","avatar":"Bear","theme":"Ink"},{"id":"s1","name":"Sam","avatar":"Fox","theme":"Pine"}],"accounts":{"main":\#(rules),"s1":\#(rules)}"#
        server.reply(#"{"ids":{"main":"main","abc":"s1","hid":"s1"},"accounts":{"main":\#(rules),"abc":\#(rules),"hid":\#(rules)}}"#)
        server.reply("{\(everyone)}")
        server.reply(#"{"cursor":"1","records":[],\#(everyone)}"#)
        let shelf = KeptStore(dir: nil)
        shelf.library.toggle(film)
        let joined = try await folder.join([sam, Profile(id: "hid", name: "Hid", avatar: .cat, accent: .ink)], locked: ["hid"]) { _ in shelf }
        #expect(joined.ids["abc"] == "s1" && joined.aside == ["hid"] && joined.everyone.profiles.last?.avatar == .fox)
        let told = server.takeRequest()
        #expect(told.path == "/api/profiles" && told.body?.contains(#""theme":"Ink""#) == true && told.body?.contains(#""avatar":"Fox""#) == true && told.body?.contains(#""private":true"#) == true)
        #expect(server.takeRequest().path == "/api/profiles/moved")
        let kept = server.takeRequest()
        #expect(kept.path == "/api/sync" && kept.body?.contains(#""profile":"s1""#) == true && kept.body?.contains("list:\(film.id)") == true)
        #expect(!shelf.waiting)
        server.reply(400, #"{"error":"That profile can't be removed."}"#)
        #expect(try await folder.send(.init(id: "s1", profile: nil)) == nil)
        #expect(server.takeRequest().path == "/api/profile/remove")
        server.reply(403, #"{"error":"That password is wrong."}"#)
        await #expect(throws: PlaybackException.self) { try await folder.open("main", password: "no") }
        server.reply(#"{"token":"opened"}"#)
        #expect(try await folder.open("main", password: "yes") == "opened")
    }

    @Test func whatAPasswordOpensGoesWithItAndIsNeverSaved() async throws {
        let dir = scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let server = StubServer()
        let folder = try await paired(server, dir: dir)
        folder.watch("main")
        library(server, [film])
        #expect(try await folder.refresh { _ in nil } == nil)
        let plain = server.takeRequest()
        #expect(plain.headers["X-Den-Open"] == nil)
        _ = server.takeRequest()

        #expect(folder.watch("main", token: "opened"))
        #expect(folder.titles().map(\.id) == [film.id])
        library(server, [film, secret], adult: true)
        #expect(try await folder.refresh { _ in nil } == .init(open: true, adult: true))
        #expect(server.takeRequest().headers["X-Den-Open"] == "opened" && server.takeRequest().headers["X-Den-Open"] == "opened")
        #expect(Set(folder.titles().map(\.id)) == [film.id, secret.id] && folder.openTmdb()?.open == "opened")
        #expect(folder.via(FolderLibrary.tmdb)?.open == nil)
        let saved = try String(contentsOf: dir.appendingPathComponent("folder.json"), encoding: .utf8)
        #expect(saved.contains(film.id) && !saved.contains(secret.id) && !saved.contains("opened"))

        // Closed: gone at once, before the computer answers.
        #expect(folder.watch("main"))
        #expect(folder.titles().map(\.id) == [film.id] && folder.openTmdb() == nil && folder.state.matches[secret.id] == nil)
        // Someone else sees nothing until the computer says what they may.
        folder.watch("other")
        #expect(folder.titles().isEmpty)
        folder.watch("main")
        #expect(folder.titles().map(\.id) == [film.id])
        folder.watch("main", again: true)
        #expect(folder.titles().isEmpty)
    }

    @Test func aPasswordWhoseTimeIsUpSaysSo() async throws {
        let server = StubServer()
        let folder = try await paired(server)
        folder.watch("main", token: "old")
        library(server, [film], open: false)
        #expect(try await folder.refresh { _ in nil } == .init(open: false, adult: false))
    }

    @Test func theLibraryKeepsAndShowsWhatItMay() {
        let library = Library(dir: nil)
        library.toggle(film)
        library.toggle(grown)
        library.record(film, season: nil, episode: nil, positionMs: 60_000, durationMs: 600_000, watched: false)
        #expect(library.state.titles.map(\.title.id) == [film.id])
        library.limit(LibraryLimits(adult: true))
        #expect(library.state.titles.count == 2 && library.progress(film.id) != nil)
        library.limit(LibraryLimits(history: false))
        #expect(library.progress(film.id) == nil && library.state.history.isEmpty && library.state.titles.count == 1)
        library.limit(LibraryLimits(keep: false))
        library.record(film, season: nil, episode: nil, positionMs: 90_000, durationMs: 600_000, watched: false)
        library.touch(film)
        library.limit(LibraryLimits())
        // Kept while it was off, and nothing was added.
        #expect(library.progress(film.id)?.positionMs == 60_000 && library.state.recent.isEmpty)
    }

    @Test func searchesAreKeptAndShownOnlyWhenTheyMay() {
        let searches = RecentSearches(dir: nil)
        searches.add("heat")
        searches.limit(keep: true, show: false)
        searches.add("dune")
        #expect(searches.state.isEmpty)
        searches.limit(keep: false, show: true)
        searches.add("nine")
        #expect(searches.state.isEmpty)
        searches.limit(keep: true, show: true)
        #expect(searches.state == ["dune", "heat"])
    }

    @Test func onlyAnOpenAccountsSearchHasAdultTitles() async throws {
        let page = #"{"results":[{"id":9,"title":"Nine","name":"Nine","adult":true},{"id":10,"title":"Ten","name":"Ten"}]}"#
        let server = StubServer()
        let base = server.url()
        for _ in 0..<3 { server.reply(page) }
        let plain = Tmdb { Via(base: base, token: "token") }
        #expect(try await plain.search(kind: .movie, query: "n").map(\.name) == ["Ten"])
        let settings = Settings(dir: nil)
        let catalog = Catalog(settings: settings, tmdb: { nil }, open: { Via(base: base, token: "token", open: "opened") })
        let found = try await catalog.searchOpen("n")
        #expect(found.map(\.name) == ["Nine", "Nine", "Ten", "Ten"] && found.map(\.adult) == [true, true, nil, nil])
        #expect(server.takeRequest().headers["X-Den-Open"] == nil && server.takeRequest().headers["X-Den-Open"] == "opened")
    }
}

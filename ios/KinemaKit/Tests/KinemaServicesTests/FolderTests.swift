import Foundation
import KinemaCore
@testable import KinemaServices
import Testing

@Suite struct FolderTests {
    @Test func readsAddresses() {
        #expect(FolderAddress.parse(" 192.168.1.20:9000 ")! == ("192.168.1.20", 9000))
        #expect(FolderAddress.parse("http://my-mac.local/")! == ("my-mac.local", 8642))
        #expect(FolderAddress.parse("") == nil)
        #expect(FolderAddress.parse("ftp://host") == nil)
        #expect(FolderAddress.url("fe80::1", 8642)?.absoluteString == "http://[fe80::1]:8642/")
    }

    @Test func subtitleNamesGiveTheLanguage() {
        #expect(FolderSubtitle(id: "a", name: "Film.en.forced.srt", tag: "en.forced").language == "en")
        #expect(FolderSubtitle(id: "a", name: "Film.en.forced.srt", tag: "en.forced").forced)
        #expect(FolderSubtitle(id: "a", name: "Film.srt", tag: "").language == nil)
    }

    private func file(_ id: String, _ path: String, size: Int = 1, modified: Int = 1) -> FolderFile {
        FolderFile(id: id, path: path, size: size, modified: modified)
    }

    private func paired(_ server: StubServer) async throws -> (FolderLibrary, SecretStore) {
        let secrets = SecretStore(backend: MemoryBackend())
        let folder = FolderLibrary(dir: nil, secrets: secrets)
        server.reply(#"{"app":"filora-server","id":"abc","name":"My Mac","token":"t0ken"}"#)
        try await folder.pair(host: server.host, port: 80, code: "123456")
        return (folder, secrets)
    }

    @Test func pairsAndListsWithTheToken() async throws {
        let server = StubServer()
        let (folder, secrets) = try await paired(server)
        #expect(folder.connected && secrets.get(.folderToken) == "t0ken")
        #expect(server.takeRequest().body == #"{"code":"123456"}"#)

        let files = [file("a", "Dune (2021).mkv"), file("b", "Show/Season 1/S01E02.mkv", modified: 9), file("c", "Show/Season 1/S01E01.mkv"), file("d", "Holiday.mp4")]
        struct Answer: Encodable { let items: [FolderFile] }
        server.reply(String(decoding: try JSONEncoder().encode(Answer(items: files)), as: UTF8.self))
        try await folder.refresh { n in
            switch n.title {
            case "Dune": TitleRef(id: "tt1160419", kind: .movie, name: "Dune", year: "2021")
            case "Show": TitleRef(id: "tt0000001", kind: .series, name: "Show")
            default: nil
            }
        }
        #expect(server.takeRequest().headers["Authorization"] == "Bearer t0ken")
        #expect(folder.titles(.movie).map(\.name).sorted() == ["Dune", "Holiday"])
        let show = try #require(folder.titles(.series).first)
        #expect(folder.title(show.id)?.items.map(\.episode) == [1, 2])
        #expect(folder.file(PlayTarget(title: show, season: 1, episode: 2))?.id == "b")
        #expect(folder.file(PlayTarget(title: show, season: 1, episode: 3)) == nil)
        let holiday = try #require(folder.titles().first { $0.name == "Holiday" })
        #expect(FolderLibrary.isUnmatched(holiday) && holiday.imdbId == nil)
        let link = try #require(folder.link("a", ext: "MKV"))
        #expect(link.url.path == "/file/a/video.mkv" && !link.url.absoluteString.contains("t0ken"))
    }

    @Test func aWrongCodeConnectsNothing() async throws {
        let server = StubServer()
        let folder = FolderLibrary(dir: nil, secrets: SecretStore(backend: MemoryBackend()))
        server.reply(403, "{}")
        await #expect(throws: PlaybackException.self) { try await folder.pair(host: server.host, port: 80, code: "1") }
        #expect(!folder.connected)
    }

    @Test func anotherAddressIsTriedWhenTheComputerMoved() async throws {
        let old = StubServer(), new = StubServer()
        let (folder, _) = try await paired(old)
        StubProtocol.servers.withLock { $0[old.host] = nil }
        new.reply(#"{"items":[]}"#)
        let host = new.host
        folder.setLocator { $0 == "abc" ? (host, 80) : nil }
        try await folder.refresh { _ in nil }
        #expect(folder.state.address?.host == host)
    }

    @Test func aSelfAssignedAddressGivesWayToTheNetworkOne() async throws {
        let server = StubServer()
        let at = FolderAddress(id: "abc", name: "My Mac", host: "169.254.1.2", port: 80)
        server.reply(#"{"app":"filora-server","id":"abc","name":"My Mac"}"#)
        #expect(await FolderServer.settled(at, server.host).host == server.host)
        // Another computer answering there is not it.
        server.reply(#"{"app":"filora-server","id":"other","name":"My Mac"}"#)
        #expect(await FolderServer.settled(at, server.host) == at)
        #expect(await FolderServer.settled(at, nil) == at)
    }

    @Test func disconnectingForgetsEverything() async throws {
        let (folder, secrets) = try await paired(StubServer())
        folder.disconnect()
        #expect(!folder.connected && folder.state == FolderLibrary.State() && !secrets.has(.folderToken))
    }

    @Test func aShowListsOnlyTheEpisodesInTheFolder() async throws {
        let server = StubServer()
        let (folder, _) = try await paired(server)
        server.reply(#"{"items":[{"id":"b","path":"Show S01E02.mkv","size":1,"modified":1,"subtitles":[]}]}"#)
        let ref = TitleRef(id: "tt0000001", kind: .series, name: "Show")
        try await folder.refresh { _ in ref }
        let all = TitleDetail(ref: ref, episodes: (1...3).map { EpisodeInfo(season: 1, episode: $0, title: "Name \($0)") })
        #expect(folder.narrowed(all).episodes.map(\.title) == ["Name 2"])
    }

    private func catalog(_ cinemeta: StubServer, _ tmdb: StubServer) -> Catalog {
        let secrets = SecretStore(backend: MemoryBackend())
        secrets.set(.tmdb, "token")
        let settings = Settings(dir: nil)
        settings.update { var p = $0; p.providers = [.tmdb, .cinemeta]; return p }
        return Catalog(settings: settings, secrets: secrets, cinemeta: Cinemeta(base: cinemeta.url()), tmdbBase: tmdb.url())
    }

    @Test func aTmdbMatchGoesByItsImdbId() async throws {
        let cinemeta = StubServer(), tmdb = StubServer()
        tmdb.reply(#"{"results":[{"id":438631,"title":"Dune","release_date":"2021-09-15"},{"id":841,"title":"Dune","release_date":"1984-12-14"}]}"#)
        tmdb.reply(#"{"title":"Dune","release_date":"2021-09-15","imdb_id":"tt1160419"}"#)
        let found = try await catalog(cinemeta, tmdb).match(FolderName(title: "Dune", year: 2021))
        #expect(found?.id == "tt1160419")
        #expect(tmdb.takeRequest().path == "/search/movie")
    }

    @Test func aTitleTmdbLacksIsLeftToTheNextCatalog() async throws {
        let cinemeta = StubServer(), tmdb = StubServer()
        tmdb.reply(#"{"results":[]}"#)
        cinemeta.reply(#"{"metas":[{"id":"tt0063350","type":"movie","name":"Night of the Living Dead","releaseInfo":"1968"}]}"#)
        let found = try await catalog(cinemeta, tmdb).match(FolderName(title: "Night of the Living Dead", year: 1968))
        #expect(found?.id == "tt0063350")
    }

    @Test func theFolderSettingIsKept() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        Settings(dir: dir).update { var p = $0; p.folderOnly = true; return p }
        #expect(Settings(dir: dir).state.folderOnly)
    }
}

import Foundation
import DenCore
@testable import DenServices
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
        server.reply(#"{"app":"den-server","id":"abc","name":"My Mac","token":"t0ken"}"#)
        try await folder.pair(host: server.host, port: 80, code: "123456")
        return (folder, secrets)
    }

    @Test func pairsAndListsWithTheToken() async throws {
        let server = StubServer()
        let (folder, secrets) = try await paired(server)
        #expect(folder.connected && secrets.get(.folderToken) == "t0ken")
        #expect(server.takeRequest().body?.contains(#""code":"123456""#) == true)

        let files = [file("a", "Dune (2021).mkv"), file("b", "Show/Season 1/S01E02.mkv", modified: 9), file("c", "Show/Season 1/S01E01.mkv"), file("d", "Holiday.mp4")]
        struct Answer: Encodable { let items: [FolderFile] }
        server.reply(String(decoding: try JSONEncoder().encode(Answer(items: files)), as: UTF8.self))
        server.reply(404, "{}") // A server too old to hold keys.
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

    @Test func theComputerSaysWhatItHasKeysForAndWhichTitleAFileIs() async throws {
        let server = StubServer()
        let (folder, _) = try await paired(server)
        #expect(folder.via(FolderLibrary.tmdb) == nil)
        let told = Locked<[ServerSettings]>([])
        folder.setSettingsListener { s in told.withLock { $0.append(s) } }
        server.reply(#"{"items":[{"id":"a","path":"Odd name.mp4","size":1,"modified":1,"subtitles":[],"match":"tt1160419","matchName":"Dune","matchYear":2021}]}"#)
        server.reply(#"{"keys":{"tmdb":true,"debrid":"torbox","opensubtitles":false},"folderOnly":false}"#)
        try await folder.refresh { _ in Issue.record("looked up a chosen title"); return nil }
        let only = try #require(folder.titles().first)
        #expect(only.id == "tt1160419" && only.name == "Dune" && only.year == "2021")
        #expect(folder.debrid == .torBox && told.current.map(\.folderOnly) == [false])
        #expect(folder.via("torbox")?.base.hasSuffix("/via/torbox/") == true && folder.via("torbox")?.token == "t0ken")
        #expect(folder.via(FolderLibrary.tmdb) != nil && folder.via(FolderLibrary.openSubtitles) == nil && folder.via("real_debrid") == nil)
        folder.disconnect()
        #expect(folder.debrid == nil && folder.via("torbox") == nil)
    }

    @Test func aRequestIsSentOnceAndSaidToBeReadyWhenTheFileArrives() async throws {
        let server = StubServer()
        let (folder, _) = try await paired(server)
        _ = server.takeRequest()
        let dune = TitleRef(id: "tmdb:438631", kind: .movie, name: "Dune", year: "2021")
        server.reply(#"{"added":true}"#)
        #expect(try await folder.request(dune))
        let sent = server.takeRequest()
        #expect(sent.body?.contains(#""kind":"movie""#) == true && sent.headers["Authorization"] == "Bearer t0ken")
        server.reply(400, #"{"error":"The request list is full."}"#)
        await #expect(throws: PlaybackException.self) { try await folder.request(TitleRef(id: "tt2", kind: .movie, name: "Other")) }
        // Another film of the same name isn't the one asked for.
        server.reply(#"{"items":[{"id":"a","path":"Dune (1984).mkv","size":1,"modified":1,"subtitles":[]}]}"#)
        server.reply(404, "{}")
        try await folder.refresh { _ in TitleRef(id: "tt0087182", kind: .movie, name: "Dune", year: "1984") }
        #expect(folder.arrived.isEmpty)
        server.reply(#"{"items":[{"id":"b","path":"Dune (2021).mkv","size":1,"modified":1,"subtitles":[]}]}"#)
        server.reply(404, "{}")
        server.reply("{}")
        try await folder.refresh { _ in TitleRef(id: "tt1160419", kind: .movie, name: "Dune", year: "2021") }
        #expect(folder.arrived.map(\.id) == ["tt1160419"] && folder.state.requested == [])
        folder.seenArrived()
        #expect(folder.arrived.isEmpty)
    }

    /** A pairing kept by an earlier version, which knew nothing of the computer's keys, still opens. */
    @Test func anEarlierVersionsPairingStays() throws {
        let old = #"{"address":{"id":"abc","name":"My Mac","host":"192.168.1.2","port":8642},"titles":[],"matches":{}}"#
        let state = try JSONDecoder().decode(FolderLibrary.State.self, from: Data(old.utf8))
        #expect(state.address?.id == "abc" && state.settings == ServerSettings())
    }

    @Test func serviceKeysFromEarlierVersionsAreDeletedButNotThePairing() {
        let backend = MemoryBackend(["tmdb": "a", "torbox": "b", "opensubtitles_password": "c", "folder_token": "t0ken"])
        let secrets = SecretStore(backend: backend)
        secrets.forgetServiceKeys()
        #expect(backend.read("tmdb") == nil && backend.read("torbox") == nil && backend.read("opensubtitles_password") == nil)
        #expect(secrets.get(.folderToken) == "t0ken")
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
        new.reply(404, "{}")
        let host = new.host
        folder.setLocator { $0 == "abc" ? (host, 80) : nil }
        try await folder.refresh { _ in nil }
        #expect(folder.state.address?.host == host)
    }

    @Test func aSelfAssignedAddressGivesWayToTheNetworkOne() async throws {
        let server = StubServer()
        let at = FolderAddress(id: "abc", name: "My Mac", host: "169.254.1.2", port: 80)
        server.reply(#"{"app":"den-server","id":"abc","name":"My Mac"}"#)
        #expect(await FolderServer.settled(at, server.host).host == server.host)
        // Another computer answering there is not it.
        server.reply(#"{"app":"den-server","id":"other","name":"My Mac"}"#)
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
        server.reply(404, "{}")
        let ref = TitleRef(id: "tt0000001", kind: .series, name: "Show")
        try await folder.refresh { _ in ref }
        let all = TitleDetail(ref: ref, episodes: (1...3).map { EpisodeInfo(season: 1, episode: $0, title: "Name \($0)") })
        #expect(folder.narrowed(all).episodes.map(\.title) == ["Name 2"])
    }

    private func catalog(_ cinemeta: StubServer, _ tmdb: StubServer) -> Catalog {
        let settings = Settings(dir: nil)
        settings.update { var p = $0; p.providers = [.tmdb, .cinemeta]; return p }
        return Catalog(settings: settings, cinemeta: Cinemeta(base: cinemeta.url()), tmdb: { [base = tmdb.url()] in Via(base: base, token: "token") })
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

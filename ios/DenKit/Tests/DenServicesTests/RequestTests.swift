import Foundation
import DenCore
@testable import DenServices
import Testing

@Suite struct RequestTests {
    private let dune = TitleRef(id: "tmdb:438631", kind: .movie, name: "Dune", year: "2021")
    private let heat = TitleRef(id: "tt0113277", kind: .movie, name: "Heat", year: "1995")

    private func paired(_ server: StubServer) async throws -> FolderLibrary {
        let folder = FolderLibrary(dir: nil, secrets: SecretStore(backend: MemoryBackend()))
        server.reply(#"{"app":"den-server","id":"abc","name":"My Mac","token":"t0ken"}"#)
        try await folder.pair(host: server.host, port: 80, code: "123456")
        _ = server.takeRequest()
        return folder
    }

    @Test func asksWithTheProfilesNameAndSaysWhyNot() async throws {
        let server = StubServer()
        let folder = try await paired(server)
        server.reply(#"{"added":true}"#)
        #expect(try await folder.request(dune, profile: "Ana") == .added)
        let sent = server.takeRequest()
        #expect(sent.path == "/api/requests" && sent.headers["Authorization"] == "Bearer t0ken")
        let body = json(sent.body ?? "")
        #expect(body["kind"].str() == "movie" && body["profile"].str() == "Ana" && body["name"].str() == "Dune")
        server.reply(400, #"{"error":"The request list is full."}"#)
        await #expect(throws: PlaybackException.self) { try await folder.request(heat) }
        server.reply("{}")
        try await folder.ready([dune.id], profile: "Ana")
        #expect(server.takeRequest().path == "/api/requests" && server.takeRequest().path == "/api/requests/ready")
    }

    @Test func readsTheListAndChoosesOne() async throws {
        let server = StubServer()
        let folder = try await paired(server)
        server.reply(#"{"worker":true,"requests":[{"id":"a","state":"working","progress":41.7,"mine":false},{"id":"b","state":"choose","progress":null,"mine":true,"choices":[{"key":"1","name":"Dune.mkv","size":4200000000,"about":"54 seeders · 1080p"},{"key":"2","name":"Dune 2.mkv","size":null}]},{"id":"c","state":"later","progress":null,"mine":true}]}"#)
        let queue = try #require(try await folder.queue())
        #expect(server.takeRequest().method == "GET")
        #expect(queue.map(\.state) == [.working, .choose, .unknown] && queue[0].progress == 41)
        #expect(queue[1].choices.map(\.size) == [4_200_000_000, nil])
        #expect(queue[1].choices.map(\.line) == ["54 seeders · 1080p", nil])
        #expect(RequestChoice(key: "1", name: "A", size: nil, other: "movie", about: "1 seeder").line == "Another movie · 1 seeder")
        server.reply(#"{"worker":false,"requests":[]}"#)
        #expect(try await folder.queue() == nil)
        server.reply(404, "{}") // A server too old to say.
        #expect(try await folder.queue() == nil)
        server.reply(401, "{}")
        await #expect(throws: ProviderException.credentialRejected(service: FolderServer.service)) { try await folder.queue() }
        server.reply("{}")
        try await folder.choose("b", "2")
        for _ in 0..<3 { _ = server.takeRequest() }
        let sent = server.takeRequest()
        #expect(sent.path == "/api/requests/choose" && json(sent.body ?? "")["key"].str() == "2")
        server.reply(400, #"{"error":"That can't be chosen any more."}"#)
        await #expect(throws: PlaybackException.self) { try await folder.choose("b", "2") }
    }

    @Test func saysHowEachIsComingAlong() {
        let queue: [QueuedRequest] = [
            .init(id: "a", state: .working, progress: 40), .init(id: "b", state: .working), .init(id: "c", state: .waiting),
            .init(id: "d", state: .failed), .init(id: "e", state: .choose), .init(id: "f", state: .missing), .init(id: "g", state: .done),
        ]
        func at(_ id: String) -> RequestStage { RequestList.stage(queue, id) }
        #expect(at("a") == RequestStage(words: "Getting it", bar: .at(40), step: 1) && at("a").percent == 40)
        #expect(at("b") == RequestStage(words: "Looking for it", bar: .moving, step: 0) && at("b").percent == nil)
        #expect(at("c") == RequestStage(words: "Waiting, 2 ahead of it", bar: .at(0), step: 0) && at("c").percent == nil)
        #expect(at("d").failed && at("d").bar == .none && at("e").choose && at("f").words == "Not found yet. Den keeps looking.")
        #expect(at("g") == RequestStage(words: "Adding it to your folder", bar: .moving, step: 2) && at("g").percent == nil)
        #expect(at("z").words == "On the request list" && RequestList.stage(nil, "a").words == "On the request list")
        #expect(RequestList.stage([.init(id: "a", state: .waiting)], "a").words == "Starting")
        #expect(RequestList.stage([.init(id: "a", state: .working, progress: 0)], "a") == RequestStage(words: "Getting it", bar: .moving, step: 1))
        #expect(RequestList.stage([.init(id: "a", state: .working, progress: 100)], "a").step == 2)
    }

    @Test func saysAboutHowLongIsLeft() {
        var pace = RequestPace()
        let start = Date(timeIntervalSince1970: 0)
        #expect(pace.left(10, at: start) == nil)
        #expect(pace.left(11, at: start + 60) == nil)
        #expect(pace.left(20, at: start + 60) == "About 8 minutes left")
        #expect(pace.left(95, at: start + 60) == "Less than a minute left")
        // It started over.
        #expect(pace.left(5, at: start + 70) == nil && pace.left(nil) == nil)
    }

    @Test func aClosedPrivateAccountShowsNothingItAskedFor() {
        let list = RequestList(dir: nil)
        list.hide(true)
        list.add(dune, by: "")
        list.follow([.init(id: dune.id, state: .choose, choices: [RequestChoice(key: "1", name: "A", size: nil)])])
        #expect(list.asked.isEmpty && list.unseen == 0 && !list.worthALook && list.choiceToOffer(open: nil, busy: false) == nil)
        #expect(list.arrive([FolderTitle(ref: dune, items: [])]).isEmpty)
        list.hide(false)
        #expect(list.asked.map(\.ref) == [dune] && list.arrive([FolderTitle(ref: dune, items: [])]).count == 1)
        list.hide(true)
        #expect(list.news.isEmpty)
    }

    @Test func whatArrivesBecomesNewsUnderTheFoldersOwnTitle() {
        let list = RequestList(dir: nil)
        list.add(dune, by: "Ana")
        list.add(dune, by: "Ana")
        list.add(heat, by: "")
        #expect(list.asked.count == 2)
        // Another film of the same name isn't the one asked for.
        #expect(list.arrive([FolderTitle(ref: TitleRef(id: "tt0087182", kind: .movie, name: "Dune", year: "1984"), items: [])]).isEmpty)
        let here = list.arrive([FolderTitle(ref: TitleRef(id: "tt1160419", kind: .movie, name: "Dune", year: "2021"), items: [])])
        #expect(here.map(\.asked.ref.id) == ["tmdb:438631"] && here.map(\.asked.by) == ["Ana"] && here.map(\.ready.ref.id) == ["tt1160419"])
        #expect(list.asked.map(\.ref) == [heat] && list.news.map(\.ref.id) == ["tt1160419"] && list.unseen == 1)
        list.see()
        #expect(list.unseen == 0 && list.news.count == 1)
        list.clearNews()
        #expect(list.news.isEmpty)
    }

    @Test func anotherTitleThatWasChosenIsTheOneThatIsReady() throws {
        let list = RequestList(dir: nil)
        list.add(dune, by: "")
        let data = Data(#"{"id":"\#(dune.id)","state":"done","progress":null,"became":"Show/Season 01/Show S01E01.mkv"}"#.utf8)
        list.follow([try JSONDecoder().decode(QueuedRequest.self, from: data)])
        let show = TitleRef(id: "tt0000009", kind: .series, name: "Show", year: nil)
        #expect(list.arrive([FolderTitle(ref: show, items: [])]).isEmpty)
        let file = FolderFile(id: "f", path: "Show/Season 01/Show S01E01.mkv", size: 1, modified: 1)
        let here = list.arrive([FolderTitle(ref: show, items: [.init(file: file, season: 1, episode: 1)])])
        #expect(here.map(\.asked.ref) == [dune] && here.map(\.ready) == [Wanted(show)] && list.news.map(\.ref) == [show] && list.asked.isEmpty)
    }

    @Test func saysWhetherTheTitleItselfIsAmongTheChoices() {
        let other = RequestChoice(key: "1", name: "A", size: nil, other: "series"), same = RequestChoice(key: "2", name: "B", size: nil)
        #expect(RequestChoice.words("Dune", [other]).hasPrefix("Den couldn't find Dune."))
        #expect(RequestChoice.words("Dune", [other, same]) == "There is more than one Dune.")
        #expect(other.otherWords == "Another show" && same.otherWords == nil)
    }

    @Test func choicesAreInSectionsByWhereTheyComeFrom() throws {
        func one(_ key: String, _ source: String? = nil) -> RequestChoice { RequestChoice(key: key, name: key, size: nil, source: source) }
        func seen(_ choices: RequestChoice...) -> [String] { RequestChoice.sections(choices).map { "\($0.name):\($0.choices.map(\.key).joined())" } }
        #expect(seen(one("a", "Commons"), one("b", "Archive"), one("c", "Commons")) == ["Commons:ac", "Archive:b"])
        #expect(seen(one("a"), one("b")) == [":ab"])
        #expect(seen(one("a"), one("b", "Archive"), one("c")) == ["Archive:b", "Other:ac"])
        let sent = try JSONDecoder().decode(RequestChoice.self, from: Data(#"{"key":"1","name":"A","size":null,"source":"Archive"}"#.utf8))
        #expect(sent.source == "Archive")
    }

    @Test func countsFailuresOnceAndChoicesUntilOneIsMade() {
        let list = RequestList(dir: nil)
        list.add(dune, by: "")
        list.add(heat, by: "")
        let two = [RequestChoice(key: "1", name: "A", size: nil), RequestChoice(key: "2", name: "B", size: nil)]
        list.follow([.init(id: dune.id, state: .failed), .init(id: heat.id, state: .choose, choices: two), .init(id: "other", state: .failed)])
        #expect(list.unseen == 2)
        list.see()
        #expect(list.unseen == 1)
        // Its turn comes when the popup about something else has closed, and it opens by itself once.
        #expect(list.choiceToOffer(open: nil, busy: true) == nil)
        #expect(list.choiceToOffer(open: nil, busy: false) == Wanted(heat))
        #expect(list.choiceToOffer(open: nil, busy: false) == nil)
        list.chosen(heat.id)
        #expect(list.unseen == 0 && list.stage(heat.id).words == "Starting")
        // One that is tried again and fails again is new.
        list.follow([.init(id: dune.id, state: .working)])
        list.see()
        list.follow([.init(id: dune.id, state: .failed)])
        #expect(list.unseen == 1)
    }

    @Test func aChoiceOpensInThePopupThatFollowsItsTitle() {
        let list = RequestList(dir: nil)
        list.add(heat, by: "")
        list.follow([.init(id: heat.id, state: .choose, choices: [RequestChoice(key: "1", name: "A", size: nil)])])
        #expect(list.choiceToOffer(open: heat.id, busy: true) == Wanted(heat))
    }

    @Test func asksMoreOftenWhileSomethingIsUnderWay() {
        let list = RequestList(dir: nil)
        #expect(!list.worthALook)
        list.add(dune, by: "")
        #expect(list.pause(following: true) == 60 && list.worthALook)
        list.follow([.init(id: dune.id, state: .waiting), .init(id: "other", state: .working)])
        #expect(list.pause(following: false) == 10 && list.pause(following: true) == 2 && !list.worthALook)
        list.follow([.init(id: dune.id, state: .working)])
        #expect(list.pause(following: false) == 2)
        list.follow([.init(id: dune.id, state: .done)])
        #expect(list.worthALook)
        list.follow([])
        #expect(list.worthALook)
    }

    @Test func isKeptForItsComputerOnly() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let list = RequestList(dir: dir)
        list.belong(to: "abc")
        list.add(dune, by: "Ana")
        list.follow([.init(id: dune.id, state: .working)])
        let again = RequestList(dir: dir)
        #expect(again.asked == list.asked && again.queue == nil)
        again.belong(to: "abc")
        #expect(again.asked.count == 1)
        again.belong(to: "other")
        #expect(again.asked.isEmpty)
        again.add(heat, by: "")
        again.belong(to: nil)
        #expect(again.asked.isEmpty)
    }

    @Test func whatAnEarlierVersionAskedForIsHandedOverOnce() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var old = FolderLibrary.State()
        old.requested = [dune]
        old.arrived = [heat]
        try JSONEncoder().encode(old).write(to: dir.appendingPathComponent("folder.json"))
        let folder = FolderLibrary(dir: dir, secrets: SecretStore(backend: MemoryBackend()))
        #expect(folder.takeEarlierRequests() == [dune, heat] && folder.takeEarlierRequests().isEmpty)
        #expect(FolderLibrary(dir: dir, secrets: SecretStore(backend: MemoryBackend())).takeEarlierRequests().isEmpty)
    }

    private let show = TitleRef(id: "tt0000009", kind: .series, name: "Show", year: "2020")

    private func own(_ at: [(Int, Int)]) -> [FolderTitle] {
        [FolderTitle(ref: show, items: at.map { .init(file: FolderFile(id: "\($0)", path: "\($0)", size: 1, modified: 1), season: $0.0, episode: $0.1) })]
    }

    @Test func namesEachPartOfAShow() {
        let parts = [Part(), Part(season: 4), Part(season: 4, episode: 2), Part(season: 0)]
        #expect(parts.map { $0.key("tt1") } == ["tt1", "tt1:4", "tt1:4:2", "tt1:0"])
        #expect(parts.map { $0.named("Show") } == ["Show", "Show: Season 4", "Show: Season 4, episode 2", "Show: Specials"])
        #expect(Part(season: 4, episode: 2).choices == [Part(season: 4, episode: 2), Part(season: 4), Part()] && Part().choices[0] == Part(season: 1, episode: 1))
    }

    @Test func sendsThePartOfAShow() async throws {
        let server = StubServer()
        let folder = try await paired(server)
        server.reply(#"{"added":true}"#)
        #expect(try await folder.request(show, Part(season: 4, episode: 2)) == .added)
        let body = server.takeRequest().body ?? ""
        #expect(body.contains(#""tt0000009""#) && body.contains(#""season":4"#) && body.contains(#""episode":2"#))
    }

    @Test func eachPartOfAShowIsFollowedAndArrivesByItself() {
        let list = RequestList(dir: nil)
        list.add(show, Part(season: 4), by: "", had: 1)
        list.add(show, Part(season: 4, episode: 2), by: "")
        list.add(show, Part(season: 4, episode: 2), by: "")
        #expect(list.asked.map(\.key) == ["tt0000009:4", "tt0000009:4:2"])
        #expect(list.coming(show, Part(season: 4, episode: 2))?.episode == 2 && list.coming(show, Part(season: 4, episode: 3))?.key == "tt0000009:4")
        #expect(list.coming(show, Part(season: 1, episode: 1)) == nil)
        list.follow([.init(id: "tt0000009:4", state: .working), .init(id: "tt0000009:4:2", state: .waiting)])
        #expect(list.arrive(own([(4, 1)])).isEmpty)
        #expect(list.arrive(own([(4, 1), (4, 2)])).map(\.ready) == [Wanted(show, Part(season: 4, episode: 2))])
        list.follow([.init(id: "tt0000009:4", state: .done)])
        #expect(list.arrive(own([(1, 1)])).isEmpty)
        #expect(list.arrive(own([(4, 1), (4, 2)])).map(\.asked.key) == ["tt0000009:4"] && list.asked.isEmpty)
        #expect(Set(list.news.map(\.key)) == ["tt0000009:4", "tt0000009:4:2"])
    }

    @Test func whatWasTakenOffTheListIsForgottenAtTheSecondLook() {
        let list = RequestList(dir: nil)
        list.add(show, by: "")
        list.add(show, Part(season: 4), by: "")
        list.follow([.init(id: "tt0000009:4", state: .working)])
        #expect(list.forgetLost().isEmpty)
        list.looked()
        #expect(list.asked.count == 2 && list.pause(following: false) == 2)
        #expect(list.forgetLost() == [Wanted(show)] && list.asked.map(\.key) == ["tt0000009:4"])
        // Nothing works through the list, so it can't tell. Nor does one look count.
        list.follow(nil)
        list.looked()
        #expect(list.forgetLost().isEmpty)
        list.follow([])
        list.looked()
        list.follow([.init(id: "tt0000009:4", state: .waiting)])
        #expect(list.forgetLost().isEmpty && list.asked.count == 1)
    }

    @Test func aSeasonIsHereWhenTheComputerIsDoneOrMoreWasAdded() {
        let list = RequestList(dir: nil)
        list.add(show, by: "", had: 1)
        #expect(list.arrive(own([(1, 1), (1, 2)])).isEmpty)  // Nothing was heard yet.
        list.follow([.init(id: show.id, state: .missing)])
        #expect(list.arrive(own([(1, 1)])).isEmpty)
        #expect(list.arrive(own([(1, 1), (1, 2)])).count == 1)
    }
}

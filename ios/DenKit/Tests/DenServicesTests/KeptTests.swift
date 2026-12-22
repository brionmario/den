import Foundation
import DenCore
import Testing
@testable import DenServices

/** Two devices and the computer between them. The same cases as web/lib/kept.test.ts and KeptTest.kt. */
@Suite struct KeptTests {
    private func film(_ id: String) -> TitleRef { TitleRef(id: id, kind: .movie, name: "Film " + id) }
    private func place(_ ms: Int, _ at: Int) -> WatchProgress { WatchProgress(positionMs: ms, durationMs: 6_000_000, watched: false, updatedAt: at) }

    /** What den_kept.py does. */
    private final class Computer {
        var all: [String: (record: SharedRecord, rev: Int)] = [:]
        var rev = 0

        func sync(_ k: inout Kept, _ s: inout KeptState, _ now: Int) throws {
            // There and back as JSON, as it goes.
            let pushed = try JSONDecoder().decode([SharedRecord].self, from: JSONEncoder().encode(s.changes(k, now: now)))
            let since = Int(s.cursor) ?? 0
            var sent: Set<String> = [], refused: Set<String> = []
            for r in pushed {
                if let old = all[r.key], old.record.at >= r.at { refused.insert(r.key); continue }
                rev += 1
                all[r.key] = (r, rev)
                sent.insert(r.key)
            }
            let given = all.values.filter { ($0.rev > since && !sent.contains($0.record.key)) || refused.contains($0.record.key) }.map(\.record)
            s.follow(&k, pushed: pushed, given: given, cursor: String(rev), now: now)
        }
    }

    @Test func twoDevicesEndUpWithTheSameAndThenHaveNothingToSay() throws {
        let computer = Computer()
        var a = Kept(library: LibraryData(titles: [SavedTitle(title: film("tt1"), addedAt: 5)], progress: ["tt1": place(100, 10), "tt2:1:2": place(900, 30)]), searches: ["heat", "dune"])
        var b = Kept(library: LibraryData(titles: [SavedTitle(title: film("tt3"), addedAt: 7)], progress: ["tt1": place(500, 20), "tt2:1:2": place(50, 9)], hiddenFromContinue: ["tt1"],
                                          history: [HistoryEntry(title: film("tt1"), at: 20)]),
                     searches: ["alien"], asked: [.init(ref: film("tt9"), by: "Sam")])
        var sa = KeptState(), sb = KeptState()
        for now in 100..<104 { try computer.sync(&a, &sa, now); try computer.sync(&b, &sb, now) }
        for (k, s) in [(a, sa), (b, sb)] {
            #expect(k.library.titles.map(\.title.id) == ["tt3", "tt1"])
            #expect(k.library.progress["tt1"]?.positionMs == 500 && k.library.progress["tt2:1:2"]?.positionMs == 900)
            #expect(k.library.hiddenFromContinue == ["tt1"] && k.library.history.map(\.title.id) == ["tt1"])
            #expect(k.searches.sorted() == ["alien", "dune", "heat"])
            #expect(k.asked.map(\.by) == ["Sam"])
            #expect(s.changes(k, now: 200).isEmpty)
        }
    }

    @Test func whatIsTakenAwayGoesEverywhereAndCanComeBack() throws {
        let computer = Computer()
        var a = Kept(library: LibraryData(titles: [SavedTitle(title: film("tt1"), addedAt: 5)], history: [HistoryEntry(title: film("tt1"), at: 6)]), asked: [.init(ref: film("tt9"), by: "")])
        var b = Kept(), sa = KeptState(), sb = KeptState()
        try computer.sync(&a, &sa, 10); try computer.sync(&b, &sb, 11)
        #expect(b.library.titles.count == 1 && b.library.history.count == 1)
        b.library.titles = []; b.library.history = []; b.asked = []
        b.news = [.init(ref: film("tt9"), at: Date(timeIntervalSince1970: 12), seen: false)]
        try computer.sync(&b, &sb, 12); try computer.sync(&a, &sa, 13)
        #expect(a.library.titles.isEmpty && a.library.history.isEmpty && a.asked.isEmpty && a.news.map(\.ref.id) == ["tt9"])
        a.news[0].seen = true
        a.library.titles = [SavedTitle(title: film("tt1"), addedAt: 14)]
        try computer.sync(&a, &sa, 14); try computer.sync(&b, &sb, 15)
        #expect(b.library.titles.count == 1 && b.news[0].seen)
        #expect(sa.changes(a, now: 20).isEmpty && sb.changes(b, now: 20).isEmpty)
    }

    @Test func somethingChangedWhileTheComputerAnsweredStaysAndGoesNext() {
        var k = Kept(library: LibraryData(progress: ["tt1": place(300, 50)])), s = KeptState()
        let old = SharedRecord(key: "place:tt1", at: 40, value: SharedValue(ms: 1, done: false))
        s.follow(&k, pushed: [], given: [old], cursor: "1", now: 60)
        #expect(k.library.progress["tt1"]?.positionMs == 300)
        #expect(s.changes(k, now: 61).map(\.key) == ["place:tt1"])
    }

    @Test func aFullHistoryLosesItsOldestHereOnly() {
        var k = Kept(library: LibraryData(history: (0..<HISTORY_MAX).map { HistoryEntry(title: film("tt\($0)"), at: 1000 - $0) })), s = KeptState()
        s.follow(&k, pushed: s.changes(k, now: 2000), given: [], cursor: "1", now: 2000)
        k.library.history = [HistoryEntry(title: film("new"), at: 3000)] + k.library.history.dropLast()
        #expect(s.changes(k, now: 3001).map(\.key) == ["seen:new"])
        k.library.history = []
        #expect(s.changes(k, now: 3002).allSatisfy { $0.value == nil } && s.changes(k, now: 3002).count == HISTORY_MAX)
    }

    @Test func titlesOnlyTheFolderKnowsHaveOneNameEverywhere() {
        let own = FolderLibrary.idPrefix + "Movie|holiday|2019".utf8.map { String(format: "%02x", $0) }.joined()
        #expect(SharedTitle.shared(own) == "folder|movie|holiday|2019")
        #expect(SharedTitle.shared(own + ":1:2") == "folder|movie|holiday|2019:1:2")
        for id in [own, own + ":1:2", "tt1:1:2", "tmdb:series:9"] { #expect(SharedTitle.own(SharedTitle.shared(id)) == id) }
    }

    @Test func aTitleTheBrowserFoundWithAPrivateAccountIsHiddenHereToo() throws {
        let json = #"[{"key":"list:tt7","at":5,"value":{"title":{"id":"tt7","kind":"movie","name":"X","background":"b","score":7,"tmdb":9}}}]"#
        var k = Kept(), s = KeptState()
        s.follow(&k, pushed: [], given: try JSONDecoder().decode([SharedRecord].self, from: Data(json.utf8)), cursor: "1", now: 6)
        #expect(k.library.titles.first?.title.adult == true)
        #expect(s.changes(k, now: 7).isEmpty)
    }
}

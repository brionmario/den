import Foundation
import DenCore
import Testing
@testable import DenServices

@Suite struct ProfileTests {
    private func temporary() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }

    @Test func startsWithOneProfileThatKeepsTheFilesAndAccentFromBefore() {
        let dir = temporary()
        let store = ProfileStore(dir: dir, accent: .aurora)
        #expect(store.state.profiles.count == 1)
        #expect(store.state.current.accent == .aurora)
        #expect(store.folder(store.state.currentId) == dir)
    }

    @Test func eachProfileHasItsOwnWatchlist() {
        let dir = temporary()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ProfileStore(dir: dir)
        var sam = store.draft()
        sam.name = "  Sam "
        store.save(sam)
        let film = TitleRef(id: "tt1", kind: .movie, name: "A film")
        let hers = Library(dir: store.folder(sam.id))
        hers.toggle(film)
        hers.flush()
        #expect(Library(dir: store.folder(sam.id)).contains("tt1"))
        #expect(!Library(dir: store.folder(ProfileStore.firstId)).contains("tt1"))

        store.select(sam.id)
        let again = ProfileStore(dir: dir)
        #expect(again.state.current.name == "Sam")
        #expect(again.state.profiles.count == 2)
    }

    @Test func removingAProfileTakesOnlyItsOwnFiles() {
        let dir = temporary()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ProfileStore(dir: dir)
        let first = Library(dir: store.folder(ProfileStore.firstId))
        first.toggle(TitleRef(id: "tt1", kind: .movie, name: "A film"))
        first.flush()
        var sam = store.draft()
        sam.name = "Sam"
        store.save(sam)
        let library = Library(dir: store.folder(sam.id))
        library.toggle(TitleRef(id: "tt2", kind: .movie, name: "Another"))
        library.flush()

        // Not while in use, and never the first.
        store.select(sam.id)
        store.remove(sam.id)
        store.remove(ProfileStore.firstId)
        #expect(store.state.profiles.count == 2)

        store.select(ProfileStore.firstId)
        store.remove(sam.id)
        #expect(store.state.profiles.map(\.id) == [ProfileStore.firstId])
        #expect(!FileManager.default.fileExists(atPath: store.folder(sam.id)!.path))
        #expect(Library(dir: dir).contains("tt1"))
    }

    @Test func anEmptyNameIsNotSavedAndALongOneIsCut() {
        let store = ProfileStore(dir: nil)
        var p = store.draft()
        p.name = "   "
        store.save(p)
        #expect(store.state.profiles.count == 1)
        p.name = String(repeating: "a", count: 50)
        store.save(p)
        #expect(store.state.profiles.last?.name.count == ProfileStore.nameLimit)
    }

    @Test func aDraftPicksAnAnimalNobodyHasAndStartsInInk() {
        let store = ProfileStore(dir: nil)
        let draft = store.draft()
        #expect(draft.avatar != store.state.current.avatar)
        #expect(draft.accent == .ink)
        #expect(Accent.allCases.first == .ink)
        #expect(Accent.allCases.count == 5)
    }

    @Test func anUnknownAvatarOrAccentDoesNotLoseTheProfile() throws {
        let json = #"{"profiles":[{"id":"main","name":"Me","avatar":"dragon","theme":"gone"}],"currentId":"main"}"#
        let state = try JSONDecoder().decode(ProfileStore.State.self, from: Data(json.utf8))
        #expect(state.current.avatar == .bear)
        #expect(state.current.accent == .ink)
    }

    @Test func animalsFromBeforeAndNamesFromTheComputerAreKnown() throws {
        #expect(Avatar(name: "tortoise.fill") == .panda && Avatar(name: "Owl") == .owl)
        let p = try JSONDecoder().decode(Profile.self, from: Data(#"{"id":"x","name":"Sam","avatar":"Mouse","theme":"Ember"}"#.utf8))
        #expect(p.avatar == .mouse && p.accent.label == "Ember")
    }

    private func everyone(_ profiles: [Profile]) -> Everyone { Everyone(profiles: profiles, accounts: [:]) }

    @Test func theComputersListTakesOverWithEachOnesFiles() throws {
        let dir = temporary()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ProfileStore(dir: dir)
        var sam = store.draft(); sam.name = "Sam"; store.save(sam)
        var hid = store.draft(); hid.name = "Hid"; store.save(hid)
        #expect(store.unsent.isEmpty)
        for (id, title) in [(ProfileStore.firstId, "tt1"), (sam.id, "tt2"), (hid.id, "tt3")] {
            let l = Library(dir: store.folder(id)); l.toggle(TitleRef(id: title, kind: .movie, name: title)); l.flush()
        }
        store.select(sam.id)
        // The first one was private: it gets an ID of its own, and Sam is known as another.
        store.become([ProfileStore.firstId: "p1", sam.id: "s1"], aside: [hid.id], of: "pc")
        #expect(store.state.currentId == "s1" && store.state.computer == "pc")
        #expect(Library(dir: store.folder("s1")).contains("tt2") && Library(dir: store.folder("p1")).contains("tt1"))
        #expect(!Library(dir: dir).contains("tt1") && !FileManager.default.fileExists(atPath: store.folder(hid.id)!.appendingPathComponent("library.json").path))
        #expect(Library(dir: dir.appendingPathComponent("aside").appendingPathComponent(hid.id)).contains("tt3"))

        let guest = Profile(id: "main", name: "Guest", avatar: .bear, accent: .ink), s1 = Profile(id: "s1", name: "Sam", avatar: .fox, accent: .ink)
        #expect(store.adopt(everyone([guest, s1])))
        // Changed here and not sent yet: it stays as it is here.
        var renamed = s1; renamed.name = "Samu"; store.save(renamed)
        #expect(store.adopt(everyone([guest, s1])) && store.state.current.name == "Samu")
        store.sent(store.unsent[0])
        #expect(!store.adopt(everyone([guest])) && store.state.currentId == ProfileStore.firstId)
        #expect(!FileManager.default.fileExists(atPath: store.folder("s1")!.path))
    }
}

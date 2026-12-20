import Foundation
import KinemaCore
import Testing
@testable import KinemaServices

@Suite struct ProfileTests {
    private func temporary() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }

    @Test func startsWithOneProfileThatKeepsTheFilesAndThemeFromBefore() {
        let dir = temporary()
        let store = ProfileStore(dir: dir, theme: .aurora)
        #expect(store.state.profiles.count == 1)
        #expect(store.state.current.theme == .aurora)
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

    @Test func aDraftPicksAnAnimalAndThemeNobodyHas() {
        let store = ProfileStore(dir: nil)
        let draft = store.draft()
        #expect(draft.avatar != store.state.current.avatar)
        #expect(draft.theme != store.state.current.theme)
    }

    @Test func anUnknownAvatarOrThemeDoesNotLoseTheProfile() throws {
        let json = #"{"profiles":[{"id":"main","name":"Me","avatar":"dragon","theme":"gone"}],"currentId":"main"}"#
        let state = try JSONDecoder().decode(ProfileStore.State.self, from: Data(json.utf8))
        #expect(state.current.avatar == .bear)
        #expect(state.current.theme == .dusk)
    }
}

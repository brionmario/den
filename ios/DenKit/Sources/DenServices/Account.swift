// What the owner lets a profile keep and show, and what a private one shows once its password was typed.
// The rules are those of web/lib/den.tsx and `Accounts` in server/den_admin.py.
import Foundation
import Perception

/** One profile's account on the computer, as it last told of it. */
public final class Account: Perceptible, @unchecked Sendable {
    /** What the owner lets this profile do. */
    public struct Rules: Codable, Sendable, Equatable {
        public var history = true
        public var share = true
        public var searches = true
        public var `private` = false

        public init(history: Bool = true, share: Bool = true, searches: Bool = true, private: Bool = false) {
            self.history = history
            self.share = share
            self.searches = searches
            self.private = `private`
        }
    }

    /** What a private profile shows once its password was typed. */
    public struct Showing: Codable, Sendable, Equatable {
        public var history: Bool
        public var downloads: Bool
        public var searches: Bool

        static let all = Showing(history: true, downloads: true, searches: true)
        static let none = Showing(history: false, downloads: false, searches: false)
    }

    public struct State: Codable, Sendable, Equatable {
        public internal(set) var rules = Rules()
        var chosen = Showing.all
        /** What the password opened. In memory only, so it is asked for again when the app starts. */
        public internal(set) var token: String?
        /** The computer lets this open account have TMDB's adult titles. Never kept, as [token]. */
        public internal(set) var adult = false

        private enum CodingKeys: String, CodingKey { case rules, chosen }

        /** A private profile's password was typed, and it hasn't been closed since. */
        public var open: Bool { rules.private && token != nil }
        /** A private profile keeps everything as usual, and shows none of it until then. */
        public var showing: Showing { !rules.private ? .all : open ? chosen : .none }
    }

    private let file: URL?
    private let storage: Locked<State>
    private let registrar = PerceptionRegistrar()

    /** [dir] nil keeps it in memory only. */
    public init(dir: URL?) {
        file = dir.map(Self.file)
        storage = Locked(file.map(Self.read) ?? State())
    }

    private static func file(_ dir: URL) -> URL { dir.appendingPathComponent("account.json") }

    private static func read(_ file: URL) -> State {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(State.self, from: $0) } ?? State()
    }

    private static func write(_ state: State, _ file: URL) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /** Keeps the rules of a profile that isn't in use, so they hold from the moment it is chosen. */
    public static func keep(_ rules: Rules, dir: URL?) {
        guard let file = dir.map(file) else { return }
        var state = read(file)
        guard state.rules != rules else { return }
        state.rules = rules
        write(state, file)
    }

    public var state: State {
        registrar.access(self, keyPath: \.state)
        return storage.current
    }

    private func update(_ change: (inout State) -> Void) {
        let old = storage.current
        var next = old
        change(&next)
        guard next != old else { return }
        registrar.withMutation(of: self, keyPath: \.state) { storage.withLock { $0 = next } }
        if let file, next.rules != old.rules || next.chosen != old.chosen { Self.write(next, file) }
    }

    /** What the computer says now. The last answer holds until the next. */
    public func follow(_ rules: Rules) {
        update {
            $0.rules = rules
            if !rules.private { $0.token = nil; $0.adult = false }
        }
    }

    public func unlocked(_ token: String) { update { $0.token = token; $0.adult = false } }
    public func locked() { update { $0.token = nil; $0.adult = false } }
    public func show(_ change: (inout Showing) -> Void) { update { change(&$0.chosen) } }
    public func allow(adult: Bool) { update { $0.adult = adult && $0.open } }
}

@available(iOS 17, macOS 14, *)
extension Account: Observable {}

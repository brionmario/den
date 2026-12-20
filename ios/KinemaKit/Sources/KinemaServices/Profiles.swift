import Foundation
import Perception

/** The animal that stands for a profile. The raw value is its SF Symbol. */
public enum Avatar: String, CaseIterable, Codable, Sendable {
    case bear = "teddybear.fill", cat = "cat.fill", dog = "dog.fill", hare = "hare.fill", bird = "bird.fill"
    case fish = "fish.fill", tortoise = "tortoise.fill", lizard = "lizard.fill", ladybug = "ladybug.fill", paw = "pawprint.fill"

    public var label: String {
        switch self {
        case .bear: "Bear"
        case .cat: "Cat"
        case .dog: "Dog"
        case .hare: "Hare"
        case .bird: "Bird"
        case .fish: "Fish"
        case .tortoise: "Tortoise"
        case .lizard: "Lizard"
        case .ladybug: "Ladybird"
        case .paw: "Paw"
        }
    }
}

/** Someone who watches on this device, with a watchlist, history, searches and theme of their own. */
public struct Profile: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public var name: String
    public var avatar: Avatar
    public var theme: AppTheme

    public init(id: String, name: String, avatar: Avatar, theme: AppTheme) {
        self.id = id
        self.name = name
        self.avatar = avatar
        self.theme = theme
    }

    private enum CodingKeys: String, CodingKey { case id, name, avatar, theme }

    /** An avatar or theme this version doesn't know falls back, rather than losing the profile. */
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        avatar = (try? c.decode(Avatar.self, forKey: .avatar)) ?? .bear
        theme = (try? c.decode(AppTheme.self, forKey: .theme)) ?? .ink
    }
}

/**
 * The profiles on this device and the one in use. The first one's files are
 * where the app always kept them, so nothing moves for someone who never adds
 * another; each later one has a folder of its own.
 */
public final class ProfileStore: Perceptible, @unchecked Sendable {
    public struct State: Codable, Sendable, Equatable {
        public var profiles: [Profile]
        public var currentId: String

        public var current: Profile { profiles.first { $0.id == currentId } ?? profiles[0] }
    }

    public static let firstId = "main"
    public static let nameLimit = 20

    private let dir: URL?
    private let storage: Locked<State>
    private let registrar = PerceptionRegistrar()

    /** [dir] nil keeps the profiles in memory only. [theme] is the first profile's, when none are saved yet. */
    public init(dir: URL?, theme: AppTheme = .ink) {
        self.dir = dir
        let first = State(profiles: [Profile(id: Self.firstId, name: "Me", avatar: .bear, theme: theme)], currentId: Self.firstId)
        let saved = dir.flatMap { try? Data(contentsOf: $0.appendingPathComponent("profiles.json")) }
            .flatMap { try? JSONDecoder().decode(State.self, from: $0) }
        storage = Locked(saved.flatMap { $0.profiles.isEmpty ? nil : $0 } ?? first)
    }

    public var state: State {
        registrar.access(self, keyPath: \.state)
        return storage.current
    }

    /** Where a profile's library and searches are kept. */
    public func folder(_ id: String) -> URL? {
        id == Self.firstId ? dir : dir?.appendingPathComponent("profiles", isDirectory: true).appendingPathComponent(id, isDirectory: true)
    }

    public func select(_ id: String) {
        change { if $0.profiles.contains(where: { $0.id == id }) { $0.currentId = id } }
    }

    /** Adds a profile, or saves the changes to one with the same ID. A name left empty isn't saved. */
    public func save(_ profile: Profile) {
        var p = profile
        p.name = String(p.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.nameLimit))
        guard !p.name.isEmpty else { return }
        change { s in
            if let i = s.profiles.firstIndex(where: { $0.id == p.id }) { s.profiles[i] = p } else { s.profiles.append(p) }
        }
    }

    /** Removes a profile with its watchlist and history. The first one, and the one in use, stay. */
    public func remove(_ id: String) {
        guard id != Self.firstId, id != storage.current.currentId, storage.current.profiles.contains(where: { $0.id == id }) else { return }
        change { $0.profiles.removeAll { $0.id == id } }
        if let folder = folder(id) { try? FileManager.default.removeItem(at: folder) }
    }

    /** A new profile to fill in, with an animal and a theme nobody has yet. */
    public func draft() -> Profile {
        let used = storage.current.profiles
        return Profile(
            id: UUID().uuidString, name: "",
            avatar: Avatar.allCases.first { a in !used.contains { $0.avatar == a } } ?? .paw,
            theme: AppTheme.allCases.first { t in !used.contains { $0.theme == t } } ?? .ink
        )
    }

    private func change(_ transform: (inout State) -> Void) {
        let next = registrar.withMutation(of: self, keyPath: \.state) {
            storage.withLock { s -> State in
                transform(&s)
                return s
            }
        }
        guard let dir, let data = try? JSONEncoder().encode(next) else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? data.write(to: dir.appendingPathComponent("profiles.json"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

@available(iOS 17, macOS 14, *)
extension ProfileStore: Observable {}

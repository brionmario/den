import Foundation
import Perception

/** The animal that stands for a profile, in colours of its own whatever the profile's accent. Android and the browser have the same ones. */
public enum Avatar: String, CaseIterable, Codable, Sendable {
    case bear = "Bear", cat = "Cat", hare = "Hare", dog = "Dog", fox = "Fox", owl = "Owl", panda = "Panda", frog = "Frog", chick = "Chick", mouse = "Mouse"

    /** By its name, or that of one this app had before. */
    public init?(name: String) {
        let before: [String: Self] = ["teddybear.fill": .bear, "cat.fill": .cat, "dog.fill": .dog, "hare.fill": .hare, "bird.fill": .chick, "fish.fill": .owl,
                      "tortoise.fill": .panda, "lizard.fill": .frog, "ladybug.fill": .fox, "pawprint.fill": .mouse,
                      "Bird": .chick, "Fish": .owl, "Tortoise": .panda, "Lizard": .frog, "Ladybird": .fox, "Paw": .mouse]
        guard let one = Self(rawValue: name) ?? before[name] else { return nil }
        self = one
    }

    public var label: String { rawValue }

    public var colors: AvatarColors {
        switch self {
        case .bear: AvatarColors(top: 0xF26A4B, bottom: 0xB8301F, fur: 0xFFD9A0, dark: 0x4A1C0C, shade: 0xF2B070)
        case .cat: AvatarColors(top: 0x8B6CFF, bottom: 0x5A35DB, fur: 0xFFC27A, dark: 0x2A1608, shade: 0xE0863A)
        case .hare: AvatarColors(top: 0xF0609A, bottom: 0xBE2C66, fur: 0xFFF1F5, dark: 0x4A1230, shade: 0xF5B8CE)
        case .dog: AvatarColors(top: 0x2E9BE0, bottom: 0x125AA0, fur: 0xFFE2B8, dark: 0x2B1A10, shade: 0x9A5B34)
        case .fox: AvatarColors(top: 0x1FB592, bottom: 0x075E52, fur: 0xFFC08A, dark: 0x3A1608, shade: 0xD9601A)
        case .owl: AvatarColors(top: 0x3F56C4, bottom: 0x1C286F, fur: 0xE8BC82, dark: 0x1E1430, shade: 0xFFC93C)
        case .panda: AvatarColors(top: 0x7CC93F, bottom: 0x2E7D1E, fur: 0xFFFFFF, dark: 0x1C1F24, shade: 0xD8DCE2)
        case .frog: AvatarColors(top: 0xFFE066, bottom: 0xF5A814, fur: 0x237030, dark: 0x0E2A12, shade: 0x154F1D)
        case .chick: AvatarColors(top: 0x1FA3B8, bottom: 0x0A5F73, fur: 0xFFE04D, dark: 0x3A2A05, shade: 0xFF8A1F)
        case .mouse: AvatarColors(top: 0xE07BFF, bottom: 0x9A28BD, fur: 0xEDEFF7, dark: 0x2A2440, shade: 0xFF9EBB)
        }
    }
}

/** An animal's colours as 0xRRGGBB: its tile from corner to corner, fur, eyes and shade. */
public struct AvatarColors: Sendable, Equatable {
    public let top: UInt32
    public let bottom: UInt32
    public let fur: UInt32
    public let dark: UInt32
    public let shade: UInt32
}

/** Someone who watches, with a watchlist, history, searches and accent colour of their own. */
public struct Profile: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public var name: String
    public var avatar: Avatar
    public var accent: Accent

    public var colors: ThemeColors { AppTheme.default.colors(accent) }

    public init(id: String, name: String, avatar: Avatar, accent: Accent) {
        self.id = id
        self.name = name
        self.avatar = avatar
        self.accent = accent
    }

    /** The accent is saved and sent as `theme`, its name from before the two were apart, so older versions of the apps still read it. */
    private enum CodingKeys: String, CodingKey { case id, name, avatar, accent = "theme" }

    /** An avatar or accent this version doesn't know falls back, rather than losing the profile. */
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        avatar = (try? c.decode(String.self, forKey: .avatar)).flatMap(Avatar.init(name:)) ?? .bear
        accent = (try? c.decode(String.self, forKey: .accent)).flatMap { Accent(rawValue: $0.lowercased()) } ?? .ink
    }
}

/** Everyone's profiles as the computer has them, and what each may do. */
public struct Everyone: Decodable, Sendable, Equatable {
    public let profiles: [Profile]
    public let accounts: [String: Account.Rules]
}

/**
 * The profiles and the one in use. The computer keeps the list for every device;
 * this is what it last said, and what was changed here since. Without a computer it
 * is this device's own. The Guest's files are where the app always kept them; each
 * other profile has a folder of its own.
 */
public final class ProfileStore: Perceptible, @unchecked Sendable {
    public struct State: Codable, Sendable, Equatable {
        public var profiles: [Profile]
        public var currentId: String
        /** The computer whose list this is; nil while it is only this device's own. */
        public internal(set) var computer: String?
        /** Changed here and not sent yet. */
        var unsent: [Unsent]?

        public var current: Profile { profiles.first { $0.id == currentId } ?? profiles[0] }
    }

    /** A profile that was added or changed, or the ID of one that was removed. */
    public struct Unsent: Codable, Sendable, Equatable {
        public var id: String
        public var profile: Profile?
    }

    public static let firstId = "main"
    public static let guest = "Guest"
    public static let nameLimit = 20

    private let dir: URL?
    private let storage: Locked<State>
    private let registrar = PerceptionRegistrar()

    /** [dir] nil keeps the profiles in memory only. [accent] is the first profile's, when none are saved yet. */
    public init(dir: URL?, accent: Accent = .ink) {
        self.dir = dir
        let first = State(profiles: [Profile(id: Self.firstId, name: Self.guest, avatar: .bear, accent: accent)], currentId: Self.firstId)
        let saved = dir.flatMap { try? Data(contentsOf: $0.appendingPathComponent("profiles.json")) }
            .flatMap { try? JSONDecoder().decode(State.self, from: $0) }
        var state = saved.flatMap { $0.profiles.isEmpty ? nil : $0 } ?? first
        // The first one was called that before.
        if let i = state.profiles.firstIndex(where: { $0.id == Self.firstId && $0.name == "Me" }) { state.profiles[i].name = Self.guest }
        storage = Locked(state)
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
            s.note(Unsent(id: p.id, profile: p))
        }
    }

    /** Removes a profile with its watchlist and history. The Guest, and the one in use, stay. */
    public func remove(_ id: String) {
        guard id != Self.firstId, id != storage.current.currentId, storage.current.profiles.contains(where: { $0.id == id }) else { return }
        change { $0.profiles.removeAll { $0.id == id }; $0.note(Unsent(id: id)) }
        if let folder = folder(id) { try? FileManager.default.removeItem(at: folder) }
    }

    /** A new profile to fill in, with an animal nobody has yet, in Ink. */
    public func draft() -> Profile {
        let used = storage.current.profiles
        return Profile(
            id: UUID().uuidString, name: "",
            avatar: Avatar.allCases.first { a in !used.contains { $0.avatar == a } } ?? .mouse,
            accent: .ink
        )
    }

    // MARK: The computer's list

    /** What was changed here and the computer hasn't heard of, oldest first. */
    public var unsent: [Unsent] { storage.current.unsent ?? [] }

    /** The computer heard of it, unless it was changed again meanwhile. */
    public func sent(_ one: Unsent) { change { s in s.unsent?.removeAll { $0 == one } } }

    /** The computer's list takes the place of this one. What was changed here and not sent stays. False when the one in use is gone. */
    @discardableResult
    public func adopt(_ everyone: Everyone) -> Bool {
        guard !everyone.profiles.isEmpty else { return true }
        let old = storage.current
        var next = old
        next.profiles = everyone.profiles
        for u in old.unsent ?? [] {
            let at = next.profiles.firstIndex { $0.id == u.id }
            if let p = u.profile { if let at { next.profiles[at] = p } else { next.profiles.append(p) } } else if let at { next.profiles.remove(at: at) }
        }
        let still = next.profiles.contains { $0.id == next.currentId }
        if !still { next.currentId = next.profiles.contains { $0.id == Self.firstId } ? Self.firstId : next.profiles[0].id }
        if next != old { change { $0 = next } }
        // Removed on another device.
        for p in old.profiles where p.id != Self.firstId && !next.profiles.contains(where: { $0.id == p.id }) {
            if let folder = folder(p.id) { try? FileManager.default.removeItem(at: folder) }
        }
        return still
    }

    /**
     * This device's own profiles have become the computer's: `ids` says which each one is. Their files go where those
     * have theirs. One in `aside` has no place to go: what it kept stays on the device, out of sight.
     */
    public func become(_ ids: [String: String], aside: Set<String>, of computer: String) {
        let old = storage.current
        if let dir {
            let files = FileManager.default
            func move(_ from: URL, _ to: URL) {
                try? files.createDirectory(at: to, withIntermediateDirectories: true)
                for name in KeptStore.files where files.fileExists(atPath: from.appendingPathComponent(name).path) {
                    try? files.removeItem(at: to.appendingPathComponent(name))
                    try? files.moveItem(at: from.appendingPathComponent(name), to: to.appendingPathComponent(name))
                }
            }
            // By way of a folder in between, as one can go where another was.
            let between = dir.appendingPathComponent("moving", isDirectory: true)
            let moving = old.profiles.filter { p in aside.contains(p.id) || ids[p.id].map { $0 != p.id } ?? false }
            for p in moving { move(folder(p.id)!, between.appendingPathComponent(p.id, isDirectory: true)) }
            for p in moving {
                let to = aside.contains(p.id) ? dir.appendingPathComponent("aside", isDirectory: true).appendingPathComponent(p.id, isDirectory: true) : folder(ids[p.id]!)!
                move(between.appendingPathComponent(p.id, isDirectory: true), to)
            }
            try? files.removeItem(at: between)
        }
        change { s in
            s.profiles = s.profiles.compactMap { p in
                aside.contains(p.id) ? nil : ids[p.id].map { Profile(id: $0, name: p.name, avatar: p.avatar, accent: p.accent) }
            }
            if !s.profiles.contains(where: { $0.id == Self.firstId }) { s.profiles.insert(Profile(id: Self.firstId, name: Self.guest, avatar: .bear, accent: .ink), at: 0) }
            s.currentId = aside.contains(s.currentId) ? Self.firstId : ids[s.currentId] ?? Self.firstId
            s.computer = computer
            s.unsent = nil
        }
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

private extension ProfileStore.State {
    /** Until this list is a computer's, all of it is sent when it joins one. */
    mutating func note(_ one: ProfileStore.Unsent) {
        guard computer != nil else { return }
        unsent = (unsent ?? []).filter { $0.id != one.id } + [one]
    }
}

@available(iOS 17, macOS 14, *)
extension ProfileStore: Observable {}

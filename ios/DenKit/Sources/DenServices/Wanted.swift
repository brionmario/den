// How much of a show is asked for: all of it, a season or an episode.
// web/lib/wanted.ts and Wanted.kt have the same rules: change the three together.
import Foundation
import DenCore

/** Neither for a movie or a whole show, and only a season for all of that season. */
public struct Part: Sendable, Hashable {
    public let season: Int?
    public let episode: Int?

    public init(season: Int? = nil, episode: Int? = nil) {
        self.season = season
        self.episode = season == nil ? nil : episode
    }

    /** What the computer's request list calls it: "tt1", "tt1:4" or "tt1:4:2". */
    public func key(_ id: String) -> String { ([id] + [season, episode].compactMap { $0.map(String.init) }).joined(separator: ":") }

    /** "Season 4, episode 1"; nil for a movie or a whole show. */
    public var words: String? {
        guard let season else { return nil }
        let of = season == 0 ? "Specials" : "Season \(season)"
        return episode.map { "\(of), episode \($0)" } ?? of
    }

    /** "From: Season 4, episode 1", or only the title. */
    public func named(_ title: String) -> String { words.map { "\(title): \($0)" } ?? title }

    /** Whether [part] is all or some of what this asks for. */
    public func covers(_ part: Part) -> Bool {
        season == nil || (season == part.season && (episode == nil || episode == part.episode))
    }

    /** The choices for a show, the smallest first. Without an episode in mind it is the first one. */
    public var choices: [Part] {
        let s = season ?? 1
        return [Part(season: s, episode: episode ?? 1), Part(season: s), Part()]
    }

    /** What a choice is called in the popup. */
    public var choiceName: String {
        guard let season else { return "The full show" }
        return episode != nil ? "One episode" : season == 0 ? "All the specials" : "The whole season"
    }

    /** Episodes of it that the folder has, each once. */
    public func count(in title: FolderTitle?) -> Int {
        Set((title?.items ?? []).map { Part(season: $0.season, episode: $0.episode) }.filter(covers)).count
    }
}

/** A title, or a part of a show. */
public struct Wanted: Sendable, Equatable {
    public let ref: TitleRef
    public let part: Part

    public init(_ ref: TitleRef, _ part: Part = Part()) {
        self.ref = ref
        self.part = part
    }

    public var key: String { part.key(ref.id) }
    public var name: String { part.named(ref.name) }
}

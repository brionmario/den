// Ported from android/.../model/Models.kt at 5570daf.

import Foundation

/// Raw values are the Kotlin names, so saved data and keys read the same on both apps.
public enum Kind: String, Sendable, Hashable, Codable, CaseIterable {
    case movie = "Movie"
    case series = "Series"

    public var name: String { rawValue }
}

/// A browse row by genre. Each provider names genres differently: Cinemeta uses
/// IMDb genre names, TMDB numeric IDs that differ for movies and TV.
public enum Genre: String, Sendable, Hashable, Codable, CaseIterable {
    case action = "Action"
    case comedy = "Comedy"
    case drama = "Drama"
    case crime = "Crime"
    case thriller = "Thriller"
    case sciFi = "SciFi"
    case horror = "Horror"
    case mystery = "Mystery"
    case animation = "Animation"
    case romance = "Romance"
    case family = "Family"
    case documentary = "Documentary"
    case reality = "Reality"

    /// The Kotlin enum name ("SciFi"), used in keys.
    public var name: String { rawValue }

    public var label: String {
        switch self {
        case .sciFi: "Sci-fi"
        default: rawValue
        }
    }

    public var cinemeta: String {
        switch self {
        case .sciFi: "Sci-Fi"
        case .reality: "Reality-TV"
        default: rawValue
        }
    }

    public var tmdbMovie: Int? {
        switch self {
        case .action: 28
        case .comedy: 35
        case .drama: 18
        case .crime: 80
        case .thriller: 53
        case .sciFi: 878
        case .horror: 27
        case .mystery: 9648
        case .animation: 16
        case .romance: 10749
        case .family: 10751
        case .documentary: 99
        case .reality: nil
        }
    }

    public var tmdbTv: Int? {
        switch self {
        case .action: 10759
        case .comedy: 35
        case .drama: 18
        case .crime: 80
        case .thriller: nil
        case .sciFi: 10765
        case .horror: nil
        case .mystery: 9648
        case .animation: 16
        case .romance: nil
        case .family: 10751
        case .documentary: 99
        case .reality: 10764
        }
    }

    /// A genre's TMDB ID for [kind]; nil when TMDB has no such genre for it.
    public func tmdb(_ kind: Kind) -> Int? { kind == .movie ? tmdbMovie : tmdbTv }

    /// Rows on the Movies and Shows tabs, in order.
    public static func rows(_ kind: Kind) -> [Genre] {
        switch kind {
        case .movie: [.action, .comedy, .thriller, .drama, .sciFi, .horror, .animation, .romance, .family, .documentary]
        case .series: [.drama, .comedy, .crime, .sciFi, .action, .mystery, .animation, .reality, .documentary]
        }
    }

    /// The genre a provider's genre name stands for ("Science Fiction", "Sci-Fi & Fantasy", "Reality-TV"), if it is one of ours.
    public static func fromName(_ name: String) -> Genre? {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let g = allCases.first(where: { $0.label.lowercased() == n || $0.cinemeta.lowercased() == n }) { return g }
        switch n {
        case "action & adventure": return .action
        case "science fiction", "sci-fi & fantasy": return .sciFi
        default: return nil
        }
    }
}

/// Titles from one part of the world: a page that starts with a language or country set. TMDB only.
public enum Region: String, Sendable, Hashable, CaseIterable {
    case anime = "Anime"
    case korean = "Korean"
    case indian = "Indian"

    public var name: String { rawValue }
    public var label: String { rawValue }

    public var filters: Filters {
        switch self {
        case .anime: Filters(genre: .animation, origin: .japanese)
        case .korean: Filters(origin: .korean)
        case .indian: Filters(origin: .india)
        }
    }
}

/// What a category page lists: a genre, a region's titles, or one person's.
public enum Category: Sendable, Hashable {
    /// Every title, to narrow down with the page's filters.
    case all
    case ofGenre(Genre)
    case ofRegion(Region)
    case person(id: Int, name: String)

    public var label: String {
        switch self {
        case .all: "All genres"
        case let .ofGenre(g): g.label
        case let .ofRegion(r): r.label
        case let .person(_, name): name
        }
    }

    /// Stands for this category in a route; [person] also needs its name, kept by the caller.
    public var key: String {
        switch self {
        case .all: "all"
        case let .ofGenre(g): "g:\(g.name)"
        case let .ofRegion(r): "r:\(r.name)"
        case let .person(id, _): "p:\(id)"
        }
    }

    /// Every genre and region, in the order the tiles show them.
    public static let tiles: [Category] =
        [.all] + ([.action, .comedy, .drama, .crime, .thriller, .sciFi, .horror, .mystery,
                   .animation, .romance, .family, .documentary, .reality] as [Genre]).map(Category.ofGenre) +
        Region.allCases.map(Category.ofRegion)

    /// A genre or region from its [key]; a person's key needs its name, so it isn't parsed here.
    public static func parse(_ key: String) -> Category? {
        if key == Category.all.key { return .all }
        if key.hasPrefix("g:") { return Genre(rawValue: String(key.dropFirst(2))).map(Category.ofGenre) }
        if key.hasPrefix("r:") { return Region(rawValue: String(key.dropFirst(2))).map(Category.ofRegion) }
        return nil
    }
}

/// How a category page is ordered. Popular always works; the others need TMDB.
public enum Sort: String, Sendable, Hashable, CaseIterable {
    case popular = "Popular"
    case topRated = "TopRated"
    case newest = "Newest"

    public var name: String { rawValue }

    public var label: String {
        switch self {
        case .popular: "Popular"
        case .topRated: "Top rated"
        case .newest: "Newest"
        }
    }
}

/// One page of a category: its titles, and whether there is another page.
public struct Page: Sendable, Hashable {
    public var items: [TitleRef]
    public var more: Bool
    /// How many titles match in all, when the provider says.
    public var total: Int?

    public init(items: [TitleRef], more: Bool, total: Int? = nil) {
        self.items = items
        self.more = more
        self.total = total
    }
}

/// A ready-made list some providers offer besides Popular. Never stood in for by another list.
public enum Listing: String, Sendable, Hashable, CaseIterable {
    case trending = "Trending"
    case topRated = "TopRated"

    public var name: String { rawValue }

    public var label: String {
        switch self {
        case .trending: "Trending"
        case .topRated: "Top rated"
        }
    }
}

/// A title as shown on a card. `id` is the IMDb ID (`tt…`) whenever one is
/// known; sources can only be looked up by IMDb ID. A TMDB-only title uses
/// `tmdb:<movie|tv>:<id>` until its IMDb mapping is found.
public struct TitleRef: Sendable, Hashable, Codable {
    public var id: String
    public var kind: Kind
    public var name: String
    public var poster: String?
    public var year: String?
    /// First release, as the provider gives it (see [Release]).
    public var released: String?
    /// The score the list gave (IMDb from Cinemeta, TMDB's own from TMDB). Not saved.
    public var score: Score?
    /// TMDB marks it as an adult title. Only an open private account has these, and they show only while it is open.
    public var adult: Bool?

    public init(
        id: String, kind: Kind, name: String, poster: String? = nil, year: String? = nil,
        released: String? = nil, score: Score? = nil
    ) {
        self.id = id
        self.kind = kind
        self.name = name
        self.poster = poster
        self.year = year
        self.released = released
        self.score = score
    }

    private enum CodingKeys: String, CodingKey { case id, kind, name, poster, year, released, adult }

    public var imdbId: String? { TitleRef.isImdb(id) ? id : nil }

    /// `tt` and at least seven digits, the whole string (Kotlin's `IMDB.matches`).
    public static func isImdb(_ value: String) -> Bool {
        let s = value.unicodeScalars
        guard s.count >= 9, value.hasPrefix("tt") else { return false }
        return s.dropFirst(2).allSatisfy { $0.value >= 0x30 && $0.value <= 0x39 }
    }
}

/// A score out of 10 and the site it is from: "IMDb 7.5".
public struct Score: Sendable, Hashable {
    public var value: Double
    public var site: String

    public init(value: Double, site: String) {
        self.value = value
        self.site = site
    }

    public var label: String { "\(site) \(String(format: "%.1f", value))" }
}

public struct EpisodeInfo: Sendable, Hashable {
    public var season: Int
    public var episode: Int
    public var title: String
    public var overview: String?
    public var thumbnail: String?
    public var released: String?

    public init(
        season: Int, episode: Int, title: String, overview: String? = nil,
        thumbnail: String? = nil, released: String? = nil
    ) {
        self.season = season
        self.episode = episode
        self.title = title
        self.overview = overview
        self.thumbnail = thumbnail
        self.released = released
    }
}

public struct TitleDetail: Sendable, Hashable {
    public var ref: TitleRef
    public var description: String?
    public var background: String?
    public var genres: [String]
    public var runtime: String?
    public var rating: String?
    public var episodes: [EpisodeInfo]
    /// Providers that actually contributed data, for the footer.
    public var sources: [String]
    /// The original language as a provider states it (TMDB), two lowercase letters.
    public var originalLanguage: String?
    /// The main language of the production country, a guess for when nothing states it.
    public var countryLanguage: String?
    /// The YouTube video ID of the title's trailer (TMDB).
    public var trailer: String?

    public init(
        ref: TitleRef, description: String? = nil, background: String? = nil, genres: [String] = [],
        runtime: String? = nil, rating: String? = nil, episodes: [EpisodeInfo] = [], sources: [String] = [],
        originalLanguage: String? = nil, countryLanguage: String? = nil, trailer: String? = nil
    ) {
        self.ref = ref
        self.description = description
        self.background = background
        self.genres = genres
        self.runtime = runtime
        self.rating = rating
        self.episodes = episodes
        self.sources = sources
        self.originalLanguage = originalLanguage
        self.countryLanguage = countryLanguage
        self.trailer = trailer
    }

    /// The film's own audio language: stated if known, else guessed from its country.
    public var ownLanguage: String? { originalLanguage ?? countryLanguage }

    public var seasons: [Int] { Array(Set(episodes.map(\.season))).sorted() }

    public func episodesIn(_ season: Int) -> [EpisodeInfo] {
        episodes.enumerated().filter { $0.element.season == season }
            .sorted { ($0.element.episode, $0.offset) < ($1.element.episode, $1.offset) }
            .map(\.element)
    }

    /// The regular episode listed after this one, from the real list, so seasons
    /// numbered other than 1..N (absolute numbering, gaps) still work. Specials
    /// (season 0) have none.
    public func episodeAfter(_ season: Int, _ episode: Int) -> EpisodeInfo? {
        if season <= 0 { return nil }
        return episodes.enumerated().filter { $0.element.season > 0 }
            .sorted { ($0.element.season, $0.element.episode, $0.offset) < ($1.element.season, $1.element.episode, $1.offset) }
            .map(\.element)
            .first { $0.season > season || ($0.season == season && $0.episode > episode) }
    }
}

/// Someone in a title's cast: their name, who they play, and a photo when there is one.
public struct CastMember: Sendable, Hashable {
    public var name: String
    public var role: String?
    public var photo: String?

    public init(name: String, role: String? = nil, photo: String? = nil) {
        self.name = name
        self.role = role
        self.photo = photo
    }
}

/// One catalog row on Home.
public struct Shelf: Sendable, Hashable {
    public var title: String
    public var items: [TitleRef]

    public init(title: String, items: [TitleRef]) {
        self.title = title
        self.items = items
    }
}

/// What to play: a movie, or one episode of a series.
public struct PlayTarget: Sendable, Hashable {
    public var title: TitleRef
    public var season: Int?
    public var episode: Int?

    public init(title: TitleRef, season: Int? = nil, episode: Int? = nil) {
        self.title = title
        self.season = season
        self.episode = episode
    }

    public var label: String {
        if let season, let episode { return String(format: "S%02dE%02d", season, episode) }
        return title.name
    }
}

/// One stream from an indexer. Size, seeders and quality are unverified hints.
public struct StreamCandidate: Sendable, Hashable {
    public var infoHash: String
    public var fileIndex: Int?
    public var filename: String?
    public var name: String
    public var quality: String?
    public var size: Int?
    public var seeders: Int?
    /// Recorded in a cinema (CAM, TeleSync, screener): never listed.
    public var cinema: Bool

    public init(
        infoHash: String, fileIndex: Int? = nil, filename: String? = nil, name: String,
        quality: String? = nil, size: Int? = nil, seeders: Int? = nil, cinema: Bool = false
    ) {
        self.infoHash = infoHash
        self.fileIndex = fileIndex
        self.filename = filename
        self.name = name
        self.quality = quality
        self.size = size
        self.seeders = seeders
        self.cinema = cinema
    }
}

// Ported from android/.../model/Filters.kt at 5570daf.

import Foundation

/// The years a page lists: this year, last year, a decade, or everything before 1980.
public enum Years: String, Sendable, Hashable, CaseIterable {
    case all = "All"
    case thisYear = "ThisYear"
    case lastYear = "LastYear"
    case y2020s = "Y2020s"
    case y2010s = "Y2010s"
    case y2000s = "Y2000s"
    case y1990s = "Y1990s"
    case y1980s = "Y1980s"
    case before1980 = "Before1980"

    public var name: String { rawValue }

    public var label: String {
        switch self {
        case .all: "Any year"
        case .thisYear: "This year"
        case .lastYear: "Last year"
        case .y2020s: "2020s"
        case .y2010s: "2010s"
        case .y2000s: "2000s"
        case .y1990s: "1990s"
        case .y1980s: "1980s"
        case .before1980: "Before 1980"
        }
    }

    public var phrase: String? {
        switch self {
        case .all: nil
        case .thisYear: "from this year"
        case .lastYear: "from last year"
        case .before1980: "from before 1980"
        default: "from the \(label)"
        }
    }

    /// The first and last day (yyyy-MM-dd), nil where there is no limit. [year] is the current year.
    public func range(_ year: Int) -> (String?, String?) {
        switch self {
        case .all: return (nil, nil)
        case .thisYear: return ("\(year)-01-01", "\(year)-12-31")
        case .lastYear: return ("\(year - 1)-01-01", "\(year - 1)-12-31")
        case .before1980: return (nil, "1979-12-31")
        default:
            let start = Int(label.prefix(4))!
            return ("\(start)-01-01", "\(start + 9)-12-31")
        }
    }
}

/// The lowest score a title may have, out of 10.
public enum MinRating: String, Sendable, Hashable, CaseIterable {
    case all = "All"
    case eight = "Eight"
    case seven = "Seven"
    case six = "Six"
    case five = "Five"

    public var name: String { rawValue }

    public var value: Int? {
        switch self {
        case .all: nil
        case .eight: 8
        case .seven: 7
        case .six: 6
        case .five: 5
        }
    }

    public var label: String { value.map { "\($0)+" } ?? "Any rating" }
}

/// Where a title is from: the language it was made in, or the country that made it.
public enum Origin: String, Sendable, Hashable, CaseIterable {
    case all = "All"
    case english = "English"
    case hindi = "Hindi"
    case tamil = "Tamil"
    case telugu = "Telugu"
    case malayalam = "Malayalam"
    case sinhala = "Sinhala"
    case korean = "Korean"
    case japanese = "Japanese"
    case chinese = "Chinese"
    case spanish = "Spanish"
    case french = "French"
    case german = "German"
    case india = "India"
    case sriLanka = "SriLanka"
    case unitedStates = "UnitedStates"
    case unitedKingdom = "UnitedKingdom"
    case southKorea = "SouthKorea"
    case japan = "Japan"

    public var name: String { rawValue }

    public var label: String {
        switch self {
        case .all: "Any"
        case .sriLanka: "Sri Lanka"
        case .unitedStates: "United States"
        case .unitedKingdom: "United Kingdom"
        case .southKorea: "South Korea"
        default: rawValue
        }
    }

    public var language: String? {
        switch self {
        case .english: "en"
        case .hindi: "hi"
        case .tamil: "ta"
        case .telugu: "te"
        case .malayalam: "ml"
        case .sinhala: "si"
        case .korean: "ko"
        case .japanese: "ja"
        case .chinese: "zh"
        case .spanish: "es"
        case .french: "fr"
        case .german: "de"
        default: nil
        }
    }

    public var country: String? {
        switch self {
        case .india: "IN"
        case .sriLanka: "LK"
        case .unitedStates: "US"
        case .unitedKingdom: "GB"
        case .southKorea: "KR"
        case .japan: "JP"
        default: nil
        }
    }

    /// "in Korean", "made in India"; nil for any.
    public var phrase: String? {
        if language != nil { return "in \(label)" }
        if country != nil { return "made in \(label)" }
        return nil
    }

    public static var languages: [Origin] { allCases.filter { $0.language != nil } }
    public static var countries: [Origin] { allCases.filter { $0.country != nil } }
}

/// What a filtered page lists, besides Movies or Shows and the order.
public struct Filters: Sendable, Hashable {
    public var genre: Genre?
    public var years: Years
    public var rating: MinRating
    public var origin: Origin

    public init(genre: Genre? = nil, years: Years = .all, rating: MinRating = .all, origin: Origin = .all) {
        self.genre = genre
        self.years = years
        self.rating = rating
        self.origin = origin
    }

    /// Only a genre, or nothing, is set: Cinemeta can list that too.
    public var genreOnly: Bool { years == .all && rating == .all && origin == .all }

    public var isEmpty: Bool { genre == nil && genreOnly }

    /// Stands for these filters in a cache key or saved state.
    public var key: String { [genre?.name ?? "", years.name, rating.name, origin.name].joined(separator: "|") }

    /// "Crime, in Korean, from the 2010s, rated 7+"; "All genres" when nothing is set.
    public var summary: String {
        ([genre?.label ?? "All genres"] + [origin.phrase, years.phrase, rating.value.map { "rated \($0)+" }].compactMap { $0 })
            .joined(separator: ", ")
    }

    /// The filters a category's page starts with; nil for a person, whose page has none.
    public static func of(_ category: Category) -> Filters? {
        switch category {
        case .all: Filters()
        case let .ofGenre(g): Filters(genre: g)
        case let .ofRegion(r): r.filters
        case .person: nil
        }
    }

    public static func parse(_ key: String) -> Filters? {
        let p = key.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard p.count == 4 else { return nil }
        var genre: Genre?
        if !p[0].isEmpty {
            guard let g = Genre(rawValue: p[0]) else { return nil }
            genre = g
        }
        guard let years = Years(rawValue: p[1]), let rating = MinRating(rawValue: p[2]), let origin = Origin(rawValue: p[3]) else {
            return nil
        }
        return Filters(genre: genre, years: years, rating: rating, origin: origin)
    }
}

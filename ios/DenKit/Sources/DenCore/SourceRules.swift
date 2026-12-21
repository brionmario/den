// Ported from android/.../model/SourceRules.kt at 5570daf.

import Foundation

/// Which sources the Sources screen lists first. Plain rules, no network; the
/// screen supplies quality and languages from the release name.
public enum SourceRules {
    /// How many sources of each quality the short list shows.
    public static let PER_QUALITY = 4

    /// Fewer seeders than this and a source waits under Show all.
    public static let MIN_SEEDERS = 2

    // Words a cinema recording carries: camera copies, telesyncs, telecines and screeners.
    private static let CINEMA = try! NSRegularExpression(
        pattern: "(?<![\\p{L}\\p{N}])(cam|camrip|hdcam|hqcam|ts|hdts|tsrip|telesync|tc|hdtc|telecine|scr|screener|dvdscr|bdscr)(?![\\p{L}\\p{N}])",
        options: [.caseInsensitive]
    )

    private static func containsMatch(_ regex: NSRegularExpression, _ text: String) -> Bool {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    /// True for a copy recorded in a cinema. [text] is the indexer's own quality
    /// line (Torrentio writes "CAM", "TeleSync", "SCR") and the release name.
    public static func isCinemaCopy(_ text: String) -> Bool { containsMatch(CINEMA, text) }

    /// The same release seeded under several hashes reads the same: the name
    /// ignoring case and punctuation, and the size to the nearest 100 MB.
    public static func releaseKey(_ name: String, _ size: Int?) -> String {
        let firstLine = name.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" || $0 == "\r" || $0 == "\r\n" }).first ?? ""
        let letters = String(String.UnicodeScalarView(String(firstLine).lowercased().unicodeScalars.filter { c in
            // Kotlin's Char.isLetterOrDigit on UTF-16 units: letters and decimal digits in the BMP.
            guard c.value <= 0xFFFF else { return false }
            switch c.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .decimalNumber: return true
            default: return false
            }
        }))
        return letters + "|" + (size.map { String(($0 + 50_000_000) / 100_000_000) } ?? "")
    }

    /// 0 when the release has the film's [original] audio, 1 when it has the
    /// viewer's own audio language [mine], else 2. Languages are two-letter
    /// codes in any case. A release that names no language is taken as English:
    /// the indexers mark only other languages.
    public static func audioGroup(_ languages: [String], _ original: String?, _ mine: String?) -> Int {
        let has = languages.isEmpty ? ["EN"] : languages.map { $0.uppercased() }
        if let original, has.contains(original.uppercased()) { return 0 }
        if let mine, has.contains(mine.uppercased()) { return 1 }
        return 2
    }

    private static let RESOLUTION_RANK = ["2160p": 4, "1080p": 3, "720p": 2, "480p": 1]

    /// 4 for 2160p down to 1 for 480p; 0 for any other or unknown resolution.
    public static func qualityRank(_ resolution: String?) -> Int { resolution.flatMap { RESOLUTION_RANK[$0] } ?? 0 }

    /// True when a release of [resolution] is within [max] (a resolution such as
    /// "1080p"), or there is no limit. An unknown resolution is taken as within.
    public static func withinQuality(_ resolution: String?, _ max: String?) -> Bool {
        max == nil || qualityRank(resolution) <= qualityRank(max)
    }

    // Audio the built-in player can't decode on many TVs: DTS (DTS-HD, DTS-X) and TrueHD.
    private static let HEAVY_AUDIO = try! NSRegularExpression(
        pattern: "(?<![\\p{L}\\p{N}])(dts|truehd)",
        options: [.caseInsensitive]
    )

    /// False when a release carries DTS or TrueHD audio, which many TVs can't
    /// play in the built-in player. [text] is the audio label, the release name
    /// and the file name: an "Atmos" label alone doesn't say which codec.
    public static func builtInAudio(_ text: String) -> Bool { !containsMatch(HEAVY_AUDIO, text) }

    /// The audio languages of a release, as two-letter codes in upper case. A
    /// release that names none is taken as English, as in [audioGroup].
    public static func audioLanguages(_ languages: [String]) -> Set<String> {
        Set(languages.isEmpty ? ["EN"] : languages.map { $0.uppercased() })
    }

    /// Audio languages to offer as filters: the film's [original] language and
    /// the viewer's own [mine] first when any release has them, then the rest
    /// by how many releases have them. Codes in upper case. Ties keep the order
    /// first seen (each release's codes are read in sorted order, since a Swift
    /// `Set` has none).
    public static func audioChoices(_ releases: some Collection<Set<String>>, _ original: String?, _ mine: String?) -> [String] {
        var counts = [String: Int]()
        var seen = [String]()
        for release in releases {
            for code in release.sorted() {
                if counts[code] == nil { seen.append(code) }
                counts[code, default: 0] += 1
            }
        }
        let first = [original?.uppercased(), mine?.uppercased()].compactMap { $0 }.filter { counts[$0] != nil }
        let byCount = seen.enumerated()
            .sorted { (counts[$0.element]!, -$0.offset) > (counts[$1.element]!, -$1.offset) }
            .map(\.element)
        var out = [String]()
        for code in first + byCount where !out.contains(code) { out.append(code) }
        return out
    }

    /// The short list from a list already in order (best quality, then audio
    /// group, then seeders): the first [perQuality] of each quality with enough
    /// seeders. An unknown seeder count passes. Keeps the list's order.
    public static func shortList<T>(
        _ ordered: [T], _ quality: (T) -> String, _ seeders: (T) -> Int?, perQuality: Int = PER_QUALITY
    ) -> [T] {
        var taken = [String: Int]()
        return ordered.filter { item in
            if let s = seeders(item), s < MIN_SEEDERS { return false }
            let q = quality(item)
            let n = taken[q] ?? 0
            if n >= perQuality { return false }
            taken[q] = n + 1
            return true
        }
    }

    /// How many other sources are tried, one after another, when a source won't start.
    public static let FALLBACK_TRIES = 2

    /// The sources to try, in order, when [failed] won't start. From a list already
    /// in order (best first): the same quality first, then lower ones, then higher;
    /// within each, the ones the built-in player can play ([playable]) first. Never
    /// [failed], one [skip] says was tried, or the same release ([release]) again.
    /// At most [max].
    public static func fallbacks<T: Equatable>(
        _ ordered: [T],
        _ failed: T,
        _ rank: (T) -> Int,
        _ playable: (T) -> Bool,
        _ release: (T) -> String,
        skip: (T) -> Bool = { _ in false },
        max: Int = FALLBACK_TRIES
    ) -> [T] {
        let r = rank(failed)
        let gone = release(failed)
        var releases = Set<String>()
        let candidates = ordered.filter { $0 != failed && !skip($0) && release($0) != gone }
            .filter { releases.insert(release($0)).inserted }
        func band(_ item: T) -> Int {
            let q = rank(item)
            return q == r ? 0 : (q < r ? 1 : 2)
        }
        return Array(
            candidates.enumerated()
                .sorted { (band($0.element), playable($0.element) ? 0 : 1, $0.offset) < (band($1.element), playable($1.element) ? 0 : 1, $1.offset) }
                .map(\.element)
                .prefix(max)
        )
    }

    /// The main language of a production country, as Cinemeta names countries,
    /// for when no provider gives the original language. Nil where a country
    /// has several (India, Canada, Belgium, Switzerland).
    public static func countryLanguage(_ country: String?) -> String? {
        guard let country,
              let first = country.split(separator: ",", omittingEmptySubsequences: false).first
        else { return nil }
        return COUNTRIES[first.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()]
    }

    private static let COUNTRIES: [String: String] = [
        "united states": "en", "usa": "en", "united kingdom": "en", "uk": "en", "australia": "en",
        "ireland": "en", "new zealand": "en",
        "france": "fr", "spain": "es", "mexico": "es", "argentina": "es", "colombia": "es", "chile": "es",
        "italy": "it", "germany": "de", "austria": "de", "japan": "ja", "south korea": "ko", "korea": "ko",
        "china": "zh", "hong kong": "zh", "taiwan": "zh", "russia": "ru", "brazil": "pt", "portugal": "pt",
        "denmark": "da", "sweden": "sv", "norway": "no", "finland": "fi", "poland": "pl", "turkey": "tr",
        "thailand": "th", "netherlands": "nl", "iran": "fa", "indonesia": "id",
    ]
}

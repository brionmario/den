// Den's own rule, not from the shared rules: what a file in the viewer's folder is, from its path.

import Foundation

/// The movie or episode a path names: "Dune (2021)/Dune.mkv", "Show/Season 1/Show S01E02.mkv".
public struct FolderName: Sendable, Hashable {
    public var title: String
    public var year: Int?
    public var season: Int?
    public var episode: Int?
    /// An IMDb ID written in the path ("Film {imdb-tt0111161}.mkv"): it settles which title it is.
    public var imdbId: String?

    public init(title: String, year: Int? = nil, season: Int? = nil, episode: Int? = nil, imdbId: String? = nil) {
        self.title = title
        self.year = year
        self.season = season
        self.episode = episode
        self.imdbId = imdbId
    }

    public var kind: Kind { season != nil && episode != nil ? .series : .movie }

    public static func parse(_ path: String) -> FolderName {
        var parts = path.split(separator: "/").map(String.init)
        let file = (parts.popLast() ?? path) as NSString
        let stem = file.deletingPathExtension
        let folders = parts
        let imdb = ([stem] + folders.reversed()).lazy.compactMap { match(#"\b(tt\d{7,})\b"#, $0)?[1] }.first

        // The nearest folder that names something: not "Season 1" or "Specials".
        let named = folders.last { match(seasonFolder, $0) == nil }
        func show(_ before: String) -> (String, Int?) {
            let own = titled(before)
            if !own.0.isEmpty { return own }
            return named.map(titled) ?? ("", nil)
        }

        // "Show S01E02", "Show.1x02".
        for pattern in [#"(?i)(?:^|[ ._\-\[(])S(\d{1,2})[ ._\-]?E(\d{1,3})(?!\d)"#, #"(?i)(?:^|[ ._\-\[(])(\d{1,2})x(\d{2,3})(?!\d)"#] {
            if let m = match(pattern, stem), let s = Int(m[1]), let e = Int(m[2]), let at = range(pattern, stem) {
                let (title, year) = show(String(stem[..<at.lowerBound]))
                return FolderName(title: title.isEmpty ? clean(stem) : title, year: year, season: s, episode: e, imdbId: imdb)
            }
        }
        // "Show/Season 1/02 - Name", "Show/Season 1/Episode 2".
        if let folder = folders.last, let m = match(seasonFolder, folder), let named,
           let e = match(#"(?i)^(?:episode|ep|e)?[ ._\-]*(\d{1,3})(?:[ ._\-]|$)"#, stem).flatMap({ Int($0[1]) }) {
            let (title, year) = titled(named)
            return FolderName(title: title, year: year, season: Int(m[1]) ?? 0, episode: e, imdbId: imdb)
        }

        let own = titled(stem)
        // A folder with a year says more than a file without one: "Heat (1995)/heat-disc1.mkv".
        if own.1 == nil, let folder = folders.last {
            let outer = titled(folder)
            if outer.1 != nil && !outer.0.isEmpty { return FolderName(title: outer.0, year: outer.1, imdbId: imdb) }
        }
        return FolderName(title: own.0.isEmpty ? clean(stem) : own.0, year: own.1, imdbId: imdb)
    }

    private static let seasonFolder = #"(?i)^(?:season|series|s)[ ._\-]*(\d{1,2})$|^specials$"#
    private static let tags = #"(?i)[ ._\-\[(](?:2160p|1080[pi]|720p|576p|480p|4k|uhd|hdr(?:10)?|blu-?ray|b[dr]rip|web-?dl|web-?rip|hdtv|dvd-?rip|dvd|remux|x26[45]|h[ .]?26[45]|hevc|extended|unrated|remastered)(?=[ ._\-\])]|$)"#

    /// The name and year before any release words: "Blade.Runner.2049.2017.1080p" is Blade Runner 2049, 2017.
    private static func titled(_ text: String) -> (String, Int?) {
        var name = text.replacingOccurrences(of: #"[\[{(]?(?:imdb(?:id)?[-=:])?tt\d{7,}[\]})]?"#, with: " ", options: [.regularExpression, .caseInsensitive])
        // A year in brackets is always the year; else the last one that has a name before it.
        for pattern in [#"[(\[]((?:19|20)\d{2})[)\]]"#, #"(?<=[ ._\-])((?:19|20)\d{2})(?=[ ._\-]|$)(?!.*[ ._\-](?:19|20)\d{2}(?:[ ._\-]|$))"#] {
            if let at = range(pattern, name), let m = match(pattern, name), let year = Int(m[1]) {
                let before = clean(String(name[..<at.lowerBound]))
                if !before.isEmpty && year <= 2100 { return (before, year) }
            }
        }
        if let at = range(tags, name) { name = String(name[..<at.lowerBound]) }
        return (clean(name), nil)
    }

    private static func clean(_ text: String) -> String {
        var t = text
        // Dots and underscores stand for spaces in a name that has none of its own.
        if !t.trimmingCharacters(in: .whitespaces).contains(" ") { t = t.replacingOccurrences(of: ".", with: " ") }
        t = t.replacingOccurrences(of: "_", with: " ")
        t = t.replacingOccurrences(of: #"^\s*\[[^\]]*\]"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return t.trimmingCharacters(in: CharacterSet(charactersIn: " -–([{"))
    }

    /// Two names for the same title: case, accents, punctuation and "&" or "and" don't count.
    public static func key(_ name: String) -> String {
        name.replacingOccurrences(of: "&", with: " and ")
            .folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .replacingOccurrences(of: #"['’`]"#, with: "", options: .regularExpression)
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ")
    }

    /**
     * The one title these names can be, or nil. Never a guess: the name must be the
     * same, the year within one of the file's, and with no year there must be only one.
     */
    public static func pick(_ name: FolderName, from found: [TitleRef]) -> TitleRef? {
        let wanted = key(name.title)
        guard !wanted.isEmpty else { return nil }
        let same = found.filter { $0.kind == name.kind && key($0.name) == wanted }
        guard let year = name.year else { return same.count == 1 ? same[0] : nil }
        func off(_ t: TitleRef) -> Int { t.year.flatMap { Int($0.prefix(4)) }.map { abs($0 - year) } ?? .max }
        let near = same.filter { off($0) <= 1 }
        let exact = near.filter { off($0) == 0 }
        if exact.count == 1 { return exact[0] }
        return exact.isEmpty && near.count == 1 ? near[0] : nil
    }

    private static func range(_ pattern: String, _ text: String) -> Range<String.Index>? {
        text.range(of: pattern, options: .regularExpression)
    }

    /// The whole match, then each group ("" when a group took no part).
    private static func match(_ pattern: String, _ text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<m.numberOfRanges).map { i in Range(m.range(at: i), in: text).map { String(text[$0]) } ?? "" }
    }
}

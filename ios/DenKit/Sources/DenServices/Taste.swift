// Ported from android/app/src/main/java/com/brionmario/den/data/Taste.kt at 5570daf.
import Foundation
import DenCore

/** A genre row on Home: the genre and whether it lists shows or movies. */
public struct GenreRow: Hashable, Sendable {
    public let genre: Genre
    public let kind: Kind

    public init(genre: Genre, kind: Kind) {
        self.genre = genre
        self.kind = kind
    }

    public var title: String { "\(genre.label) \(kind == .movie ? "movies" : "shows")" }
}

public extension LibraryData {
    /** The titles in the history, newest first, each once. */
    func historyTitles(limit: Int = 12) -> [TitleRef] {
        var seen = Set<String>()
        var out: [TitleRef] = []
        for e in history where out.count < limit {
            if seen.insert(e.title.id).inserted { out.append(e.title) }
        }
        return out
    }

    /**
     * Home's two genre rows: the genres most watched lately, a newer title counting
     * for more. Drama counts for less, since most titles are dramas. Without enough
     * history the rows are Crime shows and Comedy movies.
     */
    func genreRows(count: Int = 2) -> [GenreRow] {
        var scores: [GenreRow: Double] = [:]
        for (i, title) in historyTitles().enumerated() {
            let weight = 1.0 / (1 + Double(i) * 0.25)
            let ours = (genres[title.id] ?? []).compactMap { name in Genre.allCases.first { $0.name == name } }
                // Only genres the provider has rows for.
                .filter { Genre.rows(title.kind).contains($0) }
            for g in ours {
                scores[GenreRow(genre: g, kind: title.kind), default: 0] += weight * (g == .drama ? 0.3 : 1.0)
            }
        }
        let ordered = scores.sorted { a, b in
            if a.value != b.value { return a.value > b.value }
            return (a.key.genre.name, a.key.kind == .movie ? 0 : 1) < (b.key.genre.name, b.key.kind == .movie ? 0 : 1)
        }.map(\.key)
        var picked: [GenreRow] = []
        for row in ordered + Self.defaultRows where !picked.contains(where: { $0.genre == row.genre }) {
            picked.append(row)
        }
        return Array(picked.prefix(count))
    }

    private static let defaultRows = [
        GenreRow(genre: .crime, kind: .series),
        GenreRow(genre: .comedy, kind: .movie),
        GenreRow(genre: .action, kind: .movie),
    ]
}

// Ported from android/app/src/main/java/com/brionmario/den/data/Suggest.kt at 5570daf.
import Foundation
import DenCore

/** One line in the list under the search field. */
public enum Suggestion: Sendable, Equatable {
    /** A search that led somewhere before; picking it searches it again. */
    case recent(String)
    /** A category's shows or movies; opens its page. */
    case ofCategory(DenCore.Category, Kind)
    case title(TitleRef)
    /** A person's titles (a `Category.person`); opens their page. */
    case person(DenCore.Category)
}

private func norm(_ s: String) -> String {
    s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
}

private func words(_ s: String) -> [String] {
    norm(s).split(whereSeparator: { $0 == " " || $0 == "-" || $0 == ":" || $0 == "&" }).map(String.init)
}

/** Other words people type for a category. */
private let ALIASES: [(DenCore.Category, [String])] = [
    (.ofGenre(.sciFi), ["scifi", "science fiction", "sci fi"]),
    (.ofGenre(.family), ["kids", "children"]),
    (.ofGenre(.animation), ["cartoon", "animated"]),
    (.ofGenre(.documentary), ["documentaries", "docs"]),
    (.ofGenre(.comedy), ["comedies", "funny"]),
    (.ofGenre(.romance), ["romantic", "love"]),
    (.ofGenre(.horror), ["scary"]),
    (.ofRegion(.korean), ["k-drama", "kdrama", "korea"]),
    (.ofRegion(.indian), ["bollywood", "india", "hindi", "tamil", "telugu", "malayalam"]),
    (.ofRegion(.anime), ["japanese"]),
]

private func aliases(_ c: DenCore.Category) -> [String] {
    ALIASES.first { $0.0 == c }?.1 ?? []
}

private let MOVIE_WORDS: Set<String> = ["movie", "movies", "film", "films"]
private let SHOW_WORDS: Set<String> = ["show", "shows", "series", "tv"]

private func dropPrefix(_ s: String, _ p: String) -> String {
    s.hasPrefix(p) ? String(s.dropFirst(p.count)) : s
}

/** How well [name] matches [query]: 0 the same, 1 starts with it, 2 a word starts with it, 3 anything else. */
public func matchTier(_ name: String, _ query: String) -> Int {
    let n = norm(name)
    let q = norm(query)
    if q.isEmpty { return 3 }
    if n == q || dropPrefix(n, "the ") == q { return 0 }
    if n.hasPrefix(q) || dropPrefix(n, "the ").hasPrefix(q) { return 1 }
    if words(n).contains(where: { $0.hasPrefix(q) }) { return 2 }
    return 3
}

/**
 * Movies and shows as one list, best match first: names that are the query, then
 * names that start with it, then the rest; within each, each provider's own order
 * (which counts popularity), shows and movies taking turns. A title with no poster
 * is left out unless it is the very name searched for: those are mostly obscure.
 */
public func mergeResults(_ movies: [TitleRef], _ shows: [TitleRef], query: String) -> [TitleRef] {
    struct Ranked {
        let title: TitleRef
        let position: Int
        let kindOrder: Int
        let tier: Int
    }
    let ranked = movies.enumerated().map { Ranked(title: $0.element, position: $0.offset, kindOrder: 1, tier: min(2, matchTier($0.element.name, query))) } +
        shows.enumerated().map { Ranked(title: $0.element, position: $0.offset, kindOrder: 0, tier: min(2, matchTier($0.element.name, query))) }
    var seen = Set<String>()
    return ranked
        .filter { $0.title.poster != nil || $0.tier == 0 }
        .sorted { ($0.tier, $0.position, $0.kindOrder) < ($1.tier, $1.position, $1.kindOrder) }
        .map(\.title)
        .filter { seen.insert($0.id).inserted }
}

/**
 * The categories [query] names, with the kinds it asks for: "crime" gives Crime
 * shows and movies, "crime mov" Crime movies only. [kinds] gives what each can list,
 * in the order to suggest them.
 */
public func categoriesFor(_ query: String, kinds: [(DenCore.Category, [Kind])]) -> [Suggestion] {
    let all = words(query)
    guard let last = all.last else { return [] }
    // A last word that is the start of "movies" or "shows" (three letters at least) picks the kind.
    var pick: Kind?
    if all.count > 1 && last.count >= 3 && MOVIE_WORDS.contains(where: { $0.hasPrefix(last) }) {
        pick = .movie
    } else if all.count > 1 && last.count >= 2 && SHOW_WORDS.contains(where: { $0.hasPrefix(last) }) {
        pick = .series
    }
    let rest = (pick != nil ? Array(all.dropLast()) : all).joined(separator: " ")
    if rest.count < 2 { return [] }
    func named(_ c: DenCore.Category) -> Bool {
        // Any word of the name itself, but only the start of an alias ("drama" isn't Korean for "k-drama").
        let names: [String] = [c.label] + aliases(c)
        if names.contains(where: { norm($0).hasPrefix(rest) }) { return true }
        return rest.count >= 3 && words(c.label).contains { $0.hasPrefix(rest) }
    }
    var out: [Suggestion] = []
    for (c, ks) in kinds where named(c) {
        for k in ks where pick == nil || k == pick { out.append(.ofCategory(c, k)) }
    }
    return out
}

/**
 * The list under the search field. Before typing: the recent searches. While typing: matching
 * recent searches, then categories and people (which the results beside it can't show),
 * then the best titles.
 */
public func suggestions(
    _ query: String,
    recent: [String],
    kinds: [(DenCore.Category, [Kind])],
    titles: [TitleRef],
    people: [DenCore.Category],
    max: Int = 8
) -> [Suggestion] {
    let q = norm(query)
    if q.count < 2 { return recent.prefix(max).map { .recent($0) } }
    var out: [Suggestion] = []
    out += recent.filter { norm($0) != q && norm($0).hasPrefix(q) }.prefix(2).map { Suggestion.recent($0) }
    out += categoriesFor(query, kinds: kinds).prefix(2)
    out += people.filter { matchTier($0.label, query) <= 2 }.prefix(2).map { Suggestion.person($0) }
    out += titles.filter { matchTier($0.name, query) <= 2 }.prefix(3).map { Suggestion.title($0) }
    return Array(out.prefix(max))
}

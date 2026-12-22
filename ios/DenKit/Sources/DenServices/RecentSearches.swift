// Ported from android/app/src/main/java/com/brionmario/den/data/RecentSearches.kt at 5570daf.
import Foundation
import Perception

/** The last few searches that led somewhere, newest first. The profile's other devices have them too. */
public final class RecentSearches: Perceptible, @unchecked Sendable {
    private let file: URL?
    private let storage: Locked<[String]>
    private let registrar = PerceptionRegistrar()
    /** Whether searches are kept, and whether they show. */
    private let limits = Locked((keep: true, show: true))

    /** What the owner lets this profile keep, and whether it shows now. Nothing kept is deleted by it. */
    public func limit(keep: Bool, show: Bool) {
        guard limits.current != (keep, show) else { return }
        registrar.withMutation(of: self, keyPath: \.state) { limits.withLock { $0 = (keep, show) } }
    }

    /** [dir] nil keeps them in memory only. */
    public init(dir: URL?) {
        file = dir?.appendingPathComponent("recent_searches.json")
        var list: [String] = []
        if let file, let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode([String].self, from: data) {
            list = Array(saved.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.prefix(Self.MAX))
        }
        storage = Locked(list)
    }

    public var state: [String] {
        registrar.access(self, keyPath: \.state)
        let l = limits.current
        return l.keep && l.show ? storage.current : []
    }

    public func add(_ query: String) {
        let q = String(query.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ").prefix(200))
        if q.count < 2 || !limits.current.keep { return }
        save(Self.remember(storage.current, q))
    }

    public func clear() { save([]) }

    /** All that is kept, also what doesn't show. */
    var everything: [String] { storage.current }
    private let changed = Locked(0)
    /** Goes up with each change. */
    var revision: Int { changed.current }
    func take(_ list: [String]) { save(list) }

    private func save(_ list: [String]) {
        registrar.withMutation(of: self, keyPath: \.state) {
            storage.withLock { $0 = list }
        }
        changed.withLock { $0 += 1 }
        if let file, let data = try? JSONEncoder().encode(list) {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }
    }

    public static let MAX = 8

    /** [query] moved to the front, a different-case copy dropped, at most [MAX]. */
    public static func remember(_ list: [String], _ query: String) -> [String] {
        Array(([query] + list.filter { $0.caseInsensitiveCompare(query) != .orderedSame }).prefix(MAX))
    }
}

@available(iOS 17, macOS 14, *)
extension RecentSearches: Observable {}

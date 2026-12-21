// Ported from android/app/src/main/java/com/brionmario/den/data/BoundedCache.kt at 5570daf.
import Foundation

/**
 * An in-memory cache that keeps the [max] entries used last, so a long session
 * of browsing doesn't hold every title it passed over. Safe to share between threads.
 */
public final class BoundedCache<K: Hashable, V>: @unchecked Sendable {
    private final class Node {
        let key: K
        var value: V
        var newer: Node?
        weak var older: Node?
        init(key: K, value: V) {
            self.key = key
            self.value = value
        }
    }

    private let max: Int
    private var map: [K: Node] = [:]
    /** Least recently used; `oldest.newer` leads towards [newest]. */
    private var oldest: Node?
    private var newest: Node?
    private let lock = NSLock()

    public init(max: Int) {
        self.max = max
    }

    private func unlink(_ n: Node) {
        if let o = n.older { o.newer = n.newer } else { oldest = n.newer }
        if let w = n.newer { w.older = n.older } else { newest = n.older }
        n.newer = nil
        n.older = nil
    }

    private func append(_ n: Node) {
        n.older = newest
        newest?.newer = n
        newest = n
        if oldest == nil { oldest = n }
    }

    private func touch(_ n: Node) {
        guard newest !== n else { return }
        unlink(n)
        append(n)
    }

    private func put(_ key: K, _ value: V) {
        if let n = map[key] {
            n.value = value
            touch(n)
        } else {
            let n = Node(key: key, value: value)
            map[key] = n
            append(n)
            while map.count > max, let o = oldest {
                unlink(o)
                map[o.key] = nil
            }
        }
    }

    public subscript(key: K) -> V? {
        get {
            lock.lock()
            defer { lock.unlock() }
            guard let n = map[key] else { return nil }
            touch(n)
            return n.value
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            if let newValue {
                put(key, newValue)
            } else if let n = map.removeValue(forKey: key) {
                unlink(n)
            }
        }
    }

    public func containsKey(_ key: K) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return map[key] != nil
    }

    /** The cached value, else [make]'s, kept. [make] runs while the cache is locked, so keep it short. */
    public func getOrPut(_ key: K, _ make: () -> V) -> V {
        lock.lock()
        defer { lock.unlock() }
        if let n = map[key] {
            touch(n)
            return n.value
        }
        let v = make()
        put(key, v)
        return v
    }

    public var size: Int {
        lock.lock()
        defer { lock.unlock() }
        return map.count
    }
}

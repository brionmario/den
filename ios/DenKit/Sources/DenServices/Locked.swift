// iOS support code for the port: a lock around a value, and an async mutex.
import Foundation

/** A value behind a lock, safe to share between threads. Keep the work inside [withLock] short. */
public final class Locked<Value>: @unchecked Sendable {
    private var value: Value
    private let lock = NSLock()

    public init(_ value: Value) {
        self.value = value
    }

    @discardableResult
    public func withLock<T>(_ body: (inout Value) throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body(&value)
    }

    public var current: Value {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

/** A mutex for async code: one holder at a time, others wait in order (kotlinx Mutex). */
public actor AsyncMutex {
    private var held = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    public init() {}

    public func lock() async {
        if !held {
            held = true
            return
        }
        await withCheckedContinuation { waiters.append($0) }
    }

    public func unlock() {
        if waiters.isEmpty {
            held = false
        } else {
            waiters.removeFirst().resume()
        }
    }

    public func withLock<T: Sendable>(_ body: @Sendable () async throws -> T) async rethrows -> T {
        await lock()
        do {
            let result = try await body()
            unlock()
            return result
        } catch {
            unlock()
            throw error
        }
    }
}

/** Milliseconds since boot, for cache ages (Android's elapsedRealtime). */
func uptimeMs() -> Int {
    Int(ProcessInfo.processInfo.systemUptime * 1000)
}

/** Milliseconds since 1970 (System.currentTimeMillis). */
func wallMs() -> Int {
    Int(Date().timeIntervalSince1970 * 1000)
}

// Ported from android/.../model/Release.kt at 5570daf.

import Foundation

/// Release dates as the providers give them: Cinemeta `released`
/// (`2026-12-18T00:00:00.000Z`), TMDB `release_date` / `first_air_date`
/// (`2026-12-18`). Days are compared as `yyyy-MM-dd` text.
public enum Release {
    /// The `yyyy-MM-dd` part of [raw], or nil when it isn't a date.
    public static func date(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let day = Array(raw.unicodeScalars.prefix(10))
        guard day.count == 10 else { return nil }
        for (i, c) in day.enumerated() {
            let ok = (i == 4 || i == 7) ? c == "-" : (c.value >= 0x30 && c.value <= 0x39)
            if !ok { return nil }
        }
        return day.string
    }

    /// Today on this device, as `yyyy-MM-dd`.
    public static func today(_ nowMs: Int = Int(Date().timeIntervalSince1970 * 1000)) -> String {
        // Every poster asks when it first shows; the answer changes once a day.
        todayCache.withLock { cache in
            if let (at, day) = cache, nowMs - at >= 0 && nowMs - at < TODAY_KEPT_MS { return day }
            let day = formatter("yyyy-MM-dd", "en_US_POSIX", TimeZone.current)
                .string(from: Date(timeIntervalSince1970: Double(nowMs) / 1000))
            cache = (nowMs, day)
            return day
        }
    }

    private static let todayCache = Locked<(Int, String)?>(nil)
    private static let TODAY_KEPT_MS = 60_000

    /// True when the title comes out after [today]: its date is later, or it has
    /// no date and its year is a later one. Such a title has no sources yet.
    public static func notOutYet(_ title: TitleRef, _ today: String) -> Bool {
        if let d = date(title.released) { return d > today }
        guard let year = title.year.flatMap({ Int(String($0.prefix(4))) }) else { return false }
        guard let thisYear = Int(String(today.prefix(4))) else { return false }
        return year > thisYear
    }

    /// "18 Dec" for a date this year or next, short enough for a poster badge.
    public static func shortDay(_ raw: String?) -> String? { format(raw, "d MMM") }

    /// "18 Dec 2026".
    public static func fullDay(_ raw: String?) -> String? { format(raw, "d MMM yyyy") }

    private static func format(_ raw: String?, _ pattern: String) -> String? {
        guard let day = date(raw) else { return nil }
        let utc = TimeZone(identifier: "UTC")!
        let parser = formatter("yyyy-MM-dd", "en_US_POSIX", utc)
        parser.isLenient = false
        guard let parsed = parser.date(from: day), parser.string(from: parsed) == day else { return nil }
        return formatter(pattern, "en_GB", utc).string(from: parsed)
    }

    private static func formatter(_ pattern: String, _ locale: String, _ zone: TimeZone) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: locale)
        f.timeZone = zone
        f.dateFormat = pattern
        return f
    }
}

/// A value behind a lock, for the few caches the rules keep.
final class Locked<Value>: @unchecked Sendable {
    private var value: Value
    private let lock = NSLock()

    init(_ value: Value) { self.value = value }

    func withLock<T>(_ body: (inout Value) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body(&value)
    }
}

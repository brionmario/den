import Foundation

/// How far subtitles are moved, in milliseconds: later when above 0, earlier when below.
/// In steps of a quarter of a second, up to 30 s. The rules and words are those of
/// SubtitleTiming.kt and subtitles.ts: change the three together.
public enum SubtitleTiming {
    public static let step = 250
    public static let most = 30_000

    /// `ms` moved by `steps`, kept in range.
    public static func move(_ ms: Int, _ steps: Int) -> Int { min(max(ms + steps * step, -most), most) }

    /// "On time", "0.5 s later" or "1.25 s earlier".
    public static func label(_ ms: Int) -> String {
        if ms == 0 { return "On time" }
        return String(format: "%g s ", locale: Locale(identifier: "en_US_POSIX"), Double(abs(ms)) / 1000) + (ms > 0 ? "later" : "earlier")
    }
}

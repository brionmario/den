// Ported from android/.../model/Skip.kt at 5570daf.

import Foundation

/// A part of a video that can be skipped.
public enum SegmentKind: String, Sendable, Hashable, CaseIterable {
    case intro = "Intro"
    case recap = "Recap"
    case credits = "Credits"

    public var skipLabel: String {
        switch self {
        case .intro: "Skip intro"
        case .recap: "Skip recap"
        case .credits: "Skip credits"
        }
    }

    public var doneLabel: String {
        switch self {
        case .intro: "Intro skipped"
        case .recap: "Recap skipped"
        case .credits: "Credits skipped"
        }
    }

    public var watchLabel: String {
        switch self {
        case .intro: "Watch intro"
        case .recap: "Watch recap"
        case .credits: "Watch credits"
        }
    }
}

/// Where a segment starts and ends in the video, in milliseconds.
public struct Segment: Sendable, Hashable {
    public var kind: SegmentKind
    public var startMs: Int
    public var endMs: Int

    public init(kind: SegmentKind, startMs: Int, endMs: Int) {
        self.kind = kind
        self.startMs = startMs
        self.endMs = endMs
    }
}

/// Which skip times fit the file being played. The times come from a shared
/// list and may have been taken from a different cut of the episode, so only
/// plausible ones are kept: inside the video, intros and recaps in its first
/// half, credits in its last [CREDITS_WITHIN_MS] and second half.
public enum SkipRule {
    public static let CREDITS_WITHIN_MS = 15 * 60_000

    /// Shorter than this, a segment isn't worth a button.
    private static let MIN_LENGTH_MS = 5_000

    /// The button goes away this long before the segment ends: too late to be worth pressing.
    public static let END_MARGIN_MS = 1_500

    public static func usable(_ segments: [Segment], _ durationMs: Int) -> [Segment] {
        if durationMs <= 0 { return [] }
        let kept: [Segment] = segments.compactMap { s in
            if s.startMs < 0 || s.startMs >= durationMs { return nil }
            let end = min(s.endMs, durationMs)
            if end - s.startMs < MIN_LENGTH_MS { return nil }
            let fits = switch s.kind {
            case .intro, .recap: end <= durationMs / 2
            case .credits: s.startMs >= durationMs / 2 && durationMs - s.startMs <= CREDITS_WITHIN_MS
            }
            guard fits else { return nil }
            var copy = s
            copy.endMs = end
            return copy
        }
        return kept.enumerated().sorted { ($0.element.startMs, $0.offset) < ($1.element.startMs, $1.offset) }.map(\.element)
    }

    /// The segment playing at [positionMs], if a skip button belongs on screen.
    public static func activeAt(_ usable: [Segment], _ positionMs: Int) -> Segment? {
        usable.first { s in
            guard positionMs >= s.startMs else { return false }
            // Credits run to the end of the file, so they stay active through it.
            return s.kind == .credits || positionMs < s.endMs - END_MARGIN_MS
        }
    }

    /// The next position after [positionMs] where [activeAt] may change, or nil if none.
    public static func nextChange(_ usable: [Segment], _ positionMs: Int) -> Int? {
        usable.flatMap { s in s.kind == .credits ? [s.startMs] : [s.startMs, s.endMs - END_MARGIN_MS] }
            .filter { $0 > positionMs }
            .min()
    }
}

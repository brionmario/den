import Foundation

/** What a profile chooses, on top of the theme. The first is what a new one starts with. */
public enum Accent: String, CaseIterable, Codable, Sendable {
    case ink, violet, aurora, velvet, ember

    public var label: String { rawValue.capitalized }
}

/** A theme says what the app looks like in each accent. There is one so far, and nobody chooses it. */
public enum AppTheme: CaseIterable, Sendable {
    case `default`

    public func colors(_ accent: Accent) -> ThemeColors {
        switch (self, accent) {
        case (.default, .ink): ThemeColors(background: 0x08080A, wall: 0x4A4A52, mid: 0x8C8C95, accent: 0xFFFFFF, deep: 0x3A3A40, text: 0xF7F7F8)
        case (.default, .violet): ThemeColors(background: 0x08080B, wall: 0x3B3480, mid: 0x8175E8, accent: 0xC5BDFB, deep: 0x4A3FB0, text: 0xF2F0F8)
        case (.default, .aurora): ThemeColors(background: 0x060D17, wall: 0x14506A, mid: 0x2FA59A, accent: 0xB9F5B0, deep: 0x14506A, text: 0xEFFAF6)
        case (.default, .velvet): ThemeColors(background: 0x10040A, wall: 0x5E1230, mid: 0xB8224F, accent: 0xFFB3B4, deep: 0x9A1B42, text: 0xFFF0EF)
        case (.default, .ember): ThemeColors(background: 0x0D0908, wall: 0x54231C, mid: 0xD5482B, accent: 0xFF9E6B, deep: 0xA8331B, text: 0xFFF1E8)
        }
    }
}

/**
 * A theme in one accent, as 0xRRGGBB values. Six are chosen by hand; the surfaces, lines and
 * quieter text are mixed from them, so a new accent is one line above.
 */
public struct ThemeColors: Sendable, Equatable {
    public let background: UInt32
    /** The accent's own colour at its darkest; surfaces are the background with some of it. */
    public let wall: UInt32
    /** The strong colour: the logo's bar and switches. */
    public let mid: UInt32
    /** Choices, progress and main buttons. Light, with dark text on it. */
    public let accent: UInt32
    /** The accent for marks on white. */
    public let deep: UInt32
    public let text: UInt32

    public var onAccent: UInt32 { background }
    public var muted: UInt32 { Self.mix(text, background, 0.36) }
    public var panel: UInt32 { Self.mix(background, wall, 0.2) }
    public var surface: UInt32 { Self.mix(background, wall, 0.3) }
    public var raised: UInt32 { Self.mix(background, wall, 0.35) }
    public var surfaceHigh: UInt32 { Self.mix(background, wall, 0.45) }
    public var accentWash: UInt32 { Self.mix(background, wall, 0.55) }
    public var hairline: UInt32 { Self.mix(background, wall, 0.5) }
    public var outline: UInt32 { Self.mix(background, wall, 0.7) }

    /** [a] with [amount] (0 to 1) of [b] in it. */
    public static func mix(_ a: UInt32, _ b: UInt32, _ amount: Double) -> UInt32 {
        [16, 8, 0].reduce(UInt32(0)) { out, shift in
            let x = Double((a >> shift) & 0xFF), y = Double((b >> shift) & 0xFF)
            return out | UInt32((x + (y - x) * amount).rounded()) << shift
        }
    }
}

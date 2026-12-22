import Foundation

/** The app's colour themes. The raw value is what Settings saves. */
public enum AppTheme: String, CaseIterable, Codable, Sendable {
    case ink, dusk, seventies, velvet, midnight, aurora, ember, pine, citrus, violet, popcorn

    /** The accents a new profile chooses from; Edit profile and Settings have every theme. */
    public static let accents: [AppTheme] = [.ink, .violet, .aurora, .velvet, .ember]

    public var label: String { rawValue.capitalized }

    public var help: String {
        switch self {
        case .dusk: "Purple sky, last light"
        case .seventies: "Burnt orange and brown"
        case .velvet: "Cinema seats and curtains"
        case .midnight: "Navy with a warm window"
        case .aurora: "Teal and pale green"
        case .ember: "Coals in the dark"
        case .pine: "Forest green and lamplight"
        case .citrus: "Bright, hard to miss"
        case .violet: "Lavender on near black"
        case .popcorn: "Deep red and cream"
        case .ink: "Black and white"
        }
    }

    public var colors: ThemeColors {
        switch self {
        case .dusk: ThemeColors(background: 0x0E091F, wall: 0x4A2C7A, mid: 0xC2578F, accent: 0xFFC27A, deep: 0x8E3468, text: 0xFBF0FF)
        case .seventies: ThemeColors(background: 0x140A06, wall: 0x8A3B1C, mid: 0xE0812B, accent: 0xFFC56B, deep: 0x8A3B1C, text: 0xFFF3DC)
        case .velvet: ThemeColors(background: 0x10040A, wall: 0x5E1230, mid: 0xB8224F, accent: 0xFFB3B4, deep: 0x9A1B42, text: 0xFFF0EF)
        case .midnight: ThemeColors(background: 0x060A1C, wall: 0x23306B, mid: 0x4F6BD8, accent: 0xFFE3A3, deep: 0x3347A8, text: 0xF0F3FF)
        case .aurora: ThemeColors(background: 0x060D17, wall: 0x14506A, mid: 0x2FA59A, accent: 0xB9F5B0, deep: 0x14506A, text: 0xEFFAF6)
        case .ember: ThemeColors(background: 0x0D0908, wall: 0x54231C, mid: 0xD5482B, accent: 0xFF9E6B, deep: 0xA8331B, text: 0xFFF1E8)
        case .pine: ThemeColors(background: 0x07110E, wall: 0x2A5243, mid: 0x6E8F63, accent: 0xFFE2A0, deep: 0x2A5243, text: 0xF1F5EF)
        case .citrus: ThemeColors(background: 0x0C0E05, wall: 0x4A5412, mid: 0x9DB01E, accent: 0xE6F75C, deep: 0x4A5412, text: 0xFAFDE8)
        case .violet: ThemeColors(background: 0x08080B, wall: 0x3B3480, mid: 0x8175E8, accent: 0xC5BDFB, deep: 0x4A3FB0, text: 0xF2F0F8)
        case .popcorn: ThemeColors(background: 0x170507, wall: 0x7A1A22, mid: 0xDE4A44, accent: 0xFFE3B8, deep: 0xB81824, text: 0xFFF6E0)
        case .ink: ThemeColors(background: 0x08080A, wall: 0x4A4A52, mid: 0x8C8C95, accent: 0xFFFFFF, deep: 0x3A3A40, text: 0xF7F7F8)
        }
    }
}

/**
 * A theme as 0xRRGGBB values. Six are chosen by hand; the surfaces, lines and
 * quieter text are mixed from them, so a new theme is one line above.
 */
public struct ThemeColors: Sendable, Equatable {
    public let background: UInt32
    /** The theme's own colour at its darkest; surfaces are the background with some of it. */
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

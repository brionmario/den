import KinemaServices
import Observation
import SwiftUI

/// The colours of the theme chosen in Settings. Views that use one are drawn again when the theme
/// changes, because each reads `current`. The values are in KinemaServices/AppTheme.swift.
@MainActor
enum Palette {
    @Observable
    final class Current {
        var colors = AppTheme.dusk.colors
    }

    static let current = Current()

    private static func color(_ key: KeyPath<ThemeColors, UInt32>) -> Color { Color(hex: current.colors[keyPath: key]) }

    static var background: Color { color(\.background) }
    static var surface: Color { color(\.surface) }
    static var surfaceHigh: Color { color(\.surfaceHigh) }
    static var text: Color { color(\.text) }
    static var muted: Color { color(\.muted) }
    /// Choices, progress and main buttons, with `onAccent` text on it.
    static var accent: Color { color(\.accent) }
    static var onAccent: Color { color(\.onAccent) }
    /// The accent for marks on a white fill.
    static var accentOnLight: Color { color(\.deep) }
    /// A faint wash behind accent text.
    static var accentWash: Color { color(\.accentWash) }
    /// The theme's strong colour: the logo's bar, and switches, whose white knob would be lost on the accent.
    static var mid: Color { color(\.mid) }
    static var track: Color { color(\.wall) }
    /// A panel on the background (settings detail).
    static var panel: Color { color(\.panel) }
    /// A card inside a panel.
    static var raised: Color { color(\.raised) }
    static var outline: Color { color(\.outline) }
    static var hairline: Color { color(\.hairline) }
    static let error = Color(hex: 0xFF8A80)
    static let ok = Color(hex: 0x7BD88F)
}

/// Shared gaps: the same kind of thing is spaced the same on every screen.
@MainActor
enum Spacing {
    /// Between buttons, chips and tabs in a row, and between rows of chips.
    static let buttons: CGFloat = 12
    /// The page's side margin: the system's own on a phone, so rows line up with the large titles.
    static let page: CGFloat = UIDevice.current.userInterfaceIdiom == .phone ? 20 : 28
    /// Between cards in a row.
    static let cards: CGFloat = 14
    /// Between sections of a page.
    static let section: CGFloat = 28
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

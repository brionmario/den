import SwiftUI

/// Filora's Midnight Violet, shared with the TV app (android/.../ui/Theme.kt).
/// Surfaces stay dark and neutral; violet marks choices, progress and primary actions.
enum Palette {
    static let background = Color(hex: 0x08080B)
    static let surface = Color(hex: 0x1C1D27)
    static let surfaceHigh = Color(hex: 0x252633)
    static let text = Color(hex: 0xF2F0F8)
    static let muted = Color(hex: 0x92929F)
    static let accent = Color(hex: 0x8175E8)
    static let onAccent = Color(hex: 0x101116)
    /// Lavender, for violet text and marks that must stand out on dark surfaces.
    static let accentHigh = Color(hex: 0xC5BDFB)
    /// Violet that reads on a white or lavender fill.
    static let accentOnLight = Color(hex: 0x4A3FB0)
    /// A faint violet wash behind accent text.
    static let accentWash = Color(hex: 0x26233F)
    static let error = Color(hex: 0xFF8A80)
    static let ok = Color(hex: 0x7BD88F)
    /// A panel on the background (settings detail).
    static let panel = Color(hex: 0x16171F)
    /// A card inside a panel.
    static let raised = Color(hex: 0x20212C)
    static let outline = Color(hex: 0x30313D)
    static let hairline = Color(hex: 0x282934)
}

/// Shared gaps: the same kind of thing is spaced the same on every screen.
enum Spacing {
    /// Between buttons, chips and tabs in a row, and between rows of chips.
    static let buttons: CGFloat = 12
    /// The page's side margin.
    static let page: CGFloat = 28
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

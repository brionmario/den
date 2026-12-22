package com.brionmario.den.data

/** The colour themes, the same as on iPhone and iPad (ios/.../AppTheme.swift). */
enum class AppTheme(val label: String, val help: String, val colors: ThemeColors) {
    Ink("Ink", "Black and white", ThemeColors(0x08080A, 0x4A4A52, 0x8C8C95, 0xFFFFFF, 0xF7F7F8)),
    Dusk("Dusk", "Purple sky, last light", ThemeColors(0x0E091F, 0x4A2C7A, 0xC2578F, 0xFFC27A, 0xFBF0FF)),
    Seventies("Seventies", "Burnt orange and brown", ThemeColors(0x140A06, 0x8A3B1C, 0xE0812B, 0xFFC56B, 0xFFF3DC)),
    Velvet("Velvet", "Cinema seats and curtains", ThemeColors(0x10040A, 0x5E1230, 0xB8224F, 0xFFB3B4, 0xFFF0EF)),
    Midnight("Midnight", "Navy with a warm window", ThemeColors(0x060A1C, 0x23306B, 0x4F6BD8, 0xFFE3A3, 0xF0F3FF)),
    Aurora("Aurora", "Teal and pale green", ThemeColors(0x060D17, 0x14506A, 0x2FA59A, 0xB9F5B0, 0xEFFAF6)),
    Ember("Ember", "Coals in the dark", ThemeColors(0x0D0908, 0x54231C, 0xD5482B, 0xFF9E6B, 0xFFF1E8)),
    Pine("Pine", "Forest green and lamplight", ThemeColors(0x07110E, 0x2A5243, 0x6E8F63, 0xFFE2A0, 0xF1F5EF)),
    Citrus("Citrus", "Bright, hard to miss", ThemeColors(0x0C0E05, 0x4A5412, 0x9DB01E, 0xE6F75C, 0xFAFDE8)),
    Violet("Violet", "Lavender on near black", ThemeColors(0x08080B, 0x3B3480, 0x8175E8, 0xC5BDFB, 0xF2F0F8)),
    Popcorn("Popcorn", "Deep red and cream", ThemeColors(0x170507, 0x7A1A22, 0xDE4A44, 0xFFE3B8, 0xFFF6E0)),
    ;

    companion object {
        /** The accents a new profile chooses from; Edit profile and Settings have every theme. */
        val accents = listOf(Ink, Violet, Aurora, Velvet, Ember)
    }
}

/**
 * A theme as 0xRRGGBB values. Five are chosen by hand; the surfaces, lines and quieter
 * text are mixed from them, so a new theme is one line above.
 */
data class ThemeColors(
    val background: Int,
    /** The theme's own colour at its darkest: tonal buttons and chosen items, with [text] on it. */
    val wall: Int,
    /** The strong colour: the logo's bar. */
    val mid: Int,
    /** Main buttons and progress. Light, with [background] as the text on it. */
    val accent: Int,
    val text: Int,
) {
    val muted get() = mix(text, background, 0.36)
    val surface get() = mix(background, wall, 0.3)
    val surfaceHigh get() = mix(background, wall, 0.45)
    val accentWash get() = mix(background, wall, 0.55)
    /** Lines between things. */
    val hairline get() = mix(background, wall, 0.7)
    /** The edge of a chip or a field, strong enough to show where it can be tapped. */
    val outline get() = mix(background, text, 0.5)

    companion object {
        /** [a] with [amount] (0 to 1) of [b] in it. */
        fun mix(a: Int, b: Int, amount: Double): Int = listOf(16, 8, 0).fold(0) { out, shift ->
            val x = (a shr shift) and 0xFF
            val y = (b shr shift) and 0xFF
            out or (Math.round(x + (y - x) * amount).toInt() shl shift)
        }
    }
}

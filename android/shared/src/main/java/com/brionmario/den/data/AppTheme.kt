package com.brionmario.den.data

/** What a profile chooses, on top of the theme. The first is what a new one starts with. */
enum class Accent { Ink, Violet, Aurora, Velvet, Ember }

/**
 * A theme says what the app looks like in each accent, the same as on iPhone and iPad (ios/.../AppTheme.swift).
 * There is one so far, and nobody chooses it.
 */
enum class AppTheme(private val accents: Map<Accent, ThemeColors>) {
    Default(
        mapOf(
            Accent.Ink to ThemeColors(0x08080A, 0x4A4A52, 0x8C8C95, 0xFFFFFF, 0xF7F7F8),
            Accent.Violet to ThemeColors(0x08080B, 0x3B3480, 0x8175E8, 0xC5BDFB, 0xF2F0F8),
            Accent.Aurora to ThemeColors(0x060D17, 0x14506A, 0x2FA59A, 0xB9F5B0, 0xEFFAF6),
            Accent.Velvet to ThemeColors(0x10040A, 0x5E1230, 0xB8224F, 0xFFB3B4, 0xFFF0EF),
            Accent.Ember to ThemeColors(0x0D0908, 0x54231C, 0xD5482B, 0xFF9E6B, 0xFFF1E8),
        ),
    ),
    ;

    fun colors(accent: Accent): ThemeColors = accents.getValue(accent)
}

/**
 * A theme in one accent, as 0xRRGGBB values. Five are chosen by hand; the surfaces, lines and quieter
 * text are mixed from them, so a new accent is one line above.
 */
data class ThemeColors(
    val background: Int,
    /** The accent's own colour at its darkest: tonal buttons and chosen items, with [text] on it. */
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

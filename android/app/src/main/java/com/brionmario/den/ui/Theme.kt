package com.brionmario.den.ui

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.darkColorScheme
import com.brionmario.den.data.Accent
import com.brionmario.den.data.AppTheme
import com.brionmario.den.data.ThemeColors
import com.brionmario.den.drawings.solid

/**
 * The theme's colours in the profile's accent; anything that reads one is drawn again when they change. The values
 * are in shared/.../AppTheme.kt. White marks what the D-pad is on, in every accent; the accent marks choices,
 * progress and main buttons at rest, so the two stay apart.
 */
object Palette {
    var colors: ThemeColors by mutableStateOf(AppTheme.Default.colors(Accent.Ink))
    private val c get() = colors
    private fun raise(amount: Double) = solid(ThemeColors.mix(c.background, c.wall, amount))

    val background get() = solid(c.background)
    val surface get() = solid(c.surface)
    val surfaceHigh get() = raise(0.52)
    val text get() = solid(c.text)
    val muted get() = solid(c.muted)
    /** Ink's is white, which is what focus looks like here, so it is a light grey instead. */
    val accent get() = solid(if (c.accent == 0xFFFFFF) ThemeColors.mix(c.accent, c.background, 0.24) else c.accent)
    /** Small bright accents that never sit beside focus. */
    val accentHigh get() = solid(c.accent)
    val onAccent get() = solid(c.background)
    /** What the D-pad is on: a white fill with dark content. */
    val focus = Color.White
    val onFocus get() = solid(c.background)
    /** The accent on the [focus] fill. */
    val accentOnFocus get() = solid(c.wall)
    /** A faint wash behind accent text. */
    val accentWash get() = solid(c.accentWash)
    val error = Color(0xFFFF8A80)
    val ok = Color(0xFF7BD88F)
    /** A panel on the background (settings detail). */
    val panel get() = raise(0.17)
    /** A card inside a panel. */
    val raised get() = raise(0.35)
    val outline get() = raise(0.94)
    val hairline get() = solid(c.hairline)
}

/**
 * Shared gaps: the same kind of thing is spaced the same on every screen.
 * Use these instead of a number in a new row of buttons or chips.
 */
object Spacing {
    /**
     * Between buttons, chips and tabs in a row, and between rows of chips.
     * A focused one grows by [FOCUS_GROWTH], which leaves most of this clear.
     */
    val buttons = 16.dp
}

@Composable
fun DenTheme(content: @Composable () -> Unit) {
    MaterialTheme(
        colorScheme = darkColorScheme(
            primary = Palette.accent,
            onPrimary = Palette.onAccent,
            secondary = Palette.accent,
            onSecondary = Palette.onAccent,
            // The selected tab, while focus is elsewhere.
            primaryContainer = Palette.surfaceHigh,
            onPrimaryContainer = Palette.text,
            secondaryContainer = Palette.surfaceHigh,
            onSecondaryContainer = Palette.text,
            background = Palette.background,
            onBackground = Palette.text,
            surface = Palette.surface,
            onSurface = Palette.text,
            surfaceVariant = Palette.surfaceHigh,
            onSurfaceVariant = Palette.muted,
            error = Palette.error,
            // The library fills focused surfaces and list items with the inverse colours.
            inverseSurface = Palette.focus,
            inverseOnSurface = Palette.onFocus,
            border = Palette.focus,
            borderVariant = Palette.surfaceHigh,
        ),
        content = content,
    )
}

package com.brionmario.den.ui

import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.darkColorScheme

/** Den's Midnight Violet. Surfaces stay dark and neutral; violet marks focus, choices and primary actions. */
object Palette {
    val background = Color(0xFF101116)
    val surface = Color(0xFF1C1D27)
    val surfaceHigh = Color(0xFF252633)
    val text = Color(0xFFF2F0F8)
    val muted = Color(0xFF92929F)
    val accent = Color(0xFF8175E8)
    val onAccent = Color(0xFF101116)
    /** Lavender: the focus fill and violet text that must read on a light fill. */
    val accentHigh = Color(0xFFC5BDFB)
    /** What the D-pad is on: a lavender fill with dark content. */
    val focus = accentHigh
    val onFocus = Color(0xFF101116)
    /** Violet that reads on the [focus] fill. */
    val accentOnFocus = Color(0xFF4A3FB0)
    /** A faint violet wash behind accent text. */
    val accentWash = Color(0xFF26233F)
    val error = Color(0xFFFF8A80)
    val ok = Color(0xFF7BD88F)
    /** A panel on the background (settings detail). */
    val panel = Color(0xFF16171F)
    /** A card inside a panel. */
    val raised = Color(0xFF20212C)
    val outline = Color(0xFF30313D)
    val hairline = Color(0xFF282934)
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

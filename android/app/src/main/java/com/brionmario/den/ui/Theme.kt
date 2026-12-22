package com.brionmario.den.ui

import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.darkColorScheme

/** Den's Ink, the look every app starts with. White marks what the D-pad is on; a light grey marks choices, progress and main buttons at rest, so the two stay apart. */
object Palette {
    val background = Color(0xFF08080A)
    val surface = Color(0xFF1C1C20)
    val surfaceHigh = Color(0xFF2A2A2F)
    val text = Color(0xFFF7F7F8)
    val muted = Color(0xFFA9A9AE)
    val accent = Color(0xFFC4C4CA)
    val onAccent = Color(0xFF08080A)
    /** White: the focus fill. */
    val accentHigh = Color(0xFFFFFFFF)
    /** What the D-pad is on: a white fill with dark content. */
    val focus = accentHigh
    val onFocus = Color(0xFF08080A)
    /** The accent on the [focus] fill. */
    val accentOnFocus = Color(0xFF3A3A40)
    /** A faint wash behind accent text. */
    val accentWash = Color(0xFF2C2C32)
    val error = Color(0xFFFF8A80)
    val ok = Color(0xFF7BD88F)
    /** A panel on the background (settings detail). */
    val panel = Color(0xFF131316)
    /** A card inside a panel. */
    val raised = Color(0xFF1F1F23)
    val outline = Color(0xFF46464D)
    val hairline = Color(0xFF36363C)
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

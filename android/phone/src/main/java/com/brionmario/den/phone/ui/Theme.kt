package com.brionmario.den.phone.ui

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import com.brionmario.den.data.Accent
import com.brionmario.den.data.AppTheme
import com.brionmario.den.data.ThemeColors

/**
 * The theme's colours in the profile's accent. Anything that reads one is drawn again when
 * they change. The values are in shared/.../AppTheme.kt.
 */
object Palette {
    var colors: ThemeColors by mutableStateOf(AppTheme.Default.colors(Accent.Ink))
    private val c get() = colors

    val background get() = solid(c.background)
    val surface get() = solid(c.surface)
    val surfaceHigh get() = solid(c.surfaceHigh)
    val text get() = solid(c.text)
    val muted get() = solid(c.muted)
    /** Main buttons and progress, with [onAccent] on it. */
    val accent get() = solid(c.accent)
    val onAccent get() = solid(c.background)
    /** Text and icons in the accent. */
    val accentHigh get() = solid(c.accent)
    /** Tonal buttons and chosen items, with [text] on it. */
    val tonal get() = solid(c.wall)
    /** A faint wash behind the row in use. */
    val accentWash get() = solid(c.accentWash)
    /** The logo's bar. */
    val mid get() = solid(c.mid)
    /** Lines between things. */
    val outline get() = solid(c.hairline)
    /** The edge of a chip or field. */
    val edge get() = solid(c.outline)
    val error = Color(0xFFFF8A80)
    val ok = Color(0xFF7BD88F)
}

/** 0xRRGGBB as an opaque colour. */
fun solid(rgb: Int) = Color(0xFF000000 or rgb.toLong())

/** One set of gaps for every screen. */
object Spacing {
    /** Left and right edge of a page. */
    val page = 16.dp
    /** Between buttons, chips and cards in a row. */
    val buttons = 8.dp
    /** Between sections of a page. */
    val section = 24.dp
}

/** Material 3 in the theme's colours. Screens use its parts as they are, so the app looks at home on Android. */
@Composable
fun PhoneTheme(content: @Composable () -> Unit) {
    MaterialTheme(
        colorScheme = darkColorScheme(
            primary = Palette.accent,
            onPrimary = Palette.onAccent,
            primaryContainer = Palette.tonal,
            onPrimaryContainer = Palette.text,
            secondary = Palette.accent,
            onSecondary = Palette.onAccent,
            secondaryContainer = Palette.tonal,
            onSecondaryContainer = Palette.text,
            tertiary = Palette.mid,
            background = Palette.background,
            onBackground = Palette.text,
            surface = Palette.background,
            onSurface = Palette.text,
            surfaceVariant = Palette.surfaceHigh,
            onSurfaceVariant = Palette.muted,
            surfaceContainerLowest = Palette.background,
            surfaceContainerLow = Palette.surface,
            surfaceContainer = Palette.surface,
            surfaceContainerHigh = Palette.surfaceHigh,
            surfaceContainerHighest = Palette.surfaceHigh,
            outline = Palette.edge,
            outlineVariant = Palette.outline,
            error = Palette.error,
        ),
        content = content,
    )
}

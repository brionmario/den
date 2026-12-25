package com.brionmario.den.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.tv.material3.DenseListItem
import androidx.tv.material3.Icon
import androidx.tv.material3.ListItemDefaults
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import com.brionmario.den.R
import androidx.compose.foundation.focusable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.text.style.TextAlign
import com.brionmario.den.core.Speed
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.ui.BiasAlignment
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.StrokeCap
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.FilterChip
import com.brionmario.den.core.Subtitle
import com.brionmario.den.core.SubtitleTiming
import com.brionmario.den.core.languageName
import com.brionmario.den.sound.NIGHT_MODE_HELP

/** A row in the track panel. `key` is the player track's ID, or null for "Off". */
class TrackRow(val key: Long?, val primary: String, val detail: String?, val selected: Boolean)

/** The list key of the Off row, whose track key is null. */
private const val OFF_KEY = -1L

/** Shade from the right so the panel reads over any picture. */
@Composable
private fun RightShade(content: @Composable () -> Unit) {
    Box(
        Modifier
            .fillMaxSize()
            .background(
                Brush.horizontalGradient(
                    0.3f to Color.Transparent,
                    0.55f to Color.Black.copy(alpha = 0.85f),
                    1f to Color.Black.copy(alpha = 0.94f),
                ),
            ),
        contentAlignment = Alignment.CenterEnd,
    ) { content() }
}

/**
 * Audio and subtitles in two centred columns over the dimmed picture. OK picks
 * a track and the panel stays open, so both can be set; Back closes it.
 */
@Composable
fun TracksPanel(
    header: String,
    subtitles: List<TrackRow>,
    audio: List<TrackRow>,
    styleLabel: String,
    firstFocus: FocusRequester,
    onSubtitle: (Long?) -> Unit,
    onAudio: (Long) -> Unit,
    night: Boolean,
    /** Why night mode does nothing for this sound. */
    nightNote: String?,
    onNight: () -> Unit,
    onSearch: () -> Unit,
    /** How far the subtitles are moved, or null while they are off. */
    timingLabel: String?,
    onTiming: () -> Unit,
    onStyle: () -> Unit,
) {
    Box(Modifier.fillMaxSize().background(Color(0xDB08090C))) {
        Column(
            Modifier.fillMaxSize().padding(top = 40.dp, bottom = 24.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(24.dp),
        ) {
            Text(header, style = MaterialTheme.typography.bodyMedium, color = Palette.muted, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Row(horizontalArrangement = Arrangement.spacedBy(56.dp)) {
                Column(Modifier.width(320.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("Audio", style = MaterialTheme.typography.titleLarge, color = Palette.text, modifier = Modifier.padding(start = 16.dp))
                    if (audio.isEmpty()) {
                        Text("No audio tracks this TV can play.", style = MaterialTheme.typography.bodyMedium, color = Palette.muted, modifier = Modifier.padding(start = 16.dp))
                    }
                    LazyColumn(verticalArrangement = Arrangement.spacedBy(2.dp), contentPadding = PaddingValues(vertical = 4.dp)) {
                        itemsIndexed(audio, key = { _, row -> row.key ?: OFF_KEY }) { _, row -> Choice(row, Modifier) { row.key?.let(onAudio) } }
                        if (audio.isNotEmpty()) {
                            item { PanelLine() }
                            item { PanelRow(R.drawable.ic_night, "Night mode", if (night) "On  ·  OK to switch" else "Off  ·  OK to switch", Modifier, onNight) }
                            item {
                                Text(nightNote ?: NIGHT_MODE_HELP, style = MaterialTheme.typography.bodySmall, color = Palette.muted, modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp))
                            }
                        }
                    }
                }
                Column(Modifier.width(320.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("Subtitles", style = MaterialTheme.typography.titleLarge, color = Palette.text, modifier = Modifier.padding(start = 16.dp))
                    val focusAt = subtitles.indexOfFirst { it.selected }.coerceAtLeast(0)
                    // Start scrolled to the chosen row, so it is composed and can take focus.
                    val list = rememberLazyListState(initialFirstVisibleItemIndex = focusAt)
                    LazyColumn(state = list, verticalArrangement = Arrangement.spacedBy(2.dp), contentPadding = PaddingValues(vertical = 4.dp)) {
                        itemsIndexed(subtitles, key = { _, row -> row.key ?: OFF_KEY }) { i, row ->
                            Choice(row, if (i == focusAt) Modifier.focusRequester(firstFocus) else Modifier) { onSubtitle(row.key) }
                        }
                        item { PanelLine() }
                        item { PanelRow(R.drawable.ic_search, "Find more online", "OpenSubtitles", Modifier, onSearch) }
                        if (timingLabel != null) item { PanelRow(R.drawable.ic_history, "Timing", timingLabel, Modifier, onTiming) }
                        item { PanelRow(R.drawable.ic_captions, "Style", styleLabel, Modifier, onStyle) }
                    }
                }
            }
        }
    }
}

@Composable
private fun PanelLine() {
    Box(Modifier.padding(horizontal = 16.dp, vertical = 6.dp).fillMaxWidth().height(1.dp).background(Color(0xFF2A2D35)))
}

@Composable
private fun Choice(row: TrackRow, modifier: Modifier, onClick: () -> Unit) {
    PanelRow(if (row.selected) R.drawable.ic_check else null, row.primary, row.detail, modifier, onClick)
}

@Composable
internal fun PanelRow(icon: Int?, primary: String, detail: String?, modifier: Modifier, onClick: () -> Unit) {
    DenseListItem(
        selected = false,
        onClick = onClick,
        modifier = modifier.fillMaxWidth(),
        leadingContent = {
            Box(Modifier.size(20.dp)) {
                if (icon != null) Icon(painterResource(icon), contentDescription = null, modifier = Modifier.size(20.dp))
            }
        },
        headlineContent = { Text(primary, maxLines = 1, overflow = TextOverflow.Ellipsis) },
        supportingContent = detail?.let { { Text(it, maxLines = 1, overflow = TextOverflow.Ellipsis) } },
        shape = ListItemDefaults.shape(RoundedCornerShape(8.dp)),
        colors = ListItemDefaults.colors(
            containerColor = Color.Transparent,
            contentColor = Palette.text,
            focusedContainerColor = Palette.focus,
            focusedContentColor = Palette.onFocus,
        ),
        scale = ListItemDefaults.scale(focusedScale = 1f),
    )
}

/** "Normal" at 1×, otherwise "1.05×". */
internal fun speedLabel(speed: Float): String = Speed.label(speed)

/**
 * Playback speed on the right over the picture: the speed, where it sits between 0.25× and 2×,
 * and quick choices under it. On the speed, Left/Right step by 0.05 and OK closes; Down
 * reaches the choices, which pick and close. Back closes.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun SpeedPanel(speed: Float, note: String?, firstFocus: FocusRequester, onStep: (Float) -> Unit, onPick: (Float) -> Unit, onDone: () -> Unit) {
    RightShade {
        Column(
            Modifier.fillMaxHeight().width(404.dp).padding(top = 40.dp, bottom = 32.dp, end = 48.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            Row(verticalAlignment = Alignment.Bottom) {
                Text("Playback speed", style = MaterialTheme.typography.titleLarge, color = Palette.text, modifier = Modifier.weight(1f))
                if (note == null) Text("Sound keeps its pitch", style = MaterialTheme.typography.bodySmall, color = Palette.muted)
            }
            if (note != null) Text(note, style = MaterialTheme.typography.bodyMedium, color = Palette.muted)
            Stepper(
                speedLabel(speed), "Slower", "Faster", speed > Speed.MIN, speed < Speed.MAX,
                Modifier.focusRequester(firstFocus), { onStep(Speed.step(speed, it)) }, onDone,
            )
            SpeedScale(speed)
            Text("◀ ▶ slower or faster by 0.05  ·  ▼ quick choices", style = MaterialTheme.typography.bodySmall, color = Palette.muted)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Speed.choices.forEach { s ->
                    FilterChip(
                        selected = Speed.label(s) == Speed.label(speed),
                        onClick = { onPick(s) },
                        colors = chipColors(),
                        scale = chipScale(),
                    ) { Text(speedLabel(s), maxLines = 1) }
                }
            }
        }
    }
}

/**
 * How far the subtitles are moved, small in the top corner so the picture and the subtitles stay in view.
 * Left and Right move them by a quarter of a second, OK closes, and Down reaches Reset.
 */
@Composable
fun TimingPanel(ms: Int, firstFocus: FocusRequester, onStep: (Int) -> Unit, onDone: () -> Unit) {
    Box(Modifier.fillMaxSize().padding(top = 40.dp, end = 48.dp), contentAlignment = Alignment.TopEnd) {
        Column(
            Modifier.width(356.dp).background(Palette.panel.copy(alpha = 0.94f), RoundedCornerShape(14.dp)).padding(20.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Text("Subtitle timing", style = MaterialTheme.typography.titleLarge, color = Palette.text)
            Stepper(
                SubtitleTiming.label(ms), "Earlier", "Later", ms > -SubtitleTiming.MOST_MS, ms < SubtitleTiming.MOST_MS,
                Modifier.focusRequester(firstFocus), { onStep(SubtitleTiming.move(ms, it)) }, onDone,
            )
            Text("◀ earlier  ·  ▶ later  ·  OK when they match", style = MaterialTheme.typography.bodySmall, color = Palette.muted)
            OutlinedButton(onClick = { onStep(0) }) { Text("Reset") }
        }
    }
}

/** A value between − and +. Focused, Left and Right step it and OK closes the panel. */
@Composable
private fun Stepper(
    label: String,
    less: String,
    more: String,
    canLess: Boolean,
    canMore: Boolean,
    modifier: Modifier,
    onStep: (Int) -> Unit,
    onDone: () -> Unit,
) {
    var focused by remember { mutableStateOf(false) }
    val content = if (focused) Palette.onFocus else Palette.text
    Row(
        modifier
            .fillMaxWidth()
            .height(56.dp)
            .background(if (focused) Palette.focus else Color.White.copy(alpha = 0.08f), RoundedCornerShape(12.dp))
            .onFocusChanged { focused = it.isFocused }
            .onKeyEvent { event ->
                if (event.type != KeyEventType.KeyDown) return@onKeyEvent false
                when (event.key) {
                    Key.DirectionLeft -> { onStep(-1); true }
                    Key.DirectionRight -> { onStep(1); true }
                    Key.DirectionCenter, Key.Enter, Key.NumPadEnter -> { onDone(); true }
                    else -> false
                }
            }
            .focusable()
            .padding(horizontal = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        StepMark(R.drawable.ic_remove, less, content, enabled = canLess)
        Text(label, style = MaterialTheme.typography.titleLarge, color = content, textAlign = TextAlign.Center, modifier = Modifier.weight(1f))
        StepMark(R.drawable.ic_add, more, content, enabled = canMore)
    }
}

@Composable
private fun StepMark(icon: Int, label: String, tint: Color, enabled: Boolean) {
    Box(Modifier.size(36.dp).background(tint.copy(alpha = 0.1f), CircleShape), contentAlignment = Alignment.Center) {
        Icon(painterResource(icon), contentDescription = label, tint = if (enabled) tint else tint.copy(alpha = 0.3f), modifier = Modifier.size(18.dp))
    }
}

/** Where the speed sits between the slowest and fastest, marked at 0.5×, Normal and 1.5×. */
@Composable
private fun SpeedScale(speed: Float) {
    fun at(s: Float) = (s - Speed.MIN) / (Speed.MAX - Speed.MIN)
    Column(Modifier.fillMaxWidth().padding(horizontal = 6.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Canvas(Modifier.fillMaxWidth().height(16.dp)) {
            val mid = size.height / 2
            val track = 6.dp.toPx()
            val x = size.width * at(speed)
            drawLine(Color.White.copy(alpha = 0.18f), Offset(0f, mid), Offset(size.width, mid), track, StrokeCap.Round)
            drawLine(Palette.accent, Offset(0f, mid), Offset(x, mid), track, StrokeCap.Round)
            listOf(0.5f, 1f, 1.5f).forEach { s ->
                val mx = size.width * at(s)
                drawLine(Color.White.copy(alpha = 0.45f), Offset(mx, mid - 5.dp.toPx()), Offset(mx, mid + 5.dp.toPx()), 2.dp.toPx())
            }
            drawCircle(Palette.text, 8.dp.toPx(), Offset(x, mid))
        }
        Box(Modifier.fillMaxWidth()) {
            Text("0.25×", style = MaterialTheme.typography.labelSmall, color = Palette.muted, modifier = Modifier.align(Alignment.CenterStart))
            Text("Normal", style = MaterialTheme.typography.labelSmall, color = Palette.text, modifier = Modifier.align(BiasAlignment(at(1f) * 2 - 1, 0f)))
            Text("2×", style = MaterialTheme.typography.labelSmall, color = Palette.muted, modifier = Modifier.align(Alignment.CenterEnd))
        }
    }
}

sealed interface SubtitleSearch {
    data object Searching : SubtitleSearch
    data class Failed(val message: String, val settings: Boolean = false) : SubtitleSearch
    data class Found(val results: List<Subtitle>, val downloading: ULong? = null, val error: String? = null) : SubtitleSearch
}

/** OpenSubtitles results for what is playing, best first. OK downloads and shows one. */
@Composable
fun SubtitleSearchPanel(
    what: String,
    languages: String,
    state: SubtitleSearch,
    firstFocus: FocusRequester,
    onPick: (Subtitle) -> Unit,
    onRetry: () -> Unit,
    onBack: () -> Unit,
) {
    RightShade {
        Column(
            Modifier.fillMaxHeight().fillMaxWidth(0.5f).padding(top = 40.dp, bottom = 32.dp, end = 48.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Text("Subtitles for $what", style = MaterialTheme.typography.titleMedium, color = Palette.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text("From OpenSubtitles in $languages", style = MaterialTheme.typography.bodySmall, color = Palette.muted)
            when (state) {
                SubtitleSearch.Searching -> Text("Searching…", style = MaterialTheme.typography.bodyMedium, color = Palette.text)
                is SubtitleSearch.Failed -> {
                    Text(state.message, style = MaterialTheme.typography.bodyMedium, color = Palette.error)
                    Row(horizontalArrangement = Arrangement.spacedBy(Spacing.buttons)) {
                        if (!state.settings) {
                            OutlinedButton(onClick = onRetry, modifier = Modifier.focusRequester(firstFocus)) { Text("Try again") }
                            OutlinedButton(onClick = onBack) { Text("Back") }
                        } else {
                            OutlinedButton(onClick = onBack, modifier = Modifier.focusRequester(firstFocus)) { Text("Back") }
                        }
                    }
                }
                is SubtitleSearch.Found -> {
                    state.error?.let { Text(it, style = MaterialTheme.typography.bodyMedium, color = Palette.error) }
                    if (state.results.isEmpty()) {
                        Text("No subtitles found in these languages. Add languages in Settings › Subtitles and audio.", style = MaterialTheme.typography.bodyMedium, color = Palette.text)
                        OutlinedButton(onClick = onBack, modifier = Modifier.focusRequester(firstFocus)) { Text("Back") }
                    }
                    LazyColumn(verticalArrangement = Arrangement.spacedBy(2.dp), contentPadding = PaddingValues(vertical = 4.dp)) {
                        itemsIndexed(state.results, key = { _, s -> s.fileId.toLong() }) { i, s ->
                            val busy = state.downloading == s.fileId
                            PanelRow(
                                icon = null,
                                primary = resultTitle(s),
                                detail = if (busy) "Downloading…" else resultDetail(s),
                                modifier = if (i == 0) Modifier.focusRequester(firstFocus) else Modifier,
                            ) { if (state.downloading == null) onPick(s) }
                        }
                    }
                }
            }
        }
    }
}

private fun resultTitle(s: Subtitle): String {
    val parts = mutableListOf(languageName(s.language) ?: s.language.uppercase())
    if (s.hearingImpaired) parts += "SDH"
    if (s.foreignPartsOnly) parts += "Foreign parts only"
    if (s.moviehashMatch) parts += "Matches this file"
    return parts.joinToString(" · ")
}

private fun resultDetail(s: Subtitle): String {
    val parts = mutableListOf<String>()
    s.release.trim().ifEmpty { s.fileName }?.let { parts += it }
    if (s.aiTranslated) parts += "AI translated"
    parts += when {
        s.downloadCount >= 1_000_000u -> "${s.downloadCount / 1_000_000u}M downloads"
        s.downloadCount >= 1_000u -> "${s.downloadCount / 1_000u}k downloads"
        else -> "${s.downloadCount} downloads"
    }
    return parts.joinToString(" · ")
}

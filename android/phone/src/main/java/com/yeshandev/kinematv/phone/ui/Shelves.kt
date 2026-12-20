package com.yeshandev.kinematv.phone.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.FilledTonalIconButton
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import coil3.compose.AsyncImage
import com.yeshandev.kinematv.data.LibraryData
import com.yeshandev.kinematv.data.resumePoint
import com.yeshandev.kinematv.data.timeLeft
import com.yeshandev.kinematv.model.Kind
import com.yeshandev.kinematv.model.Release
import com.yeshandev.kinematv.model.TitleRef
import com.yeshandev.kinematv.phone.PhoneApp
import com.yeshandev.kinematv.phone.R

/** An opacity read while drawing, so a moving card isn't composed again for each step. */
internal fun Modifier.alphaBy(value: () -> Float): Modifier = graphicsLayer { alpha = value().coerceIn(0f, 1f) }

/** A title's wide picture, or its poster when there is none. Lists carry only posters, so this asks for the title once. */
@Composable
internal fun Backdrop(app: PhoneApp, title: TitleRef, modifier: Modifier = Modifier) {
    var picture by remember(title.id) { mutableStateOf(app.catalog.knownDetail(title)?.background) }
    LaunchedEffect(title.id) { if (picture == null) picture = quietly { app.catalog.detail(title) }?.background ?: title.poster }
    AsyncImage(model = picture, contentDescription = null, contentScale = ContentScale.Crop, modifier = modifier.fillMaxSize())
}

/** Whether Play can start [title] at once: a film that is out, or a show left partway. Otherwise its page has the episodes. */
internal fun playable(app: PhoneApp, title: TitleRef, library: LibraryData): Boolean =
    (title.imdbId != null || app.folder.title(title.id) != null) && !Release.notOutYet(title, Release.today()) && (title.kind == Kind.Movie || library.resumePoint(title.id) != null)

/** What was left partway: one tap on a card carries on. Nothing when there is none. */
@Composable
internal fun ContinueShelf(app: PhoneApp, open: (TitleRef) -> Unit, play: (TitleRef) -> Unit) {
    val library by app.library.state.collectAsState()
    val titles = remember(library) { app.library.continueWatching(library) }
    var removing by remember { mutableStateOf<TitleRef?>(null) }
    if (titles.isNotEmpty()) Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        SectionTitle("Continue watching")
        LazyRow(contentPadding = PaddingValues(horizontal = Spacing.page), horizontalArrangement = Arrangement.spacedBy(Spacing.buttons)) {
            items(titles, key = { it.id }) { t -> ContinueCard(app, t, library, onPlay = { play(t) }, onInfo = { open(t) }, onRemove = { removing = t }) }
        }
    }
    removing?.let { title ->
        AlertDialog(
            onDismissRequest = { removing = null },
            title = { Text("Remove ${title.name}?") },
            text = { Text("It leaves Continue watching but keeps its place and watched episodes. Playing it brings it back.") },
            confirmButton = { TextButton(onClick = { app.library.hideFromContinue(title.id); removing = null }) { Text("Remove") } },
            dismissButton = { TextButton(onClick = { removing = null }) { Text("Keep it") } },
        )
    }
}

@Composable
private fun ContinueCard(app: PhoneApp, title: TitleRef, library: LibraryData, onPlay: () -> Unit, onInfo: () -> Unit, onRemove: () -> Unit) {
    val at = library.resumePoint(title.id)
    var menu by remember { mutableStateOf(false) }
    Card(onClick = onPlay, colors = CardDefaults.cardColors(containerColor = Palette.surfaceHigh, contentColor = Palette.text), modifier = Modifier.width(252.dp)) {
        Box(Modifier.fillMaxWidth().aspectRatio(16f / 9f).background(Palette.surface), contentAlignment = Alignment.Center) {
            Backdrop(app, title)
            FilledTonalIconButton(onClick = onPlay, modifier = Modifier.clearAndSetSemantics {}) { AppIcon(R.drawable.ic_play, contentDescription = null) }
        }
        Box(Modifier.fillMaxWidth().height(4.dp).background(Palette.tonal)) {
            Box(Modifier.fillMaxWidth(at?.fraction ?: 0f).height(4.dp).background(Palette.accent))
        }
        Row(Modifier.padding(start = 16.dp, top = 4.dp, bottom = 4.dp), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(title.name, style = MaterialTheme.typography.titleSmall, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(listOfNotNull(at?.episodeLabel, at?.leftMs?.let(::timeLeft)).joinToString(" \u00b7 "), style = MaterialTheme.typography.bodySmall, color = Palette.muted, maxLines = 1)
            }
            Box {
                IconButton(onClick = { menu = true }) { AppIcon(R.drawable.ic_more, contentDescription = "More for ${title.name}") }
                DropdownMenu(expanded = menu, onDismissRequest = { menu = false }, containerColor = Palette.surfaceHigh) {
                    DropdownMenuItem(text = { Text("About and episodes".takeIf { title.kind == Kind.Series } ?: "About") }, leadingIcon = { AppIcon(R.drawable.ic_info, null) }, onClick = { menu = false; onInfo() })
                    DropdownMenuItem(text = { Text("Remove from this row") }, leadingIcon = { AppIcon(R.drawable.ic_close, null) }, onClick = { menu = false; onRemove() })
                }
            }
        }
    }
}

/** Ten posters, each beside its place in the list. */
@Composable
internal fun RankedShelf(title: String, items: List<TitleRef>, open: (TitleRef) -> Unit, info: (TitleRef) -> PosterInfo) {
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        SectionTitle(title)
        LazyRow(contentPadding = PaddingValues(horizontal = Spacing.page), horizontalArrangement = Arrangement.spacedBy(Spacing.buttons)) {
            itemsIndexed(items.take(10), key = { _, t -> t.id }) { i, t ->
                // Room for the part of the number that shows; "10" needs more.
                val number = if (i == 9) 92.dp else 52.dp
                Box(Modifier.width(number + POSTER_WIDTH).height(POSTER_WIDTH * 1.5f)) {
                    Numeral(i + 1, 132.dp, Modifier.align(Alignment.BottomStart).offset(x = (-4).dp, y = 24.dp))
                    PosterCard(t, onClick = { open(t) }, modifier = Modifier.width(POSTER_WIDTH).align(Alignment.TopEnd), info = info(t), words = false, place = i + 1)
                }
            }
        }
    }
}

/** A large number in outline. Filled over a line twice as wide, so strokes that cross inside a digit don't show. */
@Composable
private fun Numeral(number: Int, height: Dp, modifier: Modifier) {
    val density = LocalDensity.current
    val style = TextStyle(fontSize = with(density) { height.toSp() }, lineHeight = with(density) { height.toSp() }, fontWeight = FontWeight.Bold, letterSpacing = with(density) { (-8).dp.toSp() })
    Box(modifier.clearAndSetSemantics {}) {
        Text("$number", style = style.copy(drawStyle = Stroke(with(density) { 4.dp.toPx() })), color = Palette.accent, softWrap = false, maxLines = 1)
        Text("$number", style = style, color = Palette.background, softWrap = false, maxLines = 1)
    }
}

/** A title on a line of its own: its wide picture, its name, and one button: play it, or save it when it can't start at once. */
@Composable
internal fun TitleRow(app: PhoneApp, title: TitleRef, library: LibraryData, open: () -> Unit, play: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().clip(MaterialTheme.shapes.medium).clickable(onClickLabel = "Open ${title.name}", onClick = open),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Box(Modifier.width(136.dp).aspectRatio(16f / 9f).clip(MaterialTheme.shapes.medium).background(Palette.surfaceHigh)) { Backdrop(app, title) }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title.name, style = MaterialTheme.typography.titleSmall, color = Palette.text, maxLines = 2, overflow = TextOverflow.Ellipsis)
            Text(listOfNotNull(title.year, if (title.kind == Kind.Movie) "Movie" else "Show").joinToString(" \u00b7 "), style = MaterialTheme.typography.bodySmall, color = Palette.muted, maxLines = 1)
        }
        if (playable(app, title, library)) {
            FilledTonalIconButton(onClick = play) { AppIcon(R.drawable.ic_play, contentDescription = "Play ${title.name}") }
        } else {
            val saved = library.titles.any { it.title.id == title.id }
            FilledTonalIconButton(onClick = { app.library.toggle(title) }) {
                AppIcon(if (saved) R.drawable.ic_check else R.drawable.ic_add, contentDescription = if (saved) "Remove ${title.name} from watchlist" else "Add ${title.name} to watchlist")
            }
        }
    }
}

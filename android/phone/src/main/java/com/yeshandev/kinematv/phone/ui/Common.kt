package com.yeshandev.kinematv.phone.ui

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import coil3.compose.AsyncImage
import com.yeshandev.kinematv.data.LibraryData
import com.yeshandev.kinematv.data.continuePoint
import com.yeshandev.kinematv.data.episodeLabel
import com.yeshandev.kinematv.data.lastPlayed
import com.yeshandev.kinematv.data.releasedRecently
import com.yeshandev.kinematv.data.resumePoint
import com.yeshandev.kinematv.data.timeLeft
import com.yeshandev.kinematv.model.Genre
import com.yeshandev.kinematv.model.Kind
import com.yeshandev.kinematv.model.Listing
import com.yeshandev.kinematv.model.Page
import com.yeshandev.kinematv.model.Release
import com.yeshandev.kinematv.model.TitleDetail
import com.yeshandev.kinematv.model.TitleRef
import com.yeshandev.kinematv.phone.PhoneApp
import com.yeshandev.kinematv.phone.R
import kotlinx.coroutines.CancellationException

/** What a poster shows besides its picture: a progress bar, a corner badge, the line under the name. */
data class PosterInfo(val progress: Float? = null, val badge: String? = null, val caption: String? = null, val highlight: Boolean = false)

/** The width of a poster in a row; grids size theirs to the screen. */
val POSTER_WIDTH = 112.dp

/**
 * A 2:3 poster; the name shows when there is no picture. Under it the name, then
 * [PosterInfo.caption], else the year and the list's score ("2019 · IMDb 8.5").
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun PosterCard(
    title: TitleRef,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    info: PosterInfo = PosterInfo(),
    onLongClick: (() -> Unit)? = null,
    /** The name and the line under it. Rows leave them out: the poster says it, and a screen reader still does. */
    words: Boolean = true,
    /** Its place in a Top 10, for a screen reader. */
    place: Int? = null,
) {
    val outOn = remember(title.released, title.year) {
        if (Release.notOutYet(title, Release.today())) Release.shortDay(title.released) ?: title.year?.take(4) else null
    }
    val badgeText = info.badge ?: outOn
    val dateBadge = info.badge == null && outOn != null
    Column(
        modifier
            .clip(RoundedCornerShape(8.dp))
            .combinedClickable(onClick = onClick, onLongClick = onLongClick, onClickLabel = "Open ${title.name}")
            .then(if (words) Modifier else Modifier.clearAndSetSemantics {
                contentDescription = listOfNotNull(place?.let { "Number $it" }, title.name, badgeText, info.caption).joinToString(", ")
                onClick("Open ${title.name}") { onClick(); true }
            }),
    ) {
        Box(
            Modifier
                .fillMaxWidth()
                .aspectRatio(2f / 3f)
                .clip(RoundedCornerShape(8.dp))
                .background(Palette.surfaceHigh),
        ) {
            Text(
                title.name,
                modifier = Modifier.align(Alignment.Center).padding(8.dp),
                style = MaterialTheme.typography.labelLarge,
                color = Palette.muted,
                textAlign = TextAlign.Center,
                maxLines = 4,
                overflow = TextOverflow.Ellipsis,
            )
            if (title.poster != null) {
                AsyncImage(model = title.poster, contentDescription = null, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
            }
            badgeText?.let { badge ->
                Text(
                    badge,
                    style = MaterialTheme.typography.labelSmall,
                    color = when {
                        info.highlight -> Palette.onAccent
                        dateBadge -> Palette.accentHigh
                        else -> Palette.text
                    },
                    maxLines = 1,
                    modifier = Modifier
                        .align(Alignment.TopStart)
                        .padding(6.dp)
                        .background(if (info.highlight) Palette.accent else Palette.background.copy(alpha = 0.85f), RoundedCornerShape(4.dp))
                        .padding(horizontal = 6.dp, vertical = 2.dp),
                )
            }
            val progress = info.progress
            if (progress != null && progress > 0f) {
                Box(Modifier.align(Alignment.BottomStart).fillMaxWidth().height(4.dp).background(Palette.background.copy(alpha = 0.75f))) {
                    Box(Modifier.fillMaxWidth(progress.coerceIn(0f, 1f)).height(4.dp).background(Palette.accent))
                }
            }
        }
        if (!words) return@Column
        Spacer(Modifier.height(6.dp))
        Text(title.name, style = MaterialTheme.typography.bodySmall, color = Palette.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Text(
            info.caption ?: outOn?.let { comingCaption(title, it) } ?: listOfNotNull(title.year, title.score?.label).joinToString(" · "),
            style = MaterialTheme.typography.labelSmall,
            color = Palette.muted,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

/** "In cinemas 18 Dec" for a film, "Starts 18 Dec" for a show, "Coming 2027" with only a year. */
private fun comingCaption(title: TitleRef, on: String): String = when {
    on.length == 4 -> "Coming $on"
    title.kind == Kind.Movie -> "In cinemas $on"
    else -> "Starts $on"
}

@Composable
fun SectionTitle(text: String, modifier: Modifier = Modifier, onMore: (() -> Unit)? = null) {
    Row(
        modifier.fillMaxWidth().then(if (onMore != null) Modifier.clickable(onClickLabel = "See all", onClick = onMore).heightIn(min = 48.dp) else Modifier).padding(horizontal = Spacing.page),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(text, style = MaterialTheme.typography.titleMedium, color = Palette.text, modifier = Modifier.weight(1f))
        if (onMore != null) AppIcon(R.drawable.ic_chevron_right, contentDescription = null, tint = Palette.muted)
    }
}

/** A titled row of posters that scrolls sideways. */
@Composable
fun Shelf(
    title: String,
    items: List<TitleRef>,
    open: (TitleRef) -> Unit,
    info: (TitleRef) -> PosterInfo = { PosterInfo() },
    onMore: (() -> Unit)? = null,
) {
    Column(verticalArrangement = Arrangement.spacedBy(if (onMore != null) 0.dp else 12.dp)) {
        SectionTitle(title, onMore = onMore)
        LazyRow(
            contentPadding = PaddingValues(horizontal = Spacing.page),
            horizontalArrangement = Arrangement.spacedBy(Spacing.buttons),
        ) {
            items(items, key = { it.id }) { t ->
                PosterCard(t, onClick = { open(t) }, modifier = Modifier.width(POSTER_WIDTH), info = info(t), words = false)
            }
        }
    }
}

/**
 * A row from the catalog: Popular (with a genre or not), or a ready-made list such as
 * Trending. Drawn from the in-memory cache on the first frame when it can.
 */
@Composable
fun CatalogShelf(
    app: PhoneApp,
    title: String,
    kind: Kind,
    genre: Genre?,
    open: (TitleRef) -> Unit,
    exclude: Set<String> = emptySet(),
    onLoaded: (List<TitleRef>) -> Unit = {},
    listing: Listing? = null,
    /** The first ten, numbered. */
    ranked: Boolean = false,
) {
    val prefs by app.settings.state.collectAsState()
    val library by app.library.state.collectAsState()
    val tmdbRefused by app.catalog.tmdbRefused.collectAsState()
    // A list no active provider offers is left out, not filled with something else.
    val source = remember(prefs.providers, tmdbRefused, listing) { listing?.let { app.catalog.listingSource(it) } }
    if (listing != null && source == null) return
    var items by remember(prefs.providers, source) {
        mutableStateOf(if (listing != null) app.catalog.cachedListing(kind, listing) else app.catalog.cachedRow(kind, genre))
    }
    var error by remember { mutableStateOf<String?>(null) }
    var attempt by remember { mutableIntStateOf(0) }
    LaunchedEffect(prefs.providers, source, attempt) {
        if (items != null) return@LaunchedEffect
        error = null
        try {
            items = (if (listing != null) app.catalog.listing(kind, listing) else app.catalog.row(kind, genre)).also(onLoaded)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            error = e.message ?: "Couldn't load this row."
        }
    }
    val list = remember(items, exclude) { items?.filter { it.id !in exclude } }
    when {
        list != null -> when {
            list.isEmpty() -> Unit
            ranked -> RankedShelf(title, list, open, info = { resumeInfo(library, it) })
            else -> Shelf(title, list, open, info = { resumeInfo(library, it) })
        }
        error != null -> Column(Modifier.padding(horizontal = Spacing.page), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(title, style = MaterialTheme.typography.titleMedium, color = Palette.text)
            Text("Couldn't load: $error", style = MaterialTheme.typography.bodySmall, color = Palette.muted)
            OutlinedButton(onClick = { attempt++ }) { Text("Try again") }
        }
        else -> Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            SectionTitle(title)
            // About a shelf's height, so rows don't jump when posters arrive.
            Box(Modifier.height(POSTER_WIDTH * 1.5f).padding(horizontal = Spacing.page), contentAlignment = Alignment.CenterStart) {
                Text("Loading…", color = Palette.muted, style = MaterialTheme.typography.bodySmall)
            }
        }
    }
}

/**
 * A grid of titles read a page at a time, the next page loading as the end comes into view.
 * [cached] draws what is already known on the first frame.
 */
@Composable
fun TitleGrid(
    cached: (Int) -> Page?,
    load: suspend (Int) -> Page,
    failed: String,
    empty: String,
    onOpen: (TitleRef) -> Unit,
    info: (TitleRef) -> PosterInfo,
    modifier: Modifier = Modifier,
    header: (@Composable () -> Unit)? = null,
    onTotal: (Int?) -> Unit = {},
) {
    var titles by remember { mutableStateOf(cached(1)?.items.orEmpty()) }
    var page by remember { mutableIntStateOf(if (cached(1) != null) 1 else 0) }
    var more by remember { mutableStateOf(cached(1)?.more ?: true) }
    var loading by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var attempt by remember { mutableIntStateOf(0) }
    val grid = rememberLazyGridState()
    val nearEnd by remember { derivedStateOf { (grid.layoutInfo.visibleItemsInfo.lastOrNull()?.index ?: 0) >= grid.layoutInfo.totalItemsCount - 9 } }
    LaunchedEffect(nearEnd, more, attempt, page) {
        if (!nearEnd || !more || loading) return@LaunchedEffect
        loading = true
        error = null
        try {
            val next = page + 1
            val result = cached(next) ?: load(next)
            if (next == 1) onTotal(result.total)
            val seen = titles.mapTo(HashSet()) { it.id }
            titles = titles + result.items.filter { seen.add(it.id) }
            more = result.more && result.items.isNotEmpty()
            page = next
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            error = e.message ?: failed
        } finally {
            loading = false
        }
    }
    LazyVerticalGrid(
        state = grid,
        columns = GridCells.Adaptive(minSize = 104.dp),
        contentPadding = PaddingValues(start = Spacing.page, end = Spacing.page, bottom = 24.dp),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp),
        modifier = modifier.fillMaxSize(),
    ) {
        header?.let { h -> item(span = { GridItemSpan(maxLineSpan) }, key = "header") { h() } }
        itemsIndexed(titles, key = { _, t -> t.id }) { _, t -> PosterCard(t, onClick = { onOpen(t) }, info = info(t)) }
        item(span = { GridItemSpan(maxLineSpan) }, key = "footer") {
            Box(Modifier.fillMaxWidth().padding(vertical = 16.dp), contentAlignment = Alignment.Center) {
                when {
                    error != null -> Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text(if (titles.isEmpty()) failed else "Couldn't load more", color = Palette.text)
                        Text(error.orEmpty(), color = Palette.muted, style = MaterialTheme.typography.bodySmall, textAlign = TextAlign.Center)
                        OutlinedButton(onClick = { attempt++ }) { Text("Try again") }
                    }
                    loading || more -> CircularProgressIndicator(Modifier.size(28.dp), strokeWidth = 3.dp)
                    titles.isEmpty() -> Text(empty, color = Palette.muted)
                }
            }
        }
    }
}

/** A message for a whole page or a part of it, with at most one button. */
@Composable
fun Message(title: String, body: String? = null, action: String? = null, onAction: () -> Unit = {}) {
    Column(
        Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 32.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Text(title, style = MaterialTheme.typography.titleMedium, color = Palette.text, textAlign = TextAlign.Center)
        body?.let { Text(it, style = MaterialTheme.typography.bodyMedium, color = Palette.muted, textAlign = TextAlign.Center) }
        if (action != null) Button(onClick = onAction, modifier = Modifier.padding(top = 6.dp)) { Text(action) }
    }
}

@Composable
fun Loading(label: String, modifier: Modifier = Modifier) {
    Column(modifier.fillMaxWidth().padding(32.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
        CircularProgressIndicator(Modifier.size(32.dp), strokeWidth = 3.dp)
        Text(label, color = Palette.muted, style = MaterialTheme.typography.bodyMedium)
    }
}

@Composable
fun ProgressLine(fraction: Float, modifier: Modifier = Modifier) {
    Box(modifier.height(4.dp).clip(RoundedCornerShape(2.dp)).background(Palette.surfaceHigh)) {
        Box(Modifier.fillMaxWidth(fraction.coerceIn(0f, 1f)).height(4.dp).background(Palette.accent))
    }
}

/** An icon from the app's own set (Lucide). */
@Composable
fun AppIcon(icon: Int, contentDescription: String?, modifier: Modifier = Modifier, size: Dp = 22.dp, tint: androidx.compose.ui.graphics.Color = androidx.compose.material3.LocalContentColor.current) {
    Icon(painterResource(icon), contentDescription = contentDescription, modifier = modifier.size(size), tint = tint)
}

/** A bar for how far, the episode, and the time left, for a title with an unfinished playback. */
fun resumeInfo(library: LibraryData, title: TitleRef): PosterInfo {
    val r = library.resumePoint(title.id) ?: return PosterInfo()
    return PosterInfo(progress = r.fraction, badge = r.episodeLabel, caption = r.leftMs?.let(::timeLeft))
}

/**
 * Where a saved title stands, for the Watchlist: the unfinished episode and time left,
 * else the next episode (marked when it came out in the last two weeks), else Watched or
 * Not started. [detail] is null until it loads.
 */
fun watchlistInfo(library: LibraryData, title: TitleRef, detail: TitleDetail?, nowMs: Long): PosterInfo {
    val resume = library.resumePoint(title.id)
    val last = library.lastPlayed(title.id)
    if (title.kind == Kind.Movie) {
        return when {
            resume != null -> PosterInfo(progress = resume.fraction, caption = resume.leftMs?.let(::timeLeft))
            last?.watched == true -> PosterInfo(caption = "Watched")
            else -> PosterInfo(caption = "Not started")
        }
    }
    if (last == null) return PosterInfo(caption = "Not started")
    val at = detail?.let { continuePoint(it, library) }
    if (resume != null && (at == null || (at.season.toInt() == resume.season && at.episode.toInt() == resume.episode))) {
        val left = resume.leftMs?.let(::timeLeft)
        return PosterInfo(progress = resume.fraction, caption = listOfNotNull(resume.episodeLabel, left).joinToString(" · "))
    }
    if (at != null) {
        val released = detail.episodes.firstOrNull { it.season == at.season.toInt() && it.episode == at.episode.toInt() }?.released
        val fresh = releasedRecently(released, nowMs)
        return PosterInfo(
            badge = if (fresh) "New episode" else null,
            highlight = fresh,
            caption = "Next: ${episodeLabel(at.season.toInt(), at.episode.toInt())}",
        )
    }
    return PosterInfo(caption = if (detail != null) "Watched" else last.episodeLabel?.let { "Last: $it" })
}

fun formatSize(bytes: Long?): String? {
    if (bytes == null || bytes <= 0) return null
    val gb = bytes / 1e9
    return if (gb >= 1) "%.1f GB".format(gb) else "%.0f MB".format(bytes / 1e6)
}

/** "1:02:03" or "2:03". */
fun clock(ms: Long): String {
    val total = (ms / 1000).coerceAtLeast(0)
    val h = total / 3600
    val m = (total % 3600) / 60
    val s = total % 60
    return if (h > 0) "%d:%02d:%02d".format(h, m, s) else "%d:%02d".format(m, s)
}

/** The result of [block], or null when it fails; cancellation still cancels. */
suspend fun <T> quietly(block: suspend () -> T): T? =
    try { block() } catch (e: CancellationException) { throw e } catch (e: Exception) { null }

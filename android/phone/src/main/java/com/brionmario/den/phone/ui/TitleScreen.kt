package com.brionmario.den.phone.ui

import androidx.compose.foundation.layout.navigationBarsPadding
import android.content.Intent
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
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.AssistChip
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.FilledTonalIconToggleButton
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.FilterChip
import androidx.compose.material3.IconButton
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.core.net.toUri
import coil3.compose.AsyncImage
import com.brionmario.den.core.SeasonCount
import com.brionmario.den.core.defaultSeason
import com.brionmario.den.data.LibraryData
import com.brionmario.den.data.continuePoint
import com.brionmario.den.data.episodeLabel
import com.brionmario.den.data.isMissing
import com.brionmario.den.data.missingWords
import com.brionmario.den.data.timeLeft
import com.brionmario.den.model.CastMember
import com.brionmario.den.model.EpisodeInfo
import com.brionmario.den.model.Kind
import com.brionmario.den.model.PlayTarget
import com.brionmario.den.model.Release
import com.brionmario.den.model.TitleDetail
import com.brionmario.den.model.TitleRef
import com.brionmario.den.phone.PhoneApp
import com.brionmario.den.phone.R
import kotlinx.coroutines.CancellationException

/** A title's page: what it is, one Play (or Resume) button, and for a show its seasons and episodes. */
@Composable
fun TitleScreen(
    app: PhoneApp,
    ref: TitleRef,
    onBack: () -> Unit,
    /** [fromStart]: the picked source starts at the beginning, not where it stopped. */
    onPlay: (PlayTarget, fromStart: Boolean) -> Unit,
    /** The list of sources for [PlayTarget], with nothing started by itself. */
    onChoose: (PlayTarget) -> Unit,
    onOpenTitle: (TitleRef) -> Unit,
) {
    var detail by remember { mutableStateOf(app.catalog.knownDetail(ref)) }
    var complete by remember { mutableStateOf(app.catalog.hasDetail(ref)) }
    var error by remember { mutableStateOf<String?>(null) }
    var attempt by remember { mutableIntStateOf(0) }
    val library by app.library.state.collectAsState()
    LaunchedEffect(ref.id, attempt) {
        if (complete) return@LaunchedEffect
        error = null
        try {
            app.catalog.detailUpdates(ref).collect { detail = it }
            complete = true
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            error = e.message ?: "Couldn't load this title."
        }
    }
    val d = detail
    Box(Modifier.fillMaxSize().background(Palette.background)) {
        when {
            error != null && d == null -> Column(Modifier.fillMaxSize().statusBarsPadding().padding(top = 56.dp)) {
                Message("Couldn't load ${ref.name}", error, action = "Try again", onAction = { attempt++ })
            }
            d == null -> Column(Modifier.fillMaxSize().statusBarsPadding().padding(top = 56.dp)) {
                Text(ref.name, style = MaterialTheme.typography.headlineSmall, color = Palette.text, modifier = Modifier.padding(horizontal = Spacing.page))
                Loading("Loading…")
            }
            else -> TitleBody(app, d, complete, library, onPlay, onChoose, onOpenTitle)
        }
        // Over the picture, so the page keeps its full height for the title.
        IconButton(
            onClick = onBack,
            modifier = Modifier.statusBarsPadding().padding(8.dp),
            colors = IconButtonDefaults.iconButtonColors(containerColor = Palette.background.copy(alpha = 0.6f), contentColor = Palette.text),
        ) { AppIcon(R.drawable.ic_back, contentDescription = "Back") }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun TitleBody(
    app: PhoneApp,
    d: TitleDetail,
    complete: Boolean,
    library: LibraryData,
    onPlay: (PlayTarget, Boolean) -> Unit,
    onChoose: (PlayTarget) -> Unit,
    onOpenTitle: (TitleRef) -> Unit,
) {
    val prefs by app.settings.state.collectAsState()
    val tmdbState by app.catalog.tmdbState.collectAsState()
    val extras = remember(tmdbState) { app.catalog.extrasActive }
    val title = d.ref
    val folder by app.folder.state.collectAsState()
    val inFolder = remember(folder, title.id) { folder.titles.any { it.ref.id == title.id } }
    val online = title.imdbId != null && app.playback.debridReady()
    val context = LocalContext.current
    val marks = app.account.state.collectAsState().value.marks
    val inLibrary = library.titles.any { it.title.id == title.id }
    // The list of episodes has the ones that can be asked for too; what Play goes on with is in the folder.
    val all = remember(d, folder) { app.catalog.listed(d) }
    val seasons = all.seasons
    val counts = remember(all) { seasons.map { s -> SeasonCount(s.toUInt(), all.episodesIn(s).size.toUInt()) } }
    val continueAt = remember(d, library) { continuePoint(d, library) }
    var season by rememberSaveable(title.id, seasons) { mutableStateOf(defaultSeason(null, continueAt, counts)?.toInt() ?: seasons.firstOrNull()) }
    var storyOpen by rememberSaveable { mutableStateOf(false) }
    val trailer = remember(d.trailer) {
        d.trailer?.let { Intent(Intent.ACTION_VIEW, "https://www.youtube.com/watch?v=$it".toUri()) }
            ?.takeIf { it.resolveActivity(context.packageManager) != null }
    }
    // Not out yet: no sources exist, so the page gives the date instead of Play.
    val notOut = remember(title.released, title.year) { Release.notOutYet(title, Release.today()) }
    val primary: PlayTarget? = when {
        notOut -> null
        title.imdbId == null && !inFolder -> null
        title.kind == Kind.Movie -> PlayTarget(title)
        continueAt != null -> PlayTarget(title, continueAt.season.toInt(), continueAt.episode.toInt())
        else -> d.episodes.filter { it.season > 0 }.minWithOrNull(compareBy({ it.season }, { it.episode }))?.let { PlayTarget(title, it.season, it.episode) }
    }
    val progress = primary?.let { library.entry(title.id, it.season, it.episode) }
    val resuming = progress != null && !progress.watched && progress.positionMs > 0
    val primaryLabel = when {
        primary == null -> null
        title.kind == Kind.Movie -> if (resuming) "Resume" else "Play"
        resuming -> "Resume ${episodeLabel(primary.season, primary.episode)}"
        continueAt != null -> "Continue ${episodeLabel(primary.season, primary.episode)}"
        else -> "Play ${episodeLabel(primary.season, primary.episode)}"
    }
    val fraction = progress?.takeIf { resuming }?.durationMs?.takeIf { it > 0 }?.let { (progress.positionMs.toFloat() / it).coerceIn(0f, 1f) }
    val left = progress?.takeIf { resuming }?.durationMs?.let { timeLeft((it - progress.positionMs).coerceAtLeast(0)) }
    LaunchedEffect(d.ref.id) { app.library.touch(title) }
    val episodes = remember(all, season) { season?.let { all.episodesIn(it) }.orEmpty() }
    val requests by app.requests.state.collectAsState()
    val showEpisodes = title.kind == Kind.Series && seasons.isNotEmpty() && (title.imdbId != null || inFolder)

    LazyColumn(Modifier.fillMaxSize().navigationBarsPadding(), contentPadding = PaddingValues(bottom = 32.dp)) {
        item(key = "hero") {
            // Nearly square on an upright phone; on its side, low enough that Play still shows.
            val tall = minOf(LocalConfiguration.current.screenWidthDp, LocalConfiguration.current.screenHeightDp * 46 / 100).dp
            Box(Modifier.fillMaxWidth().height(tall)) {
                AsyncImage(
                    model = d.background ?: title.poster,
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    alignment = Alignment.TopCenter,
                    modifier = Modifier.fillMaxSize(),
                )
                Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0.45f to Color.Transparent, 1f to Palette.background)))
            }
        }
        item(key = "head") {
            Column(Modifier.padding(horizontal = Spacing.page), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(title.name, style = MaterialTheme.typography.displaySmall, color = Palette.text)
                val facts = listOfNotNull(
                    title.year,
                    if (title.kind == Kind.Series && seasons.any { it > 0 }) seasons.count { it > 0 }.let { if (it == 1) "1 season" else "$it seasons" } else d.runtime,
                    d.rating,
                )
                Text(facts.joinToString("  ·  "), style = MaterialTheme.typography.bodyMedium, color = Palette.muted)
                if (d.genres.isNotEmpty()) Text(d.genres.take(3).joinToString(", "), style = MaterialTheme.typography.bodySmall, color = Palette.muted)
                if (notOut) {
                    val on = Release.fullDay(title.released) ?: title.year?.take(4)
                    if (on != null) Text(if (title.kind == Kind.Movie) "Out $on. Sources come once it can be streamed." else "Starts $on.", color = Palette.accentHigh, style = MaterialTheme.typography.bodyMedium)
                }
                if (fraction != null && left != null) {
                    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(top = 4.dp)) {
                        ProgressLine(fraction, Modifier.weight(1f))
                        Spacer(Modifier.width(12.dp))
                        Text(left, style = MaterialTheme.typography.bodySmall, color = Palette.muted)
                    }
                }
                if (primary != null && primaryLabel != null) {
                    Row(horizontalArrangement = Arrangement.spacedBy(Spacing.buttons)) {
                        Button(onClick = { onPlay(primary, false) }, modifier = Modifier.weight(1f).heightIn(min = 48.dp), contentPadding = PaddingValues(horizontal = 12.dp)) {
                            AppIcon(R.drawable.ic_play, contentDescription = null, size = 18.dp)
                            Spacer(Modifier.width(8.dp))
                            Text(primaryLabel, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        }
                        WatchlistButton(inLibrary, Modifier.weight(1f)) { app.library.toggle(title) }
                        if (title.kind == Kind.Movie && marks) {
                            val watched = library.entry(title.id)?.watched == true
                            FilledTonalIconToggleButton(checked = watched, onCheckedChange = { app.library.setWatched(title.id, null, null, it) }, modifier = Modifier.size(48.dp)) {
                                AppIcon(R.drawable.ic_watched, contentDescription = "Watched")
                            }
                        }
                    }
                    // Play starts a source by itself in these modes; this is the way to the list.
                    if (if (inFolder) online else prefs.playMode.startsAlone) {
                        OutlinedButton(onClick = { onChoose(primary) }, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
                            AppIcon(R.drawable.ic_sources, contentDescription = null, size = 18.dp)
                            Spacer(Modifier.width(8.dp))
                            Text("Choose source")
                        }
                    }
                }
                if (primary == null) WatchlistButton(inLibrary, Modifier.fillMaxWidth()) { app.library.toggle(title) }
                if (trailer != null || resuming) Row(horizontalArrangement = Arrangement.spacedBy(Spacing.buttons)) {
                    if (trailer != null) PageAction(R.drawable.ic_trailer, "Trailer") { runCatching { context.startActivity(trailer) } }
                    if (resuming) PageAction(R.drawable.ic_replay, "Start over") { onPlay(primary, true) }
                }
                d.description?.let {
                    Text(
                        it,
                        style = MaterialTheme.typography.bodyMedium,
                        color = Palette.text,
                        maxLines = if (storyOpen) Int.MAX_VALUE else 4,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.clickable { storyOpen = !storyOpen },
                    )
                }
                if (folder.address != null && !notOut) WhereLine(app, title, inFolder, canAsk = primary != null)
                if (title.imdbId == null && !inFolder && !notOut && !app.folder.asksInstead) {
                    Text("No IMDb ID is known for this title, so sources can't be looked up.", color = Palette.muted, style = MaterialTheme.typography.bodySmall)
                }
            }
        }
        if (!showEpisodes && !complete && title.kind == Kind.Series) {
            item(key = "loading-episodes") { Loading("Loading episodes…") }
        }
        if (showEpisodes) {
            item(key = "seasons") {
                LazyRow(
                    contentPadding = PaddingValues(horizontal = Spacing.page),
                    horizontalArrangement = Arrangement.spacedBy(Spacing.buttons),
                    modifier = Modifier.padding(top = Spacing.section, bottom = 8.dp),
                ) {
                    items(seasons, key = { it }) { s ->
                        FilterChip(selected = s == season, onClick = { season = s }, label = { Text(if (s == 0) "Specials" else "Season $s") })
                    }
                }
            }
            items(episodes, key = { "e-${it.season}-${it.episode}" }) { e ->
                EpisodeRow(
                    title, e, library,
                    missing = missingWords(app.folder, requests, title, e),
                    dimmed = isMissing(app.folder, title, e),
                    current = e.season == primary?.season && e.episode == primary.episode,
                    onPlay = { onPlay(PlayTarget(title, e.season, e.episode), false) },
                    onToggleWatched = if (!marks) null else ({
                        val watched = library.entry(title.id, e.season, e.episode)?.watched == true
                        app.library.setWatched(title.id, e.season, e.episode, !watched)
                    }),
                )
            }
            if (marks) item(key = "hint") {
                Text("Press and hold an episode to mark it watched or not.", color = Palette.muted, style = MaterialTheme.typography.labelSmall, modifier = Modifier.padding(horizontal = Spacing.page, vertical = 8.dp))
            }
        }
        if (extras) {
            item(key = "cast") { CastRow(app, title) }
            item(key = "similar") { SimilarRow(app, title, onOpenTitle) }
        }
        item(key = "credit") {
            Text("Data from " + d.sources.joinToString(" and "), color = Palette.muted, style = MaterialTheme.typography.labelSmall, modifier = Modifier.padding(horizontal = Spacing.page, vertical = 16.dp))
        }
    }
}

/** Whether the title is in the folder, else how it is coming along or that it can be asked for. */
@Composable
private fun WhereLine(app: PhoneApp, title: TitleRef, inFolder: Boolean, canAsk: Boolean) {
    val requests by app.requests.state.collectAsState()
    // How what was asked for of it is coming along.
    val coming = requests.coming(title)?.let { a -> listOfNotNull(a.wanted.part.words, requests.stage(a.key).line(", ")).joinToString(": ") }
    val words = when {
        inFolder -> listOfNotNull("In your folder", coming.takeIf { app.folder.asksInstead }).joinToString("  ·  ")
        // An account plays what the folder hasn't got.
        !app.folder.asksInstead -> return
        else -> coming ?: if (canAsk) "Not in your folder. Press Play to ask for it." else "Not in your folder"
    }
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        AppIcon(if (inFolder) R.drawable.ic_check else R.drawable.ic_folder, contentDescription = null, size = 16.dp, tint = Palette.muted)
        Text(words, style = MaterialTheme.typography.bodySmall, color = Palette.muted)
    }
}

@Composable
private fun WatchlistButton(saved: Boolean, modifier: Modifier, onClick: () -> Unit) {
    FilledTonalButton(onClick = onClick, modifier = modifier.heightIn(min = 48.dp), contentPadding = PaddingValues(horizontal = 12.dp)) {
        AppIcon(if (saved) R.drawable.ic_check else R.drawable.ic_add, contentDescription = null, size = 18.dp)
        Spacer(Modifier.width(8.dp))
        Text(if (saved) "In watchlist" else "Watchlist", maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/** A smaller action of the page, as a chip. */
@Composable
private fun PageAction(icon: Int, label: String, onClick: () -> Unit) {
    AssistChip(onClick = onClick, label = { Text(label) }, leadingIcon = { AppIcon(icon, contentDescription = null, size = 18.dp) })
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun EpisodeRow(title: TitleRef, e: EpisodeInfo, library: LibraryData, missing: String?, dimmed: Boolean, current: Boolean, onPlay: () -> Unit, onToggleWatched: (() -> Unit)?) {
    val p = library.entry(title.id, e.season, e.episode)
    val watched = p?.watched == true
    val fraction = p?.takeIf { !it.watched && it.positionMs > 0 }?.durationMs?.takeIf { it > 0 }?.let { (p.positionMs.toFloat() / it).coerceIn(0f, 1f) }
    val state = missing ?: when {
        watched -> "Watched"
        p != null && p.positionMs > 0 && p.durationMs != null -> timeLeft((p.durationMs!! - p.positionMs).coerceAtLeast(0))
        else -> null
    }
    Row(
        Modifier
            .fillMaxWidth()
            .combinedClickable(onClick = onPlay, onLongClick = onToggleWatched, onClickLabel = "Play episode ${e.episode}", onLongClickLabel = if (watched) "Mark not watched" else "Mark watched")
            .background(if (current) Palette.accentWash else Color.Transparent)
            .padding(horizontal = Spacing.page, vertical = 10.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Box(Modifier.width(132.dp).alpha(if (dimmed) 0.5f else 1f).aspectRatio(16f / 9f).clip(RoundedCornerShape(6.dp)).background(Palette.surfaceHigh)) {
            if (e.thumbnail != null) AsyncImage(model = e.thumbnail, contentDescription = null, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
            Box(Modifier.align(Alignment.Center).size(32.dp).clip(CircleShape).background(Palette.background.copy(alpha = 0.6f)), contentAlignment = Alignment.Center) {
                AppIcon(if (watched) R.drawable.ic_check else R.drawable.ic_play, contentDescription = null, size = 16.dp, tint = Palette.text)
            }
            if (fraction != null) {
                Box(Modifier.align(Alignment.BottomStart).fillMaxWidth().height(3.dp).background(Palette.background.copy(alpha = 0.7f))) {
                    Box(Modifier.fillMaxWidth(fraction).height(3.dp).background(Palette.accent))
                }
            }
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text("${e.episode}. ${e.title}", style = MaterialTheme.typography.bodyMedium, color = Palette.text, fontWeight = FontWeight.Medium, maxLines = 2, overflow = TextOverflow.Ellipsis)
            val meta = listOfNotNull(Release.fullDay(e.released), state)
            if (meta.isNotEmpty()) Text(meta.joinToString(" · "), style = MaterialTheme.typography.labelSmall, color = Palette.muted)
            e.overview?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = Palette.muted, maxLines = 2, overflow = TextOverflow.Ellipsis) }
        }
    }
}

@Composable
private fun CastRow(app: PhoneApp, title: TitleRef) {
    var cast by remember(title.id) { mutableStateOf<List<CastMember>?>(null) }
    LaunchedEffect(title.id) { cast = quietly { app.catalog.cast(title) }.orEmpty() }
    val list = cast.orEmpty().take(20)
    if (list.isEmpty()) return
    Column(Modifier.padding(top = Spacing.section), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        SectionTitle("Cast")
        LazyRow(contentPadding = PaddingValues(horizontal = Spacing.page), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            items(list, key = { it.name + it.role }) { m ->
                Column(Modifier.width(84.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Box(Modifier.size(72.dp).clip(CircleShape).background(Palette.surfaceHigh), contentAlignment = Alignment.Center) {
                        Text(m.name.take(1), color = Palette.muted, style = MaterialTheme.typography.titleMedium)
                        if (m.photo != null) AsyncImage(model = m.photo, contentDescription = null, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
                    }
                    Text(m.name, style = MaterialTheme.typography.labelMedium, color = Palette.text, maxLines = 2, overflow = TextOverflow.Ellipsis)
                    m.role?.let { Text(it, style = MaterialTheme.typography.labelSmall, color = Palette.muted, maxLines = 1, overflow = TextOverflow.Ellipsis) }
                }
            }
        }
    }
}

@Composable
private fun SimilarRow(app: PhoneApp, title: TitleRef, open: (TitleRef) -> Unit) {
    val library by app.library.state.collectAsState()
    var items by remember(title.id) { mutableStateOf<List<TitleRef>?>(null) }
    LaunchedEffect(title.id) { items = quietly { app.catalog.similar(title) }.orEmpty() }
    val list = items?.filter { it.id != title.id }
    if (list.isNullOrEmpty()) return
    Column(Modifier.padding(top = Spacing.section)) {
        Shelf("More like this", list, open, info = { resumeInfo(library, it) })
    }
}

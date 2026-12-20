package com.yeshandev.kinematv.phone.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.AssistChip
import androidx.compose.material3.AssistChipDefaults
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.carousel.HorizontalMultiBrowseCarousel
import androidx.compose.material3.carousel.rememberCarouselState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.yeshandev.kinematv.data.genreRows
import com.yeshandev.kinematv.data.historyTitles
import com.yeshandev.kinematv.model.Category
import com.yeshandev.kinematv.model.Kind
import com.yeshandev.kinematv.model.Listing
import com.yeshandev.kinematv.model.Release
import com.yeshandev.kinematv.model.TitleRef
import com.yeshandev.kinematv.phone.PhoneApp
import com.yeshandev.kinematv.phone.R
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope

/** Home: the categories, a few titles large, what you were watching, then rows from the catalog and from your taste. */
@Composable
fun HomeScreen(app: PhoneApp, open: (TitleRef) -> Unit, play: (TitleRef) -> Unit, openCategory: (Category, Kind?) -> Unit, listState: LazyListState) {
    val library by app.library.state.collectAsState()
    val prefs by app.settings.state.collectAsState()
    val tmdbRefused by app.catalog.tmdbRefused.collectAsState()
    val trending = remember(prefs.providers, tmdbRefused) { app.catalog.listingSource(Listing.Trending) != null }
    val topRated = remember(prefs.providers, tmdbRefused) { app.catalog.listingSource(Listing.TopRated) != null }
    val extras = remember(prefs.providers, tmdbRefused) { app.catalog.extrasActive }
    val categories = remember(prefs.providers) { app.catalog.categories() }
    val continuing = remember(library) { app.library.continueWatching(library).isNotEmpty() }
    val watched = remember(library.history) { library.historyTitles() }
    val lastWatched = watched.firstOrNull()
    val genreRows = remember(library.history, library.genres) { library.genreRows() }
    var popularShows by remember { mutableStateOf(app.catalog.cachedRow(Kind.Series)?.map { it.id }?.toSet().orEmpty()) }
    var popularMovies by remember { mutableStateOf(app.catalog.cachedRow(Kind.Movie)?.map { it.id }?.toSet().orEmpty()) }
    val popularIds: (Kind) -> Set<String> = { if (it == Kind.Movie) popularMovies else popularShows }
    LaunchedEffect(watched.map { it.id }) {
        // Genres of titles played before they were kept: one light request each, once.
        watched.filter { it.id !in app.library.state.value.genres }.forEach { ref ->
            val genres = quietly { app.catalog.genresOf(ref) } ?: return@forEach
            app.library.noteGenres(ref.id, genres)
        }
    }

    val folder by app.folder.state.collectAsState()
    val own = remember(folder) { folder.titles.map { it.ref } }
    val only = prefs.folderOnly && folder.address != null
    LazyColumn(state = listState, contentPadding = PaddingValues(top = 4.dp, bottom = 24.dp), verticalArrangement = Arrangement.spacedBy(Spacing.section), modifier = Modifier.fillMaxSize()) {
        item(key = "top") {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                if (categories.isNotEmpty()) CategoryChips(categories, all = true) { openCategory(it, null) }
                key(prefs.providers, trending, if (only) own else null) { Featured(app, trending, open, play) }
            }
        }
        if (folder.address != null) item(key = "folder-notice") { FolderNotice(app) }
        if (continuing) item(key = "continue") { ContinueShelf(app, open, play) }
        if (only) {
            if (own.isEmpty()) item(key = "folder-empty") { FolderEmpty(app, "Nothing in your folder yet") }
            val movies = own.filter { it.kind == Kind.Movie }
            val shows = own.filter { it.kind == Kind.Series }
            if (movies.isNotEmpty()) item(key = "folder-movies") { Shelf("Movies in your folder", movies, open, info = { resumeInfo(library, it) }) }
            if (shows.isNotEmpty()) item(key = "folder-shows") { Shelf("Shows in your folder", shows, open, info = { resumeInfo(library, it) }) }
            return@LazyColumn
        }
        if (own.isNotEmpty()) item(key = "folder") { Shelf("Recently added to your folder", own.take(20), open, info = { resumeInfo(library, it) }) }
        // TMDB says what is trending this week; without it the most popular are counted down instead.
        if (trending) {
            item(key = "trending-series") { CatalogShelf(app, "Top 10 shows this week", Kind.Series, null, open, listing = Listing.Trending, ranked = true) }
            item(key = "trending-movies") { CatalogShelf(app, "Top 10 movies this week", Kind.Movie, null, open, listing = Listing.Trending, ranked = true) }
        }
        if (lastWatched != null && extras) item(key = "because-${lastWatched.id}") { SimilarShelf(app, lastWatched, open) }
        item(key = "series") { CatalogShelf(app, if (trending) "Popular shows" else "Top 10 shows", Kind.Series, null, open, onLoaded = { l -> popularShows = l.map { it.id }.toSet() }, ranked = !trending) }
        genreRows.getOrNull(0)?.let { row -> item(key = "taste-${row.genre}-${row.kind}") { CatalogShelf(app, row.title, row.kind, row.genre, open, exclude = popularIds(row.kind)) } }
        item(key = "movies") { CatalogShelf(app, if (trending) "Popular movies" else "Top 10 movies", Kind.Movie, null, open, onLoaded = { l -> popularMovies = l.map { it.id }.toSet() }, ranked = !trending) }
        genreRows.getOrNull(1)?.let { row -> item(key = "taste-${row.genre}-${row.kind}") { CatalogShelf(app, row.title, row.kind, row.genre, open, exclude = popularIds(row.kind)) } }
        if (topRated) {
            item(key = "top-series") { CatalogShelf(app, "Top rated shows", Kind.Series, null, open, listing = Listing.TopRated) }
            item(key = "top-movies") { CatalogShelf(app, "Top rated movies", Kind.Movie, null, open, listing = Listing.TopRated) }
        }
        item(key = "credit") { CatalogCredit(app) }
    }
}

/** The categories as chips in one sideways row. With [all], the first opens the whole list in a sheet. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun CategoryChips(categories: List<Category>, all: Boolean = false, padding: PaddingValues = PaddingValues(horizontal = Spacing.page), open: (Category) -> Unit) {
    var sheet by remember { mutableStateOf(false) }
    val edge = AssistChipDefaults.assistChipBorder(enabled = true, borderColor = Palette.edge)
    LazyRow(contentPadding = padding, horizontalArrangement = Arrangement.spacedBy(Spacing.buttons)) {
        if (all) item(key = "all") {
            AssistChip(onClick = { sheet = true }, border = edge, label = { Text("Categories") }, trailingIcon = { AppIcon(R.drawable.ic_chevron_down, contentDescription = null, size = 18.dp) })
        }
        items(categories.filter { !all || it != Category.All }, key = { it.key }) { c -> AssistChip(onClick = { open(c) }, border = edge, label = { Text(c.label) }) }
    }
    if (sheet) ModalBottomSheet(onDismissRequest = { sheet = false }, containerColor = Palette.surface) {
        LazyColumn(Modifier.navigationBarsPadding(), contentPadding = PaddingValues(bottom = 16.dp)) {
            item { Text("Categories", style = MaterialTheme.typography.titleLarge, color = Palette.text, modifier = Modifier.padding(horizontal = 24.dp, vertical = 8.dp)) }
            items(categories, key = { it.key }) { c -> ChoiceRow(c.label, selected = false) { sheet = false; open(c) } }
        }
    }
}

/** A few titles large, in Material's carousel, with Play and Watchlist for the one in front. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun Featured(app: PhoneApp, trending: Boolean, open: (TitleRef) -> Unit, play: (TitleRef) -> Unit) {
    var titles by remember { mutableStateOf<List<TitleRef>?>(null) }
    LaunchedEffect(Unit) {
        val rows = coroutineScope {
            listOf(Kind.Movie, Kind.Series).map { kind ->
                async {
                    quietly { if (trending) app.catalog.listing(kind, Listing.Trending) else app.catalog.row(kind, null) }.orEmpty()
                        .filterNot { Release.notOutYet(it, Release.today()) }.take(3)
                }
            }.awaitAll()
        }
        titles = (0 until 3).flatMap { i -> rows.mapNotNull { it.getOrNull(i) } }
    }
    // On its side a phone has little height left between the bars: a low card there, with its name on one line.
    val height = LocalConfiguration.current.screenHeightDp
    val low = height < 500
    val tall = if (low) 148.dp else minOf(400, height * 55 / 100).dp
    val list = titles
    if (list == null) {
        Box(Modifier.padding(horizontal = Spacing.page).fillMaxWidth().height(tall + 56.dp).background(Palette.surface, MaterialTheme.shapes.extraLarge))
        return
    }
    // The rows below say why when nothing could be loaded.
    if (list.isEmpty()) return
    val library by app.library.state.collectAsState()
    val state = rememberCarouselState { list.size }
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        HorizontalMultiBrowseCarousel(
            state = state,
            preferredItemWidth = 316.dp,
            itemSpacing = Spacing.buttons,
            contentPadding = PaddingValues(horizontal = Spacing.page),
            modifier = Modifier.fillMaxWidth().height(tall),
        ) { i ->
            val t = list[i]
            Box(Modifier.fillMaxSize().maskClip(MaterialTheme.shapes.extraLarge).background(Palette.surfaceHigh).clickable(onClickLabel = "Open ${t.name}") { open(t) }) {
                Backdrop(app, t)
                Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0.4f to Color.Transparent, 1f to Color.Black.copy(alpha = 0.86f))))
                // The words fade as a card narrows at the edge, rather than wrapping a letter to a line.
                Column(
                    Modifier.align(Alignment.BottomStart).padding(20.dp).alphaBy { ((carouselItemDrawInfo.size / carouselItemDrawInfo.maxSize) - 0.6f) / 0.4f },
                    verticalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    Text(t.name, style = if (low) MaterialTheme.typography.titleLarge else MaterialTheme.typography.headlineMedium, color = Color.White, maxLines = if (low) 1 else 2, overflow = TextOverflow.Ellipsis)
                    Text(listOfNotNull(if (t.kind == Kind.Movie) "Movie" else "Show", t.year, t.score?.label).joinToString(" \u00b7 "), style = MaterialTheme.typography.bodyMedium, color = Color.White, maxLines = 1)
                }
            }
        }
        val front = list[state.currentItem.coerceIn(list.indices)]
        val saved = library.titles.any { it.title.id == front.id }
        Row(Modifier.padding(horizontal = Spacing.page), horizontalArrangement = Arrangement.spacedBy(Spacing.buttons)) {
            Button(onClick = { play(front) }, modifier = Modifier.weight(1f).heightIn(min = 48.dp)) {
                AppIcon(R.drawable.ic_play, contentDescription = null, size = 18.dp)
                Spacer(Modifier.width(8.dp))
                Text("Play")
            }
            FilledTonalButton(onClick = { app.library.toggle(front) }, modifier = Modifier.weight(1f).heightIn(min = 48.dp)) {
                AppIcon(if (saved) R.drawable.ic_check else R.drawable.ic_add, contentDescription = null, size = 18.dp)
                Spacer(Modifier.width(8.dp))
                Text(if (saved) "In watchlist" else "Watchlist", maxLines = 1)
            }
        }
    }
}

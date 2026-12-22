package com.brionmario.den.phone.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.FilterChip
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TextField
import androidx.compose.material3.TextFieldDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import com.brionmario.den.data.Suggestion
import com.brionmario.den.data.mergeResults
import com.brionmario.den.data.suggestions
import com.brionmario.den.model.Category
import com.brionmario.den.model.Kind
import com.brionmario.den.model.TitleRef
import com.brionmario.den.phone.PhoneApp
import com.brionmario.den.phone.R
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Waits this long after the last letter before asking the catalog. */
private const val TYPING_PAUSE_MS = 350L

/** Search: a box at the top; before anything is typed, categories and what is popular; then suggestions and the titles that match. */
@Composable
fun SearchScreen(app: PhoneApp, open: (TitleRef) -> Unit, play: (TitleRef) -> Unit, openCategory: (Category, Kind?) -> Unit, profile: @Composable () -> Unit) {
    var query by rememberSaveable { mutableStateOf("") }
    val text = query.trim()
    val searching = text.length >= 2
    var results by remember { mutableStateOf(app.catalog.cachedSearch(text)) }
    var people by remember { mutableStateOf<List<Category.Person>>(emptyList()) }
    var error by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    var filter by rememberSaveable { mutableStateOf<Kind?>(null) }
    var attempt by remember { mutableStateOf(0) }
    val recent by app.recentSearches.state.collectAsState()
    val prefs by app.settings.state.collectAsState()
    val categories = remember(prefs.providers) { app.catalog.categories().filter { it != Category.All } }
    val kinds = remember(categories) { categories.associateWith { app.catalog.kinds(it) } }
    val keyboard = LocalSoftwareKeyboardController.current
    val box = remember { FocusRequester() }
    val library by app.library.state.collectAsState()
    var popular by remember(prefs.providers) { mutableStateOf<List<TitleRef>>(emptyList()) }
    LaunchedEffect(prefs.providers) {
        val rows = coroutineScope { listOf(Kind.Movie, Kind.Series).map { kind -> async { quietly { app.catalog.row(kind, null) }.orEmpty().take(6) } }.awaitAll() }
        popular = (0 until 6).flatMap { i -> rows.mapNotNull { it.getOrNull(i) } }
    }

    LaunchedEffect(text, prefs.providers, attempt) {
        if (!searching) {
            results = null
            people = emptyList()
            error = null
            return@LaunchedEffect
        }
        app.catalog.cachedSearch(text)?.let { results = it; error = null } ?: run {
            // The folder's own show while the catalog is asked for the rest.
            if (app.catalog.folderOnly) { results = app.catalog.inFolder(text); error = null }
            delay(TYPING_PAUSE_MS)
        }
        coroutineScope {
            launch { people = quietly { app.catalog.people(text) }.orEmpty() }
            if (app.catalog.cachedSearch(text) == null) {
                busy = true
                try {
                    results = app.catalog.search(text)
                    error = null
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    // With no internet the folder still plays.
                    if (!app.catalog.folderOnly) error = e.message ?: "Search failed."
                } finally {
                    busy = false
                }
            }
        }
    }

    val merged = remember(results, text) { results?.let { mergeResults(it.first, it.second, text) } }
    val folderOnly = app.catalog.folderOnly
    val shown = remember(merged, filter, folderOnly) {
        merged?.filter { filter == null || it.kind == filter }?.let { all -> if (folderOnly) all.sortedByDescending(app.folder::has) else all }
    }
    val list = remember(text, recent, kinds, merged, people) { suggestions(text, recent, kinds, merged.orEmpty(), people) }
    // A search that led somewhere is kept, so it is one tap next time.
    val keep = { if (searching) app.recentSearches.add(text) }
    val pick: (Suggestion) -> Unit = { s ->
        when (s) {
            is Suggestion.Recent -> query = s.text
            is Suggestion.OfCategory -> { keep(); openCategory(s.category, s.kind) }
            is Suggestion.Person -> { keep(); openCategory(s.person, null) }
            is Suggestion.Title -> { keep(); open(s.ref) }
        }
    }

    // What TMDB finds beyond the results and the folder, for a private account that may have it, while it is open.
    val adult = app.account.state.collectAsState().value.adult
    var more by remember { mutableStateOf<List<TitleRef>>(emptyList()) }
    var moreFailed by remember { mutableStateOf(false) }
    LaunchedEffect(text, adult, attempt) {
        moreFailed = false
        if (!searching || !adult) { more = emptyList(); return@LaunchedEffect }
        delay(TYPING_PAUSE_MS)
        try {
            more = app.catalog.searchOpen(text)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            more = emptyList()
            moreFailed = true
        }
    }
    val extra = if (!adult) emptyList() else merged.orEmpty().mapTo(HashSet()) { it.id }.let { known -> more.filter { it.id !in known && !app.folder.has(it) }.distinctBy { it.id } }

    LazyVerticalGrid(
        columns = GridCells.Adaptive(minSize = 104.dp),
        contentPadding = PaddingValues(start = Spacing.page, end = Spacing.page, bottom = 24.dp),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp),
        modifier = Modifier.fillMaxSize(),
    ) {
        item(span = { GridItemSpan(maxLineSpan) }, key = "box") {
            TextField(
                value = query,
                onValueChange = { query = it.take(100) },
                placeholder = { Text("Title, person or genre") },
                leadingIcon = { AppIcon(R.drawable.ic_search, contentDescription = null) },
                trailingIcon = {
                    if (query.isNotEmpty()) IconButton(onClick = { query = ""; runCatching { box.requestFocus() } }) { AppIcon(R.drawable.ic_close, contentDescription = "Clear") } else profile()
                },
                shape = CircleShape,
                // Material's search bar: a filled pill, with no line under it.
                colors = TextFieldDefaults.colors(
                    focusedContainerColor = Palette.surfaceHigh, unfocusedContainerColor = Palette.surfaceHigh,
                    focusedIndicatorColor = Color.Transparent, unfocusedIndicatorColor = Color.Transparent,
                ),
                singleLine = true,
                keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
                keyboardActions = KeyboardActions(onSearch = { keyboard?.hide() }),
                modifier = Modifier.fillMaxWidth().padding(top = 4.dp).focusRequester(box),
            )
        }
        val suggestionsShown = if (searching) list.filter { it !is Suggestion.Title } else list
        if (suggestionsShown.isNotEmpty()) {
            if (!searching) item(span = { GridItemSpan(maxLineSpan) }, key = "recent-head") {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("Recent searches", style = MaterialTheme.typography.labelLarge, color = Palette.muted, modifier = Modifier.weight(1f))
                    TextButton(onClick = { app.recentSearches.clear() }) { Text("Clear") }
                }
            }
            items(suggestionsShown, span = { GridItemSpan(maxLineSpan) }, key = { "s-" + suggestionKey(it) }) { s -> SuggestionRow(s) { pick(s) } }
        }
        if (searching) {
            item(span = { GridItemSpan(maxLineSpan) }, key = "filters") {
                Row(horizontalArrangement = Arrangement.spacedBy(Spacing.buttons)) {
                    listOf<Kind?>(null, Kind.Movie, Kind.Series).forEach { k ->
                        FilterChip(selected = filter == k, onClick = { filter = k }, label = { Text(when (k) { null -> "All"; Kind.Movie -> "Movies"; Kind.Series -> "Shows" }) })
                    }
                }
            }
            if (extra.isNotEmpty()) {
                item(span = { GridItemSpan(maxLineSpan) }, key = "more-head") {
                    Text("More from TMDB", style = MaterialTheme.typography.titleMedium, color = Palette.text, modifier = Modifier.padding(top = 4.dp))
                }
                items(extra, key = { "m-" + it.id }) { t -> PosterCard(t, onClick = { keep(); open(t) }) }
                item(span = { GridItemSpan(maxLineSpan) }, key = "more-credit") { Hint("This product uses the TMDB API but is not endorsed or certified by TMDB.") }
            } else if (adult && moreFailed) item(span = { GridItemSpan(maxLineSpan) }, key = "more-failed") {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("TMDB couldn't be searched.", style = MaterialTheme.typography.bodyMedium, color = Palette.muted)
                    TextButton(onClick = { attempt++ }) { Text("Try again") }
                }
            }
            when {
                error != null && shown.isNullOrEmpty() -> item(span = { GridItemSpan(maxLineSpan) }, key = "error") {
                    Message("Search failed", error, "Try again", onAction = { attempt++ })
                }
                shown == null -> item(span = { GridItemSpan(maxLineSpan) }, key = "busy") { if (busy || results == null) Loading("Searching…") }
                shown.isEmpty() -> if (extra.isEmpty()) item(span = { GridItemSpan(maxLineSpan) }, key = "none") {
                    Message("Nothing found for \"$text\"", "Check the spelling, or try fewer words.")
                }
                else -> items(shown, key = { "r-" + it.id }) { t -> PosterCard(
                    t, onClick = { keep(); open(t) },
                    info = if (folderOnly && !app.folder.has(t)) PosterInfo(caption = listOfNotNull(t.year?.take(4), "Not in your folder").joinToString(" · ")) else PosterInfo(),
                ) }
            }
        } else if (categories.isNotEmpty()) {
            item(span = { GridItemSpan(maxLineSpan) }, key = "browse") {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.padding(top = 4.dp)) {
                    Text("Browse by category", style = MaterialTheme.typography.titleMedium, color = Palette.text)
                    CategoryChips(categories, padding = PaddingValues(0.dp)) { openCategory(it, null) }
                }
            }
            if (popular.isNotEmpty()) {
                item(span = { GridItemSpan(maxLineSpan) }, key = "popular-head") {
                    Text("Popular right now", style = MaterialTheme.typography.titleMedium, color = Palette.text, modifier = Modifier.padding(top = 4.dp))
                }
                items(popular, span = { GridItemSpan(maxLineSpan) }, key = { "p-" + it.id }) { t -> TitleRow(app, t, library, open = { open(t) }, play = { play(t) }) }
            }
        } else if (list.isEmpty()) {
            item(span = { GridItemSpan(maxLineSpan) }, key = "hint") {
                Text("Search for a film or show by its name, an actor, or a genre such as \"comedy movies\".", color = Palette.muted, style = MaterialTheme.typography.bodyMedium, modifier = Modifier.padding(vertical = 16.dp))
            }
        }
    }
}

private fun suggestionKey(s: Suggestion): String = when (s) {
    is Suggestion.Recent -> "recent:${s.text}"
    is Suggestion.OfCategory -> "cat:${s.category.key}:${s.kind}"
    is Suggestion.Person -> "person:${s.person.id}"
    is Suggestion.Title -> "title:${s.ref.id}"
}

@Composable
private fun SuggestionRow(s: Suggestion, onClick: () -> Unit) {
    val (icon, label, detail) = when (s) {
        is Suggestion.Recent -> Triple(R.drawable.ic_history, s.text, null)
        is Suggestion.OfCategory -> Triple(R.drawable.ic_catalog, "${s.category.label} ${if (s.kind == Kind.Movie) "movies" else "shows"}", "Category")
        is Suggestion.Person -> Triple(R.drawable.ic_person, s.person.name, "Person")
        is Suggestion.Title -> Triple(R.drawable.ic_movie, s.ref.name, s.ref.year)
    }
    Row(
        Modifier.fillMaxWidth().heightIn(min = 48.dp).clickable(onClick = onClick).padding(vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        AppIcon(icon, contentDescription = null, tint = Palette.muted, size = 20.dp)
        Column(Modifier.weight(1f)) {
            Text(label, color = Palette.text, style = MaterialTheme.typography.bodyLarge)
            detail?.let { Text(it, color = Palette.muted, style = MaterialTheme.typography.bodySmall) }
        }
    }
}

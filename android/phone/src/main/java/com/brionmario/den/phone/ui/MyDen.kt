package com.brionmario.den.phone.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.brionmario.den.data.historyTitles
import com.brionmario.den.drawings.AvatarDisc
import com.brionmario.den.model.Kind
import com.brionmario.den.model.TitleDetail
import com.brionmario.den.model.TitleRef
import com.brionmario.den.phone.PhoneApp

/** The most titles a row here shows; its arrow opens them all. */
private const val ROW = 12

/** My Den: whose it is, then what they left partway, saved and watched. */
@Composable
fun MyDenScreen(app: PhoneApp, open: (TitleRef) -> Unit, play: (TitleRef) -> Unit, openLibrary: (history: Boolean) -> Unit, onBrowse: () -> Unit) {
    val library by app.library.state.collectAsState()
    val profile = app.profiles.state.collectAsState().value.current
    val continuing = remember(library) { app.library.continueWatching(library).isNotEmpty() }
    val saved = remember(library.titles) { app.library.titles().take(ROW) }
    val watched = remember(library.history) { library.historyTitles().take(ROW) }
    val asked = app.requests.state.collectAsState().value.waiting.map { it.ref }.asReversed().distinctBy { it.id }
    // Shows need their episode lists to say whether a new one is out; they load in the background.
    val details = remember { mutableStateMapOf<String, TitleDetail>() }
    LaunchedEffect(saved.map { it.id }) {
        saved.filter { it.kind == Kind.Series && it.id !in details }.forEach { t -> quietly { app.catalog.detail(t) }?.let { details[t.id] = it } }
    }
    val now = remember { System.currentTimeMillis() }
    LazyColumn(contentPadding = PaddingValues(top = 4.dp, bottom = 24.dp), verticalArrangement = Arrangement.spacedBy(Spacing.section), modifier = Modifier.fillMaxSize()) {
        item(key = "who") {
            Row(
                Modifier.fillMaxWidth().clickable(onClickLabel = "Switch profile") { app.viewers.choosing.value = true }.padding(horizontal = Spacing.page, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(16.dp),
            ) {
                AvatarDisc(profile.avatar, 56.dp)
                Column {
                    Text(profile.name, style = MaterialTheme.typography.titleLarge, color = Palette.text)
                    Text("Switch profile", style = MaterialTheme.typography.bodyMedium, color = Palette.muted)
                }
            }
        }
        item(key = "folder") { FolderCard(app) }
        if (continuing) item(key = "continue") { ContinueShelf(app, open, play) }
        if (saved.isNotEmpty()) item(key = "saved") { Shelf("Watchlist", saved, open, info = { watchlistInfo(library, it, details[it.id], now) }, onMore = { openLibrary(false) }) }
        if (asked.isNotEmpty()) item(key = "asked") { Shelf("Asked for", asked, open) }
        if (watched.isNotEmpty()) item(key = "watched") { Shelf("Recently watched", watched, open, info = { resumeInfo(library, it) }, onMore = { openLibrary(true) }) }
        if (saved.isEmpty() && watched.isEmpty() && asked.isEmpty()) item(key = "empty") {
            Message("Nothing here yet", "What you save to your watchlist and what you watch shows up here.", action = "Find something", onAction = onBrowse)
        }
    }
}

package com.yeshandev.kinematv.ui

import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.tv.material3.FilterChip
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import com.yeshandev.kinematv.KinemaApp
import com.yeshandev.kinematv.R
import com.yeshandev.kinematv.data.FolderAddress
import com.yeshandev.kinematv.data.FolderFinder
import com.yeshandev.kinematv.data.FolderStatus
import com.yeshandev.kinematv.data.FolderTitle
import com.yeshandev.kinematv.model.Kind
import com.yeshandev.kinematv.model.Page
import com.yeshandev.kinematv.model.TitleRef
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/** "12 movies · 3 shows". */
private fun folderCount(titles: List<FolderTitle>): String {
    val movies = titles.count { it.ref.kind == Kind.Movie }
    val shows = titles.size - movies
    return listOfNotNull(
        if (movies == 1) "1 movie" else if (movies > 0) "$movies movies" else null,
        if (shows == 1) "1 show" else if (shows > 0) "$shows shows" else null,
    ).joinToString("  ·  ").ifEmpty { "No videos yet" }
}

/** The folder's movies or shows, newest first. Focus stays on the tab until Down. */
@Composable
internal fun FolderGrid(app: KinemaApp, kind: Kind, open: (TitleRef) -> Unit) {
    val folder by app.folder.state.collectAsState()
    val library by app.library.state.collectAsState()
    var openedId by rememberSaveable { mutableStateOf<String?>(null) }
    val titles = folder.titles.map { it.ref }.filter { it.kind == kind }
    if (titles.isEmpty()) {
        FolderEmpty(app, if (kind == Kind.Movie) "No movies in your folder" else "No shows in your folder")
        return
    }
    val page = Page(titles, more = false)
    androidx.compose.runtime.key(titles) {
        TitleGrid(
            cached = { page },
            load = { page },
            failed = "Can't open your folder",
            empty = "",
            openedId = openedId,
            onOpen = { openedId = it.id; open(it) },
            info = { resumeInfo(library, it) },
            takeFocus = false,
        )
    }
}

/** Nothing to show from the folder: still looking, the reason it failed, or how to add something. */
@Composable
internal fun FolderEmpty(app: KinemaApp, title: String) {
    when (val status = app.folder.status.collectAsState().value) {
        FolderStatus.Loading -> Message("Looking in your folder…")
        is FolderStatus.Failed -> Message("Can't open your folder", status.message, "Try again", { app.refreshFolder(now = true) })
        FolderStatus.Idle -> Message(title, "Add videos to the folder on your computer, then look again.", "Look again", { app.refreshFolder(now = true) })
    }
}

/** Settings › My folder: connects the folder a computer shares at home, then says what is in it. */
@Composable
internal fun FolderGroup(app: KinemaApp) {
    val folder by app.folder.state.collectAsState()
    val address = folder.address
    Column(verticalArrangement = Arrangement.spacedBy(18.dp)) {
        if (address == null) FolderSetup(app) else FolderConnected(app, address, folder.titles)
    }
}

@Composable
private fun FolderConnected(app: KinemaApp, address: FolderAddress, titles: List<FolderTitle>) {
    val prefs by app.settings.state.collectAsState()
    val status by app.folder.status.collectAsState()
    var leaving by remember { mutableStateOf(false) }
    val first = remember { FocusRequester() }
    // Just connected: the code box went away, so focus goes to the first button here.
    LaunchedEffect(Unit) { if (app.folderJustConnected) { app.folderJustConnected = false; runCatching { first.requestFocus() } } }
    Header("Connected to ${address.name}", folderCount(titles))
    (status as? FolderStatus.Failed)?.let { Text(it.message, style = MaterialTheme.typography.bodyMedium, color = Palette.error) }
    Row(horizontalArrangement = Arrangement.spacedBy(Spacing.buttons)) {
        OutlinedButton(onClick = { app.refreshFolder(now = true) }, modifier = Modifier.focusRequester(first)) {
            Text(if (status == FolderStatus.Loading) "Looking…" else "Look for new videos")
        }
        OutlinedButton(onClick = { leaving = true }) { Text("Disconnect") }
    }
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Label("Show on Home, Movies, Shows and Search")
        Row(horizontalArrangement = Arrangement.spacedBy(Spacing.buttons)) {
            listOf(false to "Everything", true to "Only my folder").forEach { (only, label) ->
                FilterChip(selected = prefs.folderOnly == only, onClick = { app.settings.update { it.copy(folderOnly = only) } }, colors = chipColors(), scale = chipScale()) { Text(label) }
            }
        }
    }
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Label("Naming your videos")
        Help("Movies: Tears of Steel (2012).mp4\nShows: Show name/Season 1/Show name S01E02.mkv\nSubtitles: the video's name, then .en.srt")
        Help("Your catalog gets the names, to find posters. The videos stay on your home network.")
    }
    if (leaving) {
        ConfirmDialog(
            icon = R.drawable.ic_folder,
            title = "Disconnect ${address.name}?",
            body = "Its videos leave this TV's lists. Nothing on the computer changes, and your places are kept.",
            first = "Stay connected",
            onFirst = { leaving = false },
            second = "Disconnect",
            onSecond = { leaving = false; app.folder.disconnect() },
            onDismiss = { leaving = false },
        )
    }
}

@Composable
private fun FolderSetup(app: KinemaApp) {
    val scope = rememberCoroutineScope()
    var found by remember { mutableStateOf<List<FolderFinder.Found>>(emptyList()) }
    LaunchedEffect(Unit) { app.finder.found().collect { found = it } }
    var host by remember { mutableStateOf<String?>(null) }
    var port by remember { mutableStateOf(FolderAddress.DEFAULT_PORT) }
    var name by remember { mutableStateOf("") }
    var typed by remember { mutableStateOf("") }
    var typing by remember { mutableStateOf(false) }
    var code by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val at = host
    fun pick(h: String, p: Int, n: String) { host = h; port = p; name = n; error = null }
    fun next() {
        val parsed = FolderAddress.parse(typed)
        if (parsed == null) error = "Type the address the computer shows, such as 192.168.1.20:8642." else pick(parsed.first, parsed.second, parsed.first)
    }
    fun connect() {
        if (busy || at == null) return
        if (code.length != 6) { error = "Type the six digits the computer shows."; return }
        busy = true
        scope.launch {
            try {
                app.connectFolder(at, port, code)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                error = e.message ?: "Couldn't connect."
            } finally {
                busy = false
            }
        }
    }

    Header("Play from your computer", "Plays the videos in a folder on your computer, over your home network.")
    if (at == null) {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Label("1. Share the folder")
            Help("On the computer, open \"Start The Den Server\" in The Den's server folder. It shows a six-digit code.")
        }
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Label("2. Pick your computer")
            if (found.isEmpty()) Help("Looking on this network…")
            Row(horizontalArrangement = Arrangement.spacedBy(Spacing.buttons)) {
                found.take(3).forEach { f -> OutlinedButton(onClick = { pick(f.host, f.port, f.name) }) { Text(f.name) } }
                if (!typing) OutlinedButton(onClick = { typing = true }) { Text("Type its address") }
            }
        }
        if (typing) {
            Field(typed, "192.168.1.20:8642", KeyboardType.Uri, onDone = ::next) { typed = it.trim().take(80); error = null }
            OutlinedButton(onClick = ::next) { Text("Next") }
        }
    } else {
        Label("3. Type the code from $name")
        Field(code, "Six-digit code", KeyboardType.Number, onDone = ::connect) { t -> code = t.filter(Char::isDigit).take(6); error = null }
        Row(horizontalArrangement = Arrangement.spacedBy(Spacing.buttons)) {
            OutlinedButton(onClick = ::connect) { Text(if (busy) "Connecting…" else "Connect") }
            OutlinedButton(onClick = { host = null; code = ""; error = null }) { Text("Pick another") }
        }
    }
    error?.let { Text(it, style = MaterialTheme.typography.bodyMedium, color = Palette.error) }
}

@Composable
private fun Help(text: String) = Text(text, style = MaterialTheme.typography.bodySmall, color = Palette.muted)

/** A one-line box that takes focus when it opens. */
@Composable
private fun Field(value: String, hint: String, keyboard: KeyboardType, onDone: () -> Unit, onChange: (String) -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val focus = remember { FocusRequester() }
    LaunchedEffect(Unit) { runCatching { focus.requestFocus() } }
    BasicTextField(
        value = value,
        onValueChange = onChange,
        singleLine = true,
        textStyle = MaterialTheme.typography.bodyLarge.copy(color = Palette.text),
        cursorBrush = SolidColor(Palette.accent),
        keyboardOptions = KeyboardOptions(keyboardType = keyboard, imeAction = ImeAction.Done),
        keyboardActions = KeyboardActions(onDone = { onDone() }),
        modifier = Modifier
            .fillMaxWidth()
            .focusRequester(focus)
            .dpadExit()
            .onFocusChanged { focused = it.isFocused }
            .border(2.dp, if (focused) Palette.accent else Palette.outline, RoundedCornerShape(8.dp))
            .padding(horizontal = 14.dp, vertical = 10.dp),
        decorationBox = { inner ->
            if (value.isEmpty()) Text(hint, color = Palette.muted)
            inner()
        },
    )
}

package com.yeshandev.kinematv.phone.ui

import androidx.compose.foundation.background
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
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.yeshandev.kinematv.data.FolderAddress
import com.yeshandev.kinematv.data.FolderFinder
import com.yeshandev.kinematv.data.FolderStatus
import com.yeshandev.kinematv.data.FolderTitle
import com.yeshandev.kinematv.model.Kind
import com.yeshandev.kinematv.model.TitleRef
import com.yeshandev.kinematv.phone.PhoneApp
import com.yeshandev.kinematv.phone.R
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/** "12 movies · 3 shows". */
internal fun folderCount(titles: List<FolderTitle>): String {
    val movies = titles.count { it.ref.kind == Kind.Movie }
    val shows = titles.size - movies
    return listOfNotNull(
        if (movies == 1) "1 movie" else if (movies > 0) "$movies movies" else null,
        if (shows == 1) "1 show" else if (shows > 0) "$shows shows" else null,
    ).joinToString(" · ").ifEmpty { "No videos yet" }
}

/** The folder's movies or shows, newest first. */
@Composable
internal fun FolderGrid(app: PhoneApp, kind: Kind, open: (TitleRef) -> Unit) {
    val folder by app.folder.state.collectAsState()
    val library by app.library.state.collectAsState()
    val titles = folder.titles.map { it.ref }.filter { it.kind == kind }
    if (titles.isEmpty()) {
        FolderEmpty(app, if (kind == Kind.Movie) "No movies in your folder" else "No shows in your folder")
        return
    }
    LazyVerticalGrid(
        columns = GridCells.Adaptive(minSize = 104.dp),
        contentPadding = PaddingValues(start = Spacing.page, end = Spacing.page, top = 8.dp, bottom = 24.dp),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp),
        modifier = Modifier.fillMaxSize(),
    ) {
        items(titles, key = { it.id }) { t -> PosterCard(t, onClick = { open(t) }, info = resumeInfo(library, t)) }
    }
}

/** Nothing to show from the folder: still looking, the reason it failed, or how to add something. */
@Composable
internal fun FolderEmpty(app: PhoneApp, title: String) {
    when (val status = app.folder.status.collectAsState().value) {
        FolderStatus.Loading -> Loading("Looking in your folder…")
        is FolderStatus.Failed -> Message("Can't open your folder", status.message, "Try again") { app.refreshFolder(now = true) }
        FolderStatus.Idle -> Message(title, "Add videos to the folder on your computer, then look again.", "Look again") { app.refreshFolder(now = true) }
    }
}

/** Says the folder can't be reached, above titles that were read earlier. Nothing while all is well. */
@Composable
internal fun FolderNotice(app: PhoneApp) {
    val status = app.folder.status.collectAsState().value as? FolderStatus.Failed ?: return
    Row(
        Modifier.padding(horizontal = Spacing.page).fillMaxWidth().background(Palette.surface, MaterialTheme.shapes.medium).padding(start = 16.dp, end = 4.dp, top = 4.dp, bottom = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(status.message, style = MaterialTheme.typography.bodySmall, color = Palette.text, modifier = Modifier.weight(1f))
        TextButton(onClick = { app.refreshFolder(now = true) }) { Text("Try again") }
    }
}

/** My Den's line for the folder: what is connected, or the way to connect one. */
@Composable
internal fun FolderCard(app: PhoneApp) {
    val folder by app.folder.state.collectAsState()
    val openSettings = LocalOpenSettings.current
    Row(
        Modifier.fillMaxWidth().clickable { openSettings("folder") }.padding(horizontal = Spacing.page, vertical = 8.dp).heightIn(min = 48.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        AppIcon(R.drawable.ic_folder, contentDescription = null, tint = Palette.accentHigh)
        Column(Modifier.weight(1f)) {
            Text("My folder", style = MaterialTheme.typography.bodyLarge, color = Palette.text)
            Text(folder.address?.let { "${it.name} · ${folderCount(folder.titles)}" } ?: "Play videos from your computer", style = MaterialTheme.typography.bodyMedium, color = Palette.muted)
        }
        AppIcon(R.drawable.ic_chevron_right, contentDescription = null, tint = Palette.muted, size = 18.dp)
    }
}

/** Settings › My folder: connects the folder a computer shares at home, then says what is in it. */
@Composable
internal fun FolderGroup(app: PhoneApp) {
    val folder by app.folder.state.collectAsState()
    val address = folder.address
    if (address == null) FolderSetup(app) else FolderConnected(app, address, folder.titles)
}

@Composable
private fun FolderConnected(app: PhoneApp, address: FolderAddress, titles: List<FolderTitle>) {
    val prefs by app.settings.state.collectAsState()
    val status by app.folder.status.collectAsState()
    var leaving by remember { mutableStateOf(false) }
    Section("Connected to ${address.name}") {
        Intro(folderCount(titles))
        (status as? FolderStatus.Failed)?.let { Text(it.message, style = MaterialTheme.typography.bodyMedium, color = Palette.error) }
        Row(horizontalArrangement = Arrangement.spacedBy(Spacing.buttons), verticalAlignment = Alignment.CenterVertically) {
            Button(onClick = { app.refreshFolder(now = true) }, enabled = status != FolderStatus.Loading) { Text(if (status == FolderStatus.Loading) "Looking…" else "Look for new videos") }
            OutlinedButton(onClick = { leaving = true }) { Text("Disconnect") }
        }
    }
    SwitchRow("Show only my folder", "Home, Movies, Shows and Search show just what you have.", prefs.folderOnly) { on -> app.settings.update { it.copy(folderOnly = on) } }
    Section("Naming your videos") {
        Hint("Movies: Tears of Steel (2012).mp4\nShows: Show name/Season 1/Show name S01E02.mkv\nSubtitles: the video's name, then .en.srt")
        Hint("Your catalog gets the names, to find posters. The videos stay on your home network.")
    }
    if (leaving) {
        AlertDialog(
            onDismissRequest = { leaving = false },
            title = { Text("Disconnect ${address.name}?") },
            text = { Text("Its videos leave this phone's lists. Nothing on the computer changes, and your places are kept.") },
            confirmButton = { TextButton(onClick = { leaving = false; app.folder.disconnect() }) { Text("Disconnect") } },
            dismissButton = { TextButton(onClick = { leaving = false }) { Text("Cancel") } },
        )
    }
}

@Composable
private fun FolderSetup(app: PhoneApp) {
    val scope = rememberCoroutineScope()
    var found by remember { mutableStateOf<List<FolderFinder.Found>>(emptyList()) }
    LaunchedEffect(Unit) { app.finder.found().collect { found = it } }
    var host by rememberSaveable { mutableStateOf<String?>(null) }
    var port by rememberSaveable { mutableStateOf(FolderAddress.DEFAULT_PORT) }
    var name by rememberSaveable { mutableStateOf("") }
    var typed by rememberSaveable { mutableStateOf("") }
    var code by rememberSaveable { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val at = host

    Intro("Play the videos in a folder on your computer, over your home network.")
    if (at == null) {
        Section("1. Share the folder") {
            Hint("On the computer, open \"Start The Den Server\" in The Den's server folder. It shows a six-digit code.")
        }
        Section("2. Pick your computer") {
            if (found.isEmpty()) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    CircularProgressIndicator(Modifier.heightIn(max = 20.dp), strokeWidth = 2.dp)
                    Hint("Looking on this network…")
                }
            }
            found.forEach { f ->
                OutlinedButton(onClick = { host = f.host; port = f.port; name = f.name; error = null }, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) { Text(f.name) }
            }
        }
        Section("Not listed? Type its address") {
            OutlinedTextField(
                value = typed, onValueChange = { typed = it; error = null }, singleLine = true, placeholder = { Text("192.168.1.20:8642") },
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri), modifier = Modifier.fillMaxWidth(),
            )
            Button(onClick = {
                val parsed = FolderAddress.parse(typed)
                if (parsed == null) error = "Type the address the computer shows, such as 192.168.1.20:8642."
                else { host = parsed.first; port = parsed.second; name = parsed.first; error = null }
            }, enabled = typed.isNotBlank()) { Text("Next") }
        }
    } else {
        Section("3. Type the code from $name") {
            OutlinedTextField(
                value = code, onValueChange = { t -> code = t.filter(Char::isDigit).take(6); error = null }, singleLine = true, label = { Text("Six-digit code") },
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.NumberPassword), modifier = Modifier.fillMaxWidth(),
            )
            Row(horizontalArrangement = Arrangement.spacedBy(Spacing.buttons)) {
                Button(enabled = code.length == 6 && !busy, onClick = {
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
                }) { Text(if (busy) "Connecting…" else "Connect") }
                TextButton(onClick = { host = null; code = ""; error = null }) { Text("Back") }
            }
        }
    }
    error?.let { Text(it, style = MaterialTheme.typography.bodyMedium, color = Palette.error) }
}

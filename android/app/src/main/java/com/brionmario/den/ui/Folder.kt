package com.brionmario.den.ui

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
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import com.brionmario.den.DenApp
import com.brionmario.den.R
import com.brionmario.den.data.FolderAddress
import com.brionmario.den.data.FolderFinder
import com.brionmario.den.data.FolderStatus
import com.brionmario.den.data.FolderTitle
import com.brionmario.den.model.Kind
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

/** Why the folder couldn't be opened, and a way to try again. */
@Composable
internal fun FolderFailed(app: DenApp) {
    val status = app.folder.status.collectAsState().value as? FolderStatus.Failed ?: return
    Message("Can't open your folder", status.message, "Try again", { app.refreshFolder(now = true) }, takeFocus = false)
}

/** Settings › My folder: connects the folder a computer shares at home, then says what is in it. */
@Composable
internal fun FolderGroup(app: DenApp) {
    val folder by app.folder.state.collectAsState()
    val address = folder.address
    Column(verticalArrangement = Arrangement.spacedBy(18.dp)) {
        if (address == null) FolderSetup(app) else FolderConnected(app, address, folder.titles)
    }
}

@Composable
private fun FolderConnected(app: DenApp, address: FolderAddress, titles: List<FolderTitle>) {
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
private fun FolderSetup(app: DenApp) {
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
            Help("On the computer, open \"Start Den Server\" in Den's server folder. It shows a six-digit code.")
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
            Field(typed, "192.168.1.20:8642", KeyboardOptions(keyboardType = KeyboardType.Uri), onDone = ::next) { typed = it.trim().take(80); error = null }
            OutlinedButton(onClick = ::next) { Text("Next") }
        }
    } else {
        Label("3. Type the code from $name")
        Field(code, "Six-digit code", KeyboardOptions(keyboardType = KeyboardType.Number), onDone = ::connect) { t -> code = t.filter(Char::isDigit).take(6); error = null }
        Row(horizontalArrangement = Arrangement.spacedBy(Spacing.buttons)) {
            OutlinedButton(onClick = ::connect) { Text(if (busy) "Connecting…" else "Connect") }
            OutlinedButton(onClick = { host = null; code = ""; error = null }) { Text("Pick another") }
        }
    }
    error?.let { Text(it, style = MaterialTheme.typography.bodyMedium, color = Palette.error) }
}

@Composable
private fun Help(text: String) = Text(text, style = MaterialTheme.typography.bodySmall, color = Palette.muted)

/** A one-line box that takes focus when it opens. The Right button goes to [right], when given: the box would keep it for its cursor. */
@Composable
internal fun Field(value: String, hint: String, keyboard: KeyboardOptions, onDone: () -> Unit, hidden: Boolean = false, right: FocusRequester? = null, onChange: (String) -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val focus = remember { FocusRequester() }
    LaunchedEffect(Unit) { runCatching { focus.requestFocus() } }
    BasicTextField(
        value = value,
        onValueChange = onChange,
        singleLine = true,
        textStyle = MaterialTheme.typography.bodyLarge.copy(color = Palette.text),
        cursorBrush = SolidColor(Palette.accent),
        keyboardOptions = keyboard.copy(imeAction = ImeAction.Done),
        visualTransformation = if (hidden) PasswordVisualTransformation() else VisualTransformation.None,
        keyboardActions = KeyboardActions(onDone = { onDone() }),
        modifier = Modifier
            .fillMaxWidth()
            .focusRequester(focus)
            .dpadExit()
            .onPreviewKeyEvent { e ->
                (right != null && e.key == Key.DirectionRight).also { if (it && e.type == KeyEventType.KeyDown) runCatching { right?.requestFocus() } }
            }
            .onFocusChanged { focused = it.isFocused }
            .border(2.dp, if (focused) Palette.accent else Palette.outline, RoundedCornerShape(8.dp))
            .padding(horizontal = 14.dp, vertical = 10.dp),
        decorationBox = { inner ->
            if (value.isEmpty()) Text(hint, color = Palette.muted)
            inner()
        },
    )
}

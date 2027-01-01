package com.brionmario.den.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusDirection
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.tv.material3.Border
import androidx.tv.material3.ClickableSurfaceDefaults
import androidx.tv.material3.Icon
import androidx.tv.material3.IconButton
import androidx.tv.material3.IconButtonDefaults
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Surface
import androidx.tv.material3.Text
import com.brionmario.den.DenApp
import com.brionmario.den.R
import com.brionmario.den.data.Accent
import com.brionmario.den.data.AppTheme
import com.brionmario.den.data.Avatar
import com.brionmario.den.data.ProfileStore
import com.brionmario.den.drawings.AvatarDisc
import com.brionmario.den.drawings.DenLogo
import com.brionmario.den.drawings.solid
import kotlinx.coroutines.launch

/** The editor's id for a profile that doesn't exist yet. */
private const val NEW_PROFILE = "new"

/** Six fit across a TV; more go on another row. */
private const val PROFILE_COLUMNS = 6
private val PROFILE_SIZE = 104.dp

/** The profile in use, at the end of the top bar: opens "Who's watching?". */
@Composable
internal fun ProfileButton(app: DenApp, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val now = app.profiles.state.collectAsState().value.current
    IconButton(
        onClick = onClick,
        modifier = modifier.semantics { contentDescription = "Profile: ${now.name}" },
        colors = IconButtonDefaults.colors(containerColor = Color.Transparent, focusedContainerColor = Palette.focus),
    ) { AvatarDisc(now.avatar, 32.dp) }
}

/** "Who's watching?": the profiles, and the way to add or change one. Focus starts on the one in use. */
@Composable
internal fun WhoScreen(app: DenApp, onPick: () -> Unit = {}) {
    val data by app.profiles.state.collectAsState()
    var editing by rememberSaveable { mutableStateOf(false) }
    var open by rememberSaveable { mutableStateOf<String?>(null) }
    // Where focus goes on coming back from the editor.
    var last by rememberSaveable { mutableStateOf<String?>(null) }
    open?.let { id ->
        ProfileEditor(app, id, onDone = { last = it; open = null })
        return
    }
    BackHandler(enabled = editing) { editing = false }
    val start = remember { FocusRequester() }
    val startOn = last?.takeIf { id -> data.profiles.any { it.id == id } } ?: data.currentId
    LaunchedEffect(Unit) {
        withFrameNanos { }
        runCatching { start.requestFocus() }
    }
    Column(
        Modifier.fillMaxSize().background(Palette.background).verticalScroll(rememberScrollState()).padding(horizontal = 48.dp, vertical = 32.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(28.dp, Alignment.CenterVertically),
    ) {
        DenLogo(72.dp, Palette.colors)
        Text(if (editing) "Edit profiles" else "Who\u2019s watching?", style = MaterialTheme.typography.headlineLarge, color = Palette.text)
        // The last tile, null, adds one. It goes away while editing.
        (data.profiles + if (editing) emptyList() else listOf(null)).chunked(PROFILE_COLUMNS).forEach { row ->
            Row(horizontalArrangement = Arrangement.spacedBy(28.dp)) {
                row.forEach { p ->
                    if (p == null) WhoTile("Add", "Add a profile", onClick = { open = NEW_PROFILE }) {
                        Box(Modifier.size(PROFILE_SIZE).background(Palette.surfaceHigh, CircleShape), contentAlignment = Alignment.Center) {
                            Icon(painterResource(R.drawable.ic_add), contentDescription = null, tint = Palette.text, modifier = Modifier.size(40.dp))
                        }
                    } else WhoTile(
                        p.name,
                        if (editing) "Edit ${p.name}" else p.name,
                        onClick = { if (editing) open = p.id else { onPick(); app.viewers.use(p.id) } },
                        modifier = if (p.id == startOn) Modifier.focusRequester(start) else Modifier,
                    ) {
                        AvatarDisc(p.avatar, PROFILE_SIZE)
                        if (editing) Box(Modifier.size(PROFILE_SIZE).background(Palette.background.copy(alpha = 0.6f), CircleShape), contentAlignment = Alignment.Center) {
                            Icon(painterResource(R.drawable.ic_edit), contentDescription = null, tint = Palette.text, modifier = Modifier.size(32.dp))
                        }
                    }
                }
            }
        }
        OutlinedButton(onClick = { editing = !editing }) {
            Icon(painterResource(if (editing) R.drawable.ic_check else R.drawable.ic_edit), contentDescription = null, modifier = Modifier.size(18.dp))
            Spacer(Modifier.width(8.dp))
            Text(if (editing) "Done" else "Edit profiles")
        }
    }
}

@Composable
private fun WhoTile(name: String, label: String, onClick: () -> Unit, modifier: Modifier = Modifier, picture: @Composable () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    Column(Modifier.width(116.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Ring(label, onClick, modifier.onFocusChanged { focused = it.isFocused }) { picture() }
        Text(name, style = MaterialTheme.typography.titleMedium, color = if (focused) Palette.text else Palette.muted, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/** Something round to pick: the focus white goes around it, as a fill would hide it. [chosen] has a thinner ring in the accent. */
@Composable
private fun Ring(label: String, onClick: () -> Unit, modifier: Modifier = Modifier, chosen: Boolean? = null, content: @Composable () -> Unit) = Surface(
    onClick = onClick,
    modifier = modifier.semantics { contentDescription = label; if (chosen != null) selected = chosen },
    shape = ClickableSurfaceDefaults.shape(CircleShape),
    colors = ClickableSurfaceDefaults.colors(containerColor = Color.Transparent, focusedContainerColor = Color.Transparent, pressedContainerColor = Color.Transparent),
    border = ClickableSurfaceDefaults.border(
        border = if (chosen == true) Border(BorderStroke(2.dp, Palette.accent), shape = CircleShape) else Border.None,
        focusedBorder = Border(BorderStroke(4.dp, Palette.focus), shape = CircleShape),
    ),
    scale = ClickableSurfaceDefaults.scale(focusedScale = FOCUS_GROWTH),
) { Box(Modifier.padding(6.dp), contentAlignment = Alignment.Center) { content() } }

/** A profile's name, animal and accent colour. Nothing changes until Save, which is always in view on the left. */
@Composable
private fun ProfileEditor(app: DenApp, id: String, onDone: (String) -> Unit) {
    val start = remember(id) { app.profiles.state.value.profiles.firstOrNull { it.id == id } ?: app.profiles.draft() }
    var name by rememberSaveable { mutableStateOf(start.name) }
    var avatar by rememberSaveable { mutableStateOf(start.avatar) }
    var accent by rememberSaveable { mutableStateOf(start.accent) }
    var typing by remember { mutableStateOf(false) }
    var removing by remember { mutableStateOf(false) }
    var problem by remember { mutableStateOf<String?>(null) }
    val nameRow = remember { FocusRequester() }
    val saveButton = remember { FocusRequester() }
    val chosenAnimal = remember { FocusRequester() }
    val chosenAccent = remember { FocusRequester() }
    BackHandler { if (typing) typing = false else onDone(id) }
    LaunchedEffect(typing) {
        if (typing) return@LaunchedEffect
        withFrameNanos { }
        runCatching { nameRow.requestFocus() }
    }
    fun save() {
        if (name.isBlank()) {
            problem = "Give the profile a name."
            typing = true
            return
        }
        app.viewers.saveProfile(start.with(name.trim(), avatar, accent))
        onDone(start.id)
    }
    Row(
        Modifier.fillMaxSize().background(Palette.background).padding(horizontal = 48.dp, vertical = 28.dp),
        horizontalArrangement = Arrangement.spacedBy(32.dp),
    ) {
        Column(
            Modifier
                .width(220.dp)
                .fillMaxHeight()
                // Coming back from the choices lands on Save, not on Cancel beside the accents.
                .focusProperties { onEnter = { if (requestedFocusDirection == FocusDirection.Left) saveButton.requestFocus() } }
                .focusGroup(),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(Spacing.buttons),
        ) {
            Text(if (id == NEW_PROFILE) "New profile" else "Edit profile", style = MaterialTheme.typography.headlineSmall, color = Palette.text)
            AvatarDisc(avatar, 112.dp, Modifier.padding(vertical = 4.dp))
            Button(onClick = ::save, modifier = Modifier.fillMaxWidth().focusRequester(saveButton)) { Centred("Save") }
            OutlinedButton(onClick = { onDone(id) }, modifier = Modifier.fillMaxWidth()) { Centred("Cancel") }
            if (app.viewers.removable(id)) OutlinedButton(onClick = { removing = true }, modifier = Modifier.fillMaxWidth()) { Centred("Remove") }
        }
        Column(
            Modifier
                .weight(1f)
                .fillMaxHeight()
                .background(Palette.panel, RoundedCornerShape(16.dp))
                // Coming in from Save lands on the name, not on whatever is level with the button.
                .focusProperties { onEnter = { if (requestedFocusDirection == FocusDirection.Right && !typing) nameRow.requestFocus() } }
                .focusGroup()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 28.dp, vertical = 24.dp),
            verticalArrangement = Arrangement.spacedBy(20.dp),
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Label("Name")
                // The TV's keyboard comes up with a text box, so there is one only while the name is typed.
                if (typing) Field(name, "Name", KeyboardOptions(capitalization = KeyboardCapitalization.Words), onDone = { typing = false }) {
                    name = it.take(ProfileStore.NAME_LIMIT)
                    problem = null
                } else NameRow(name, Modifier.focusRequester(nameRow)) { typing = true }
                problem?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = Palette.error) }
            }
            Column(Modifier.entersOn(chosenAnimal), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Label("Animal")
                Avatar.entries.chunked(AVATAR_COLUMNS).forEach { row ->
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        row.forEach { a -> Ring(a.name, onClick = { avatar = a }, if (a == avatar) Modifier.focusRequester(chosenAnimal) else Modifier, chosen = a == avatar) { AvatarDisc(a, 48.dp) } }
                    }
                }
            }
            Column(Modifier.entersOn(chosenAccent), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Label("Accent colour")
                Row(horizontalArrangement = Arrangement.spacedBy(20.dp)) {
                    Accent.entries.forEach { a ->
                        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
                            Ring(a.name, onClick = { accent = a }, if (a == accent) Modifier.focusRequester(chosenAccent) else Modifier, chosen = a == accent) { AccentDisc(a, 44.dp) }
                            Text(a.name, style = MaterialTheme.typography.labelMedium, color = if (a == accent) Palette.text else Palette.muted)
                        }
                    }
                }
            }
            if (id == app.profiles.state.collectAsState().value.currentId && app.account.state.collectAsState().value.rules.private) MoreOptions(app)
        }
    }
    if (removing) ConfirmDialog(
        icon = R.drawable.ic_close,
        title = "Remove ${start.name}?",
        body = "Their watchlist, history and places go too, on every device. This can\u2019t be undone.",
        first = "Keep",
        onFirst = { removing = false },
        second = "Remove",
        onSecond = { removing = false; app.viewers.removeProfile(id); onDone(id) },
        onDismiss = { removing = false },
    )
}

private const val AVATAR_COLUMNS = 5

/** Up or Down into a set of choices lands on the one that is chosen. */
private fun Modifier.entersOn(chosen: FocusRequester) = focusProperties {
    onEnter = { if (requestedFocusDirection == FocusDirection.Up || requestedFocusDirection == FocusDirection.Down) chosen.requestFocus() }
}.focusGroup()

@Composable
private fun Centred(label: String) = Text(label, modifier = Modifier.fillMaxWidth(), textAlign = androidx.compose.ui.text.style.TextAlign.Center)

/** The name as a row; OK opens the text box in its place. */
@Composable
private fun NameRow(name: String, modifier: Modifier, onClick: () -> Unit) = Surface(
    onClick = onClick,
    modifier = modifier.fillMaxWidth(),
    shape = ClickableSurfaceDefaults.shape(RoundedCornerShape(8.dp)),
    colors = ClickableSurfaceDefaults.colors(containerColor = Palette.raised, contentColor = Palette.text, focusedContainerColor = Palette.focus, focusedContentColor = Palette.onFocus),
    scale = ClickableSurfaceDefaults.scale(focusedScale = 1f),
) {
    Row(Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(name.ifBlank { "Type a name" }, style = MaterialTheme.typography.bodyLarge, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
        Icon(painterResource(R.drawable.ic_edit), contentDescription = null, modifier = Modifier.size(18.dp))
    }
}

/** An accent as a circle. Ink's is its near-black ground, as its accent is white. */
@Composable
private fun AccentDisc(accent: Accent, size: Dp) {
    val c = AppTheme.Default.colors(accent)
    val fill = if (accent == Accent.Ink) listOf(solid(c.background), solid(c.background)) else listOf(solid(c.accent), solid(c.mid))
    Box(Modifier.size(size).background(Brush.linearGradient(fill), CircleShape).border(1.dp, Palette.outline, CircleShape))
}

/**
 * The end of a private profile: its password shows what it keeps. Nothing here says so until it is typed, and the
 * computer checks it. The words stay plain on purpose. Each switch counts at once.
 */
@Composable
private fun MoreOptions(app: DenApp) {
    val state by app.account.state.collectAsState()
    var asking by remember { mutableStateOf(false) }
    Column(verticalArrangement = Arrangement.spacedBy(Spacing.buttons)) {
        // Without the right password the switch goes back by itself.
        SwitchRow("More options", null, asking || state.open) { next -> if (next) asking = true else app.viewers.closeAccount() }
        if (state.open) {
            val now = state.showing
            SwitchRow("Last watched", "Continue watching, and your place in each video.", now.history) { v -> app.viewers.showInAccount { it.copy(history = v) } }
            SwitchRow("Downloads", "What you asked for, and how it is coming along.", now.downloads) { v -> app.viewers.showInAccount { it.copy(downloads = v) } }
            SwitchRow("Searches", "Your last few searches.", now.searches) { v -> app.viewers.showInAccount { it.copy(searches = v) } }
        }
    }
    if (asking) PasswordDialog(app) { asking = false }
}

/** Asks for the password in a dialog, so its button can't be taken for the profile's Save. It closes once the password is right. */
@Composable
private fun PasswordDialog(app: DenApp, onDone: () -> Unit) {
    val scope = rememberCoroutineScope()
    // Never saved with the page.
    var password by remember { mutableStateOf("") }
    var problem by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    var shown by remember { mutableStateOf(false) }
    val eye = remember { FocusRequester() }
    fun submit() {
        if (busy || password.isEmpty()) return
        busy = true
        shown = false
        scope.launch {
            problem = app.viewers.openAccount(password)
            password = ""
            busy = false
            if (problem == null) onDone()
        }
    }
    ConfirmDialog(
        icon = R.drawable.ic_edit,
        title = "More options",
        body = "",
        first = "Continue",
        onFirst = ::submit,
        second = "Cancel",
        onSecond = onDone,
        onDismiss = onDone,
        wide = true,
        focusFirst = false,
    ) {
        Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            // Above the box, as the TV's keyboard covers what is under it, and in place of the label, so the box doesn't move.
            problem?.let { Text(it, style = MaterialTheme.typography.labelLarge, color = Palette.error) } ?: Label("Password")
            Row(horizontalArrangement = Arrangement.spacedBy(Spacing.buttons), verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.weight(1f)) {
                    Field(password, "Password", KeyboardOptions(keyboardType = KeyboardType.Password), onDone = ::submit, hidden = !shown, right = eye) { password = it; problem = null }
                }
                IconButton(
                    onClick = { shown = !shown },
                    modifier = Modifier.focusRequester(eye),
                    scale = IconButtonDefaults.scale(focusedScale = FOCUS_GROWTH),
                    colors = IconButtonDefaults.colors(focusedContainerColor = Palette.focus, focusedContentColor = Palette.onFocus),
                ) {
                    Icon(painterResource(if (shown) R.drawable.ic_eye_off else R.drawable.ic_eye), contentDescription = if (shown) "Hide password" else "Show password", modifier = Modifier.size(20.dp))
                }
            }
        }
    }
}

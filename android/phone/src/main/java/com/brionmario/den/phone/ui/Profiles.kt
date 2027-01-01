package com.brionmario.den.phone.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.brionmario.den.data.Accent
import com.brionmario.den.data.AppTheme
import com.brionmario.den.data.Avatar
import com.brionmario.den.data.Profile
import com.brionmario.den.data.ProfileStore
import com.brionmario.den.drawings.AvatarDisc
import com.brionmario.den.drawings.solid
import com.brionmario.den.phone.PhoneApp
import com.brionmario.den.phone.R
import kotlinx.coroutines.launch

/** "Who's watching?": the profiles, on their own page, and the way to add or change one. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun WhoScreen(app: PhoneApp) {
    val data by app.profiles.state.collectAsState()
    var editing by rememberSaveable { mutableStateOf(false) }
    var open by rememberSaveable { mutableStateOf<String?>(null) }
    open?.let { id ->
        ProfileEditor(app, id, onDone = { open = null })
        return
    }
    BackHandler(enabled = editing) { editing = false }
    Column(
        Modifier.fillMaxSize().background(Palette.background).safeDrawingPadding().verticalScroll(rememberScrollState()).padding(24.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(32.dp, Alignment.CenterVertically),
    ) {
        DenLogo(80.dp)
        Text(if (editing) "Edit profiles" else "Who\u2019s watching?", style = MaterialTheme.typography.headlineLarge, color = Palette.text, textAlign = TextAlign.Center)
        FlowRow(
            horizontalArrangement = Arrangement.spacedBy(24.dp, Alignment.CenterHorizontally),
            verticalArrangement = Arrangement.spacedBy(24.dp),
            modifier = Modifier.widthIn(max = 560.dp),
        ) {
            data.profiles.forEach { p ->
                WhoTile(p.name, label = if (editing) "Edit ${p.name}" else p.name, onClick = { if (editing) open = p.id else app.viewers.use(p.id) }) {
                    AvatarDisc(p.avatar, 104.dp)
                    if (editing) {
                        Box(Modifier.size(104.dp).background(Palette.background.copy(alpha = 0.6f), CircleShape), contentAlignment = Alignment.Center) {
                            AppIcon(R.drawable.ic_edit, contentDescription = null, size = 32.dp, tint = Palette.text)
                        }
                    }
                }
            }
            if (!editing) WhoTile("Add", label = "Add a profile", onClick = { open = Routes.NEW_PROFILE }) {
                Box(Modifier.size(104.dp).background(Palette.tonal, CircleShape), contentAlignment = Alignment.Center) {
                    AppIcon(R.drawable.ic_add, contentDescription = null, size = 40.dp, tint = Palette.text)
                }
            }
        }
        FilledTonalButton(onClick = { editing = !editing }, modifier = Modifier.heightIn(min = 48.dp)) {
            AppIcon(if (editing) R.drawable.ic_check else R.drawable.ic_edit, contentDescription = null, size = 18.dp)
            Spacer(Modifier.width(8.dp))
            Text(if (editing) "Done" else "Edit profiles")
        }
    }
}

@Composable
private fun WhoTile(name: String, label: String, onClick: () -> Unit, picture: @Composable () -> Unit) {
    Column(
        Modifier.width(112.dp).clip(MaterialTheme.shapes.large).clickable(onClickLabel = label, role = Role.Button, onClick = onClick).padding(vertical = 4.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Box { picture() }
        Text(name, style = MaterialTheme.typography.titleMedium, color = Palette.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/** The profile in use, at the top of every tab: its menu changes profile and opens Settings. */
@Composable
fun ProfileButton(app: PhoneApp, openProfile: (String) -> Unit, onSettings: () -> Unit) {
    val data by app.profiles.state.collectAsState()
    var open by remember { mutableStateOf(false) }
    Box {
        IconButton(onClick = { open = true }, modifier = Modifier.semantics { contentDescription = "Profile: ${data.current.name}" }) {
            AvatarDisc(data.current.avatar, 32.dp)
        }
        DropdownMenu(expanded = open, onDismissRequest = { open = false }, containerColor = Palette.surfaceHigh) {
            data.profiles.forEach { p ->
                DropdownMenuItem(
                    text = { Text(p.name) },
                    leadingIcon = { AvatarDisc(p.avatar, 28.dp) },
                    trailingIcon = if (p.id == data.current.id) { { AppIcon(R.drawable.ic_check, contentDescription = "In use") } } else null,
                    onClick = { open = false; if (p.id != data.current.id) app.viewers.use(p.id) },
                )
            }
            HorizontalDivider(color = Palette.outline)
            DropdownMenuItem(text = { Text("Edit profile") }, leadingIcon = { AppIcon(R.drawable.ic_edit, null) }, onClick = { open = false; openProfile(data.current.id) })
            DropdownMenuItem(text = { Text("Add a profile") }, leadingIcon = { AppIcon(R.drawable.ic_add, null) }, onClick = { open = false; openProfile(Routes.NEW_PROFILE) })
            DropdownMenuItem(text = { Text("Settings") }, leadingIcon = { AppIcon(R.drawable.ic_settings, null) }, onClick = { open = false; onSettings() })
        }
    }
}

/** A profile's name, animal and accent colour. [id] is one of the profiles, or [Routes.NEW_PROFILE]. Nothing changes until Save. */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
fun ProfileEditor(app: PhoneApp, id: String, onDone: () -> Unit) {
    val start = remember(id) { app.profiles.state.value.profiles.firstOrNull { it.id == id } ?: app.profiles.draft() }
    var name by rememberSaveable { mutableStateOf(start.name) }
    var avatar by rememberSaveable { mutableStateOf(start.avatar) }
    var accent by rememberSaveable { mutableStateOf(start.accent) }
    var removing by remember { mutableStateOf(false) }
    val isNew = id == Routes.NEW_PROFILE
    BackHandler(onBack = onDone)
    Column(Modifier.fillMaxSize().background(Palette.background).imePadding()) {
        TopAppBar(
            title = { Text(if (isNew) "New profile" else "Edit profile") },
            navigationIcon = { IconButton(onClick = onDone) { AppIcon(R.drawable.ic_close, contentDescription = "Close without saving") } },
            actions = { TextButton(onClick = { app.viewers.saveProfile(start.with(name, avatar, accent)); onDone() }, enabled = name.isNotBlank()) { Text("Save") } },
            colors = TopAppBarDefaults.topAppBarColors(containerColor = Palette.background),
        )
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).navigationBarsPadding().padding(horizontal = Spacing.page).padding(bottom = 32.dp),
            verticalArrangement = Arrangement.spacedBy(Spacing.section),
        ) {
            AvatarDisc(avatar, 112.dp, Modifier.align(Alignment.CenterHorizontally).padding(top = 8.dp))
            OutlinedTextField(
                value = name,
                onValueChange = { name = it.take(ProfileStore.NAME_LIMIT) },
                label = { Text("Name") },
                singleLine = true,
                keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Words, imeAction = ImeAction.Done),
                modifier = Modifier.fillMaxWidth(),
            )
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text("Animal", style = MaterialTheme.typography.titleMedium, color = Palette.text)
                FlowRow(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Avatar.entries.forEach { a ->
                        Box(
                            Modifier
                                .size(60.dp)
                                .border(3.dp, if (a == avatar) Palette.text else Color.Transparent, CircleShape)
                                .clip(CircleShape)
                                .selectable(selected = a == avatar, role = Role.RadioButton) { avatar = a }
                                .semantics { contentDescription = a.name },
                            contentAlignment = Alignment.Center,
                        ) { AvatarDisc(a, 48.dp) }
                    }
                }
            }
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text("Accent colour", style = MaterialTheme.typography.titleMedium, color = Palette.text)
                AccentRow(accent) { accent = it }
            }
            if (id == app.profiles.state.collectAsState().value.currentId && app.account.state.collectAsState().value.rules.private) MoreOptions(app)
            if (app.viewers.removable(id)) TextButton(onClick = { removing = true }) { Text("Remove this profile", color = Palette.error) }
        }
    }
    if (removing) AlertDialog(
        onDismissRequest = { removing = false },
        title = { Text("Remove ${start.name}?") },
        text = { Text("Their watchlist, history and places go too, on every device. This can\u2019t be undone.") },
        confirmButton = { TextButton(onClick = { removing = false; app.viewers.removeProfile(id); onDone() }) { Text("Remove", color = Palette.error) } },
        dismissButton = { TextButton(onClick = { removing = false }) { Text("Keep") } },
    )
}

/**
 * The end of a private profile: its password shows what it keeps. Nothing here says so until it is typed, and the
 * computer checks it. The words stay plain on purpose. Each switch counts at once.
 */
@Composable
private fun MoreOptions(app: PhoneApp) {
    val state by app.account.state.collectAsState()
    var asking by remember { mutableStateOf(false) }
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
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
private fun PasswordDialog(app: PhoneApp, onDone: () -> Unit) {
    val scope = rememberCoroutineScope()
    // Never saved with the page.
    var password by remember { mutableStateOf("") }
    var problem by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    var shown by remember { mutableStateOf(false) }
    val box = remember { FocusRequester() }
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
    AlertDialog(
        onDismissRequest = onDone,
        title = { Text("More options") },
        text = {
            LaunchedEffect(Unit) { runCatching { box.requestFocus() } }
            OutlinedTextField(
                value = password,
                onValueChange = { password = it; problem = null },
                label = { Text("Password") },
                singleLine = true,
                isError = problem != null,
                supportingText = problem?.let { { Text(it) } },
                visualTransformation = if (shown) VisualTransformation.None else PasswordVisualTransformation(),
                trailingIcon = {
                    IconButton(onClick = { shown = !shown }) {
                        AppIcon(if (shown) R.drawable.ic_eye_off else R.drawable.ic_eye, contentDescription = if (shown) "Hide password" else "Show password")
                    }
                },
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password, imeAction = ImeAction.Done),
                keyboardActions = KeyboardActions(onDone = { submit() }),
                modifier = Modifier.fillMaxWidth().focusRequester(box),
            )
        },
        confirmButton = { TextButton(onClick = ::submit, enabled = !busy && password.isNotEmpty()) { Text("Continue") } },
        dismissButton = { TextButton(onClick = onDone) { Text("Cancel") } },
    )
}

/** The accent colours, as big circles across the page. */
@Composable
private fun AccentRow(selected: Accent, onPick: (Accent) -> Unit) {
    Row(Modifier.fillMaxWidth().widthIn(max = 440.dp), horizontalArrangement = Arrangement.spacedBy(Spacing.buttons)) {
        Accent.entries.forEach { a ->
            val c = AppTheme.Default.colors(a)
            // Ink's circle is its near-black ground, as its accent is white.
            val fill = if (a == Accent.Ink) listOf(solid(c.background), solid(c.background)) else listOf(solid(c.accent), solid(c.mid))
            Column(
                Modifier.weight(1f).clip(MaterialTheme.shapes.medium).selectable(selected = a == selected, role = Role.RadioButton) { onPick(a) },
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Box(
                    Modifier.fillMaxWidth().aspectRatio(1f)
                        .border(3.dp, if (a == selected) Palette.text else Color.Transparent, CircleShape)
                        .padding(6.dp)
                        .background(Brush.linearGradient(fill), CircleShape)
                        .border(1.dp, Palette.edge, CircleShape),
                )
                Text(a.name, style = MaterialTheme.typography.labelMedium, color = if (a == selected) Palette.text else Palette.muted, maxLines = 1)
            }
        }
    }
}

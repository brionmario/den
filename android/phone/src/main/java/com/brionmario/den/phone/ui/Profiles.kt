package com.brionmario.den.phone.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Canvas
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
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.brionmario.den.data.AppTheme
import com.brionmario.den.data.Avatar
import com.brionmario.den.data.Profile
import com.brionmario.den.data.ProfileStore
import com.brionmario.den.phone.PhoneApp
import com.brionmario.den.phone.R
import kotlinx.coroutines.launch

/** A profile's animal on a disc in the animal's own colours. */
@Composable
fun AvatarDisc(avatar: Avatar, size: Dp, modifier: Modifier = Modifier) {
    val c = avatar.colors
    Canvas(modifier.size(size).clip(CircleShape)) {
        drawRect(Brush.linearGradient(listOf(solid(c.top), solid(c.bottom))))
        // Drawn on a square of 100.
        scale(this.size.width / 100f, Offset.Zero) { face(avatar, solid(c.fur), solid(c.dark), solid(c.shade)) }
    }
}

private fun DrawScope.face(avatar: Avatar, fur: Color, dark: Color, shade: Color) {
    fun dot(x: Float, y: Float, r: Float, c: Color = fur) = drawCircle(c, r, Offset(x, y))
    fun oval(x: Float, y: Float, w: Float, h: Float, c: Color = fur) = drawOval(c, Offset(x - w / 2, y - h / 2), Size(w, h))
    fun bar(x: Float, y: Float, w: Float, h: Float, c: Color = fur) = drawRoundRect(c, Offset(x - w / 2, y), Size(w, h), CornerRadius(w / 2))
    fun shape(c: Color = fur, vararg points: Pair<Float, Float>) = drawPath(
        Path().apply {
            points.forEachIndexed { i, (x, y) -> if (i == 0) moveTo(x, y) else lineTo(x, y) }
            close()
        },
        c,
    )
    fun eyes(y: Float, apart: Float = 9f, r: Float = 3.5f) { dot(50 - apart, y, r, dark); dot(50 + apart, y, r, dark) }
    fun nose(y: Float) = oval(50f, y, 10f, 7f, dark)
    when (avatar) {
        Avatar.Bear -> { dot(32f, 34f, 12f); dot(68f, 34f, 12f); dot(50f, 54f, 27f); eyes(52f); nose(61f) }
        Avatar.Cat -> { shape(fur, 25f to 24f, 46f to 40f, 25f to 58f); shape(fur, 75f to 24f, 54f to 40f, 75f to 58f); oval(50f, 55f, 52f, 46f); eyes(53f, 10f); nose(62f) }
        Avatar.Hare -> { bar(38f, 14f, 13f, 44f); bar(62f, 14f, 13f, 44f); dot(50f, 60f, 22f); eyes(59f, 8f); nose(68f) }
        Avatar.Dog -> {
            dot(50f, 53f, 25f)
            rotate(14f, Offset(28f, 34f)) { bar(28f, 30f, 15f, 38f, shade) }
            rotate(-14f, Offset(72f, 34f)) { bar(72f, 30f, 15f, 38f, shade) }
            eyes(50f); oval(50f, 61f, 13f, 9f, dark)
        }
        Avatar.Fox -> {
            shape(fur, 22f to 22f, 48f to 38f, 26f to 56f); shape(fur, 78f to 22f, 52f to 38f, 74f to 56f)
            shape(fur, 24f to 44f, 76f to 44f, 50f to 82f); oval(50f, 45f, 52f, 26f)
            eyes(49f, 11f); dot(50f, 77f, 5f, dark)
        }
        Avatar.Owl -> {
            shape(fur, 27f to 22f, 50f to 36f, 27f to 50f); shape(fur, 73f to 22f, 50f to 36f, 73f to 50f); oval(50f, 54f, 50f, 54f)
            dot(40f, 48f, 10f, dark); dot(60f, 48f, 10f, dark); dot(40f, 48f, 4f); dot(60f, 48f, 4f)
            shape(shade, 45f to 59f, 55f to 59f, 50f to 68f)
        }
        Avatar.Panda -> {
            dot(31f, 33f, 11f, dark); dot(69f, 33f, 11f, dark); dot(50f, 54f, 27f)
            oval(40f, 52f, 13f, 16f, dark); oval(60f, 52f, 13f, 16f, dark); dot(41f, 51f, 3f); dot(59f, 51f, 3f); nose(64f)
        }
        Avatar.Frog -> {
            dot(34f, 35f, 13f); dot(66f, 35f, 13f); oval(50f, 57f, 58f, 44f)
            dot(34f, 35f, 5.5f, dark); dot(66f, 35f, 5.5f, dark); drawRoundRect(dark, Offset(34f, 62f), Size(32f, 5f), CornerRadius(2.5f))
        }
        Avatar.Chick -> { bar(44f, 18f, 6f, 16f); bar(54f, 16f, 6f, 18f); dot(50f, 55f, 27f); eyes(50f, 12f); shape(shade, 42f to 57f, 58f to 57f, 50f to 68f) }
        Avatar.Mouse -> { dot(29f, 35f, 16f); dot(71f, 35f, 16f); dot(29f, 35f, 9f, shade); dot(71f, 35f, 9f, shade); oval(50f, 58f, 46f, 44f); eyes(55f, 8f); dot(50f, 68f, 4.5f, dark) }
    }
}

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
                WhoTile(p.name, label = if (editing) "Edit ${p.name}" else p.name, onClick = { if (editing) open = p.id else app.use(p.id) }) {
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
                    onClick = { open = false; if (p.id != data.current.id) app.use(p.id) },
                )
            }
            HorizontalDivider(color = Palette.outline)
            DropdownMenuItem(text = { Text("Edit profile") }, leadingIcon = { AppIcon(R.drawable.ic_edit, null) }, onClick = { open = false; openProfile(data.current.id) })
            DropdownMenuItem(text = { Text("Add a profile") }, leadingIcon = { AppIcon(R.drawable.ic_add, null) }, onClick = { open = false; openProfile(Routes.NEW_PROFILE) })
            DropdownMenuItem(text = { Text("Settings") }, leadingIcon = { AppIcon(R.drawable.ic_settings, null) }, onClick = { open = false; onSettings() })
        }
    }
}

/** A profile's name, animal and theme; a new one chooses between a few accents. [id] is one of the profiles, or [Routes.NEW_PROFILE]. Nothing changes until Save. */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
fun ProfileEditor(app: PhoneApp, id: String, onDone: () -> Unit) {
    val start = remember(id) { app.profiles.state.value.profiles.firstOrNull { it.id == id } ?: app.profiles.draft() }
    var name by rememberSaveable { mutableStateOf(start.name) }
    var avatar by rememberSaveable { mutableStateOf(start.avatar) }
    var theme by rememberSaveable { mutableStateOf(start.theme) }
    var removing by remember { mutableStateOf(false) }
    val isNew = id == Routes.NEW_PROFILE
    BackHandler(onBack = onDone)
    Column(Modifier.fillMaxSize().background(Palette.background).imePadding()) {
        TopAppBar(
            title = { Text(if (isNew) "New profile" else "Edit profile") },
            navigationIcon = { IconButton(onClick = onDone) { AppIcon(R.drawable.ic_close, contentDescription = "Close without saving") } },
            actions = { TextButton(onClick = { app.saveProfile(start.with(name, avatar, theme)); onDone() }, enabled = name.isNotBlank()) { Text("Save") } },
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
            if (isNew) Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text("Accent colour", style = MaterialTheme.typography.titleMedium, color = Palette.text)
                AccentRow(theme) { theme = it }
            } else Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text("Theme", style = MaterialTheme.typography.titleMedium, color = Palette.text)
                ThemeList(theme) { theme = it }
            }
            if (id == app.profiles.state.collectAsState().value.currentId && app.account.state.collectAsState().value.rules.private) MoreOptions(app)
            if (app.removable(id)) TextButton(onClick = { removing = true }) { Text("Remove this profile", color = Palette.error) }
        }
    }
    if (removing) AlertDialog(
        onDismissRequest = { removing = false },
        title = { Text("Remove ${start.name}?") },
        text = { Text("Their watchlist, history and places go too, on every device. This can\u2019t be undone.") },
        confirmButton = { TextButton(onClick = { removing = false; app.removeProfile(id); onDone() }) { Text("Remove", color = Palette.error) } },
        dismissButton = { TextButton(onClick = { removing = false }) { Text("Keep") } },
    )
}

/**
 * The end of a private profile: its password shows what it keeps. Nothing here says so until it is typed, and the
 * computer checks it. The words stay plain on purpose.
 */
@Composable
private fun MoreOptions(app: PhoneApp) {
    val state by app.account.state.collectAsState()
    val scope = rememberCoroutineScope()
    var on by remember { mutableStateOf(state.open) }
    // Never saved with the page.
    var password by remember { mutableStateOf("") }
    var problem by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    val box = remember { FocusRequester() }
    fun submit() {
        if (busy || password.isEmpty()) return
        busy = true
        scope.launch {
            problem = app.openAccount(password)
            password = ""
            busy = false
        }
    }
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        SwitchRow("More options", null, on) { next ->
            on = next
            problem = null
            password = ""
            if (!next) app.closeAccount()
        }
        if (on && !state.open) {
            LaunchedEffect(Unit) { runCatching { box.requestFocus() } }
            OutlinedTextField(
                value = password,
                onValueChange = { password = it; problem = null },
                label = { Text("Password") },
                singleLine = true,
                isError = problem != null,
                supportingText = problem?.let { { Text(it) } },
                visualTransformation = PasswordVisualTransformation(),
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password, imeAction = ImeAction.Done),
                keyboardActions = KeyboardActions(onDone = { submit() }),
                modifier = Modifier.fillMaxWidth().focusRequester(box),
            )
            FilledTonalButton(onClick = ::submit, enabled = !busy && password.isNotEmpty(), modifier = Modifier.heightIn(min = 48.dp)) { Text("Continue") }
        }
        if (on && state.open) {
            val now = state.showing
            SwitchRow("Last watched", "Continue watching, and your place in each video.", now.history) { v -> app.showInAccount { it.copy(history = v) } }
            SwitchRow("Downloads", "What you asked for, and how it is coming along.", now.downloads) { v -> app.showInAccount { it.copy(downloads = v) } }
            SwitchRow("Searches", "Your last few searches.", now.searches) { v -> app.showInAccount { it.copy(searches = v) } }
        }
    }
}

/** The few accents a new profile chooses from, as big circles across the page. */
@Composable
private fun AccentRow(selected: AppTheme, onPick: (AppTheme) -> Unit) {
    Row(Modifier.fillMaxWidth().widthIn(max = 440.dp), horizontalArrangement = Arrangement.spacedBy(Spacing.buttons)) {
        AppTheme.accents.forEach { t ->
            val c = t.colors
            // Ink's circle is its near-black ground, as its accent is white.
            val fill = if (t == AppTheme.Ink) listOf(solid(c.background), solid(c.background)) else listOf(solid(c.accent), solid(c.mid))
            Column(
                Modifier.weight(1f).clip(MaterialTheme.shapes.medium).selectable(selected = t == selected, role = Role.RadioButton) { onPick(t) },
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Box(
                    Modifier.fillMaxWidth().aspectRatio(1f)
                        .border(3.dp, if (t == selected) Palette.text else Color.Transparent, CircleShape)
                        .padding(6.dp)
                        .background(Brush.linearGradient(fill), CircleShape)
                        .border(1.dp, Palette.edge, CircleShape),
                )
                Text(t.label, style = MaterialTheme.typography.labelMedium, color = if (t == selected) Palette.text else Palette.muted, maxLines = 1)
            }
        }
    }
}

/** The themes, each with its colours. */
@Composable
fun ThemeList(selected: AppTheme, onPick: (AppTheme) -> Unit) {
    Column {
        AppTheme.entries.forEach { t ->
            Row(
                Modifier.fillMaxWidth().heightIn(min = 60.dp).clip(MaterialTheme.shapes.medium)
                    .background(if (t == selected) Palette.tonal else Color.Transparent)
                    .selectable(selected = t == selected, role = Role.RadioButton) { onPick(t) }
                    .padding(horizontal = 12.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(16.dp),
            ) {
                Row(horizontalArrangement = Arrangement.spacedBy((-8).dp)) {
                    listOf(t.colors.wall, t.colors.mid, t.colors.accent).forEach { Box(Modifier.size(28.dp).background(solid(it), CircleShape).border(1.dp, Palette.background, CircleShape)) }
                }
                Column(Modifier.weight(1f)) {
                    Text(t.label, style = MaterialTheme.typography.bodyLarge, color = Palette.text)
                    Text(t.help, style = MaterialTheme.typography.bodySmall, color = if (t == selected) Palette.text else Palette.muted)
                }
                if (t == selected) AppIcon(R.drawable.ic_check, contentDescription = null, tint = Palette.text)
            }
        }
    }
}

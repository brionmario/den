package com.yeshandev.kinematv.phone.ui

import androidx.compose.foundation.layout.navigationBarsPadding
import android.content.ActivityNotFoundException
import android.content.Intent
import androidx.core.net.toUri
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
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateMapOf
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import com.yeshandev.kinematv.core.commonLanguages
import com.yeshandev.kinematv.core.languageName
import com.yeshandev.kinematv.data.AppRelease
import com.yeshandev.kinematv.data.DebridService
import com.yeshandev.kinematv.data.Indexer
import com.yeshandev.kinematv.data.MetadataProvider
import com.yeshandev.kinematv.data.PlayMode
import com.yeshandev.kinematv.data.ProviderException
import com.yeshandev.kinematv.data.Secret
import com.yeshandev.kinematv.data.SkipMode
import com.yeshandev.kinematv.data.SubtitleSize
import com.yeshandev.kinematv.data.SubtitleStyle
import com.yeshandev.kinematv.data.UpdateCheck
import com.yeshandev.kinematv.data.Updater
import com.yeshandev.kinematv.phone.BuildConfig
import com.yeshandev.kinematv.phone.PhoneApp
import com.yeshandev.kinematv.phone.R
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import java.util.Locale

private const val SITE = "https://kinematv.yeshandev.com"

/** The settings pages, each one job. */
private enum class Group(val label: String, val icon: Int) {
    Folder("My folder", R.drawable.ic_folder),
    Debrid("Debrid account", R.drawable.ic_key),
    Playback("Playback", R.drawable.ic_play),
    Subtitles("Subtitles and audio", R.drawable.ic_captions),
    Theme("Theme", R.drawable.ic_palette),
    Catalog("Catalog", R.drawable.ic_catalog),
    Sources("Sources", R.drawable.ic_sources),
    About("About", R.drawable.ic_info),
}

/**
 * Settings: a list of pages, as Android's own settings are; each opens on its own.
 * [startOn] opens one page at once by name, such as "debrid" when a title had no key
 * to play with; Back then leaves Settings.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SettingsScreen(app: PhoneApp, onBack: () -> Unit, startOn: String? = null) {
    val fixed = remember(startOn) { Group.entries.firstOrNull { it.name.equals(startOn, ignoreCase = true) } }
    var group by rememberSaveable { mutableStateOf(fixed) }
    BackHandler(enabled = group != null && fixed == null) { group = null }
    val prefs by app.settings.state.collectAsState()
    val profiles by app.profiles.state.collectAsState()
    val folder by app.folder.state.collectAsState()
    Column(Modifier.fillMaxSize().background(Palette.background)) {
        TopAppBar(
            title = { Text(group?.label ?: "Settings") },
            navigationIcon = {
                IconButton(onClick = { if (group != null && fixed == null) group = null else onBack() }) {
                    AppIcon(R.drawable.ic_back, contentDescription = "Back")
                }
            },
            colors = TopAppBarDefaults.topAppBarColors(containerColor = Palette.background),
        )
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberScrollState()).navigationBarsPadding().padding(horizontal = Spacing.page).padding(bottom = 32.dp),
            verticalArrangement = Arrangement.spacedBy(Spacing.section),
        ) {
            when (group) {
                null -> Column {
                    Group.entries.forEach { g ->
                        val summary = when (g) {
                            Group.Folder -> folder.address?.name ?: "Play videos from your computer"
                            Group.Debrid -> prefs.debrid.label + if (app.secrets.has(prefs.debrid.secret)) "" else " · no ${prefs.debrid.noun} yet"
                            Group.Playback -> prefs.playMode.label
                            Group.Subtitles -> prefs.subtitleLanguages.joinToString(", ") { languageName(it) ?: it }
                            Group.Theme -> profiles.current.theme.label
                            Group.Catalog -> "${prefs.providers.first().label} first"
                            Group.Sources -> prefs.indexer.label
                            Group.About -> "Version ${BuildConfig.VERSION_NAME}"
                        }
                        GroupRow(g.label, summary, g.icon) { group = g }
                    }
                }
                Group.Folder -> FolderGroup(app)
                Group.Debrid -> DebridGroup(app)
                Group.Playback -> PlaybackGroup(app)
                Group.Subtitles -> SubtitlesGroup(app)
                Group.Theme -> Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("For ${profiles.current.name}. Each profile has its own.", style = MaterialTheme.typography.bodyMedium, color = Palette.muted)
                    ThemeList(profiles.current.theme) { app.saveProfile(profiles.current.with(theme = it)) }
                }
                Group.Catalog -> CatalogGroup(app)
                Group.Sources -> SourcesGroup(app)
                Group.About -> AboutGroup(app)
            }
        }
    }
}

@Composable
private fun GroupRow(title: String, summary: String, icon: Int, onClick: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().heightIn(min = 64.dp).clip(RoundedCornerShape(12.dp)).clickable(onClick = onClick).padding(horizontal = 8.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        AppIcon(icon, contentDescription = null, tint = Palette.accentHigh)
        Column(Modifier.weight(1f)) {
            Text(title, style = MaterialTheme.typography.bodyLarge, color = Palette.text)
            Text(summary, style = MaterialTheme.typography.bodySmall, color = Palette.muted, maxLines = 1)
        }
        AppIcon(R.drawable.ic_chevron_right, contentDescription = null, tint = Palette.muted, size = 18.dp)
    }
}

@Composable
internal fun Intro(text: String) {
    Text(text, style = MaterialTheme.typography.bodyMedium, color = Palette.muted)
}

@Composable
private fun Label(text: String) {
    Text(text, style = MaterialTheme.typography.titleSmall, color = Palette.text)
}

@Composable
internal fun Hint(text: String) {
    Text(text, style = MaterialTheme.typography.bodySmall, color = Palette.muted)
}

@Composable
internal fun Section(label: String, content: @Composable () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Label(label)
        content()
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun <T> Choice(options: List<T>, selected: T, label: (T) -> String, onSelect: (T) -> Unit) {
    FlowRow(horizontalArrangement = Arrangement.spacedBy(Spacing.buttons), verticalArrangement = Arrangement.spacedBy(Spacing.buttons)) {
        options.forEach { option ->
            FilterChip(selected = option == selected, onClick = { onSelect(option) }, label = { Text(label(option)) }, modifier = Modifier.heightIn(min = 40.dp))
        }
    }
}

/** A list of choices, each with a line of help; the picked one is ticked. */
@Composable
private fun <T> Choices(options: List<T>, selected: T, label: (T) -> String, help: (T) -> String, onSelect: (T) -> Unit) {
    Column(Modifier.fillMaxWidth().background(Palette.surface, RoundedCornerShape(12.dp))) {
        options.forEach { option -> ChoiceRowCompact(label(option), help(option), option == selected) { onSelect(option) } }
    }
}

@Composable
private fun ChoiceRowCompact(label: String, detail: String?, selected: Boolean, onClick: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().heightIn(min = 52.dp).clickable(onClick = onClick).padding(horizontal = 16.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Box(
            Modifier.size(20.dp).background(if (selected) Palette.accent else Color.Transparent, CircleShape)
                .then(if (selected) Modifier else Modifier.border(2.dp, Palette.muted, CircleShape)),
            contentAlignment = Alignment.Center,
        ) { if (selected) AppIcon(R.drawable.ic_check, contentDescription = null, tint = Palette.onAccent, size = 12.dp) }
        Column(Modifier.weight(1f)) {
            Text(label, style = MaterialTheme.typography.bodyLarge, color = Palette.text, fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal)
            detail?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = Palette.muted) }
        }
    }
}

@Composable
internal fun SwitchRow(title: String, body: String, checked: Boolean, onChange: (Boolean) -> Unit) {
    Row(
        Modifier.fillMaxWidth().heightIn(min = 56.dp).clickable { onChange(!checked) }.padding(vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Column(Modifier.weight(1f)) {
            Text(title, style = MaterialTheme.typography.bodyLarge, color = Palette.text)
            Text(body, style = MaterialTheme.typography.bodySmall, color = Palette.muted)
        }
        Switch(checked = checked, onCheckedChange = onChange)
    }
}

/** The TV's key help ends with a pointer to its phone page; here the phone is the place. */
private fun phoneHelp(help: String) = help.substringBefore(" Easiest from your phone")

@Composable
private fun DebridGroup(app: PhoneApp) {
    val prefs by app.settings.state.collectAsState()
    var pending by remember { mutableStateOf<DebridService?>(null) }
    var revision by remember { mutableIntStateOf(0) }
    val results = remember { mutableStateMapOf<Secret, Check?>() }
    val hasKey = remember(revision) { DebridService.entries.associateWith { app.secrets.has(it.secret) } }
    val shown = pending ?: prefs.debrid
    val use = { s: DebridService -> app.settings.update { it.copy(debrid = s) } }
    Intro("For online sources: what isn't in your folder. Sources play through the service you pick. Each keeps its own key.")
    Section("Play through") {
        Column(Modifier.fillMaxWidth().background(Palette.surface, RoundedCornerShape(12.dp))) {
            DebridService.entries.forEach { s ->
                val check = results[s.secret]
                val status = when {
                    !hasKey.getValue(s) -> "No ${s.noun} yet"
                    check == Check.Ok -> "Connected"
                    check == Check.Checking -> "Checking…"
                    check is Check.Failed -> "Check failed"
                    else -> "${s.noun.cap()} saved"
                }
                ChoiceRowCompact(s.label, if (s == prefs.debrid) "In use · $status" else status, s == prefs.debrid) {
                    if (hasKey.getValue(s)) {
                        pending = null
                        use(s)
                    } else {
                        pending = s
                    }
                }
            }
        }
    }
    Section(if (pending != null) "${shown.label} ${shown.noun} · not in use yet" else "${shown.label} ${shown.noun}") {
        key(shown) {
            AccountCard(
                app,
                shown.secret,
                check = { app.playback.check(shown) },
                help = phoneHelp(shown.help),
                onChanged = {
                    app.playback.onCredentialChanged()
                    revision++
                },
                noun = shown.noun,
                startEditing = pending == shown && !hasKey.getValue(shown),
                onCancel = { if (pending == shown) pending = null },
                onResult = { r ->
                    results[shown.secret] = r
                    if (r == Check.Ok && pending == shown) {
                        use(shown)
                        pending = null
                    }
                },
            )
        }
    }
}

@Composable
private fun PlaybackGroup(app: PhoneApp) {
    val prefs by app.settings.state.collectAsState()
    Section("When you press Play") {
        Choices(PlayMode.entries, prefs.playMode, { it.label }, { it.help }) { mode -> app.settings.update { it.copy(playMode = mode) } }
    }
    Section("Skip intros and recaps") {
        Choices(SkipMode.entries, prefs.skipMode, { it.label }, { it.help }) { mode -> app.settings.update { it.copy(skipMode = mode) } }
        Hint("Times come from IntroDB, a shared list kept by viewers, and also say when the credits start. It gets the IMDb ID, season and episode you play.")
    }
    Column {
        SwitchRow("Play the next episode", "Counts down from 10 when the credits start.", prefs.autoplayNext) { on ->
            app.settings.update { it.copy(autoplayNext = on) }
        }
        SwitchRow(
            "External player",
            "For formats this phone can't play, such as DTS audio. That app gets the debrid link, and progress isn't tracked.",
            prefs.externalPlayer,
        ) { on -> app.settings.update { it.copy(externalPlayer = on) } }
    }
}

@Composable
private fun SourcesGroup(app: PhoneApp) {
    val prefs by app.settings.state.collectAsState()
    Intro("One public indexer is asked for streams. No account details are sent to it.")
    Section("Indexer") {
        Choice(Indexer.entries, prefs.indexer, { it.label }) { choice -> app.settings.update { it.copy(indexer = choice) } }
    }
}

@Composable
private fun CatalogGroup(app: PhoneApp) {
    val prefs by app.settings.state.collectAsState()
    Intro("The first provider runs browse and search; the other only fills in missing details.")
    Section("Browse and search with") {
        Choice(MetadataProvider.entries, prefs.providers.first(), { "${it.label} first" }) { first ->
            app.settings.update { p -> p.copy(providers = listOf(first) + p.providers.filter { it != first }) }
        }
    }
    Section("TMDB account (optional)") {
        AccountCard(
            app,
            Secret.Tmdb,
            check = { app.catalog.checkTmdb() },
            // Another catalog may know the folder's names that the last one didn't.
            onChanged = { app.folder.retryMissed(); app.refreshFolder(now = true) },
            help = "Copy the API Read Access Token from themoviedb.org/settings/api. " +
                "This product uses the TMDB API but is not endorsed or certified by TMDB.",
        )
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun SubtitlesGroup(app: PhoneApp) {
    val prefs by app.settings.state.collectAsState()
    val all = remember { commonLanguages() }
    fun name(code: String) = all.firstOrNull { it.code == code }?.name ?: languageName(code) ?: code.uppercase()
    val codes = prefs.subtitleLanguages
    var editing by remember { mutableStateOf<String?>(null) }
    var picking by remember { mutableStateOf<Picking?>(null) }
    Intro("While watching, change tracks with Subtitles in the player.")
    Column {
        SwitchRow("Subtitles on when available", "Forced subtitles for foreign dialogue always show.", prefs.autoSubtitles) { on ->
            app.settings.update { it.copy(autoSubtitles = on) }
        }
    }
    Section("Subtitle languages, most wanted first") {
        FlowRow(horizontalArrangement = Arrangement.spacedBy(Spacing.buttons), verticalArrangement = Arrangement.spacedBy(Spacing.buttons)) {
            codes.forEachIndexed { i, code ->
                FilterChip(selected = editing == code, onClick = { editing = if (editing == code) null else code }, label = { Text("${i + 1} · ${name(code)}") })
            }
            FilterChip(selected = false, onClick = { picking = Picking.Subtitle }, label = { Text("Add language") })
        }
        val e = editing?.takeIf { it in codes }
        if (e != null) {
            Row(horizontalArrangement = Arrangement.spacedBy(Spacing.buttons)) {
                val i = codes.indexOf(e)
                if (i > 0) {
                    OutlinedButton(onClick = {
                        app.settings.update { p -> p.copy(subtitleLanguages = p.subtitleLanguages.toMutableList().apply { add(i - 1, removeAt(i)) }) }
                    }) { Text("Move earlier") }
                }
                // At least one language stays: search needs one.
                if (codes.size > 1) {
                    OutlinedButton(
                        onClick = {
                            editing = null
                            app.settings.update { p -> p.copy(subtitleLanguages = p.subtitleLanguages - e) }
                        },
                        colors = ButtonDefaults.outlinedButtonColors(contentColor = Palette.error),
                    ) { Text("Remove") }
                }
                TextButton(onClick = { editing = null }) { Text("Done") }
            }
        } else {
            Hint("Tap a language to move it earlier or remove it.")
        }
    }
    Section("Audio language") {
        val shown = listOf<String?>(null) + (codes + listOfNotNull(prefs.audioLanguage)).distinct()
        FlowRow(horizontalArrangement = Arrangement.spacedBy(Spacing.buttons), verticalArrangement = Arrangement.spacedBy(Spacing.buttons)) {
            shown.forEach { code ->
                FilterChip(
                    selected = prefs.audioLanguage == code,
                    onClick = { app.settings.update { it.copy(audioLanguage = code) } },
                    label = { Text(code?.let(::name) ?: "Video's default") },
                )
            }
            FilterChip(selected = false, onClick = { picking = Picking.Audio }, label = { Text("Other") })
        }
    }
    Section("Subtitle style") {
        Choice(SubtitleStyle.entries, prefs.subtitleStyle, { it.label }) { style -> app.settings.update { it.copy(subtitleStyle = style) } }
        Choice(SubtitleSize.entries, prefs.subtitleSize, { it.label }) { size -> app.settings.update { it.copy(subtitleSize = size) } }
    }
    Section("OpenSubtitles (optional)") {
        var hasKey by remember { mutableStateOf(app.secrets.has(Secret.OpenSubtitlesKey)) }
        AccountCard(
            app,
            Secret.OpenSubtitlesKey,
            check = { app.openSubtitles.checkKey() },
            onChanged = {
                app.openSubtitles.reset()
                hasKey = app.secrets.has(Secret.OpenSubtitlesKey)
            },
            help = "Finds subtitles from the player when a video has none in your language. Uses your own free API key, from API consumers in your opensubtitles.com profile.",
        )
        if (hasKey) LoginCard(app)
    }
    picking?.let { p ->
        val exclude = if (p == Picking.Subtitle) codes else listOfNotNull(prefs.audioLanguage) + codes
        LanguageDialog(
            title = if (p == Picking.Subtitle) "Add a subtitle language" else "Audio language",
            options = all.filter { it.code !in exclude }.map { it.code to it.name },
            onPick = { code ->
                if (p == Picking.Subtitle) app.settings.update { s -> s.copy(subtitleLanguages = (s.subtitleLanguages + code).distinct()) }
                else app.settings.update { it.copy(audioLanguage = code) }
                picking = null
            },
            onCancel = { picking = null },
        )
    }
}

private enum class Picking { Subtitle, Audio }

@Composable
private fun LanguageDialog(title: String, options: List<Pair<String, String>>, onPick: (String) -> Unit, onCancel: () -> Unit) {
    AlertDialog(
        onDismissRequest = onCancel,
        title = { Text(title) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState())) {
                options.forEach { (code, name) ->
                    Text(
                        name,
                        style = MaterialTheme.typography.bodyLarge,
                        color = Palette.text,
                        modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp).clickable { onPick(code) }.padding(vertical = 12.dp),
                    )
                }
            }
        },
        confirmButton = {},
        dismissButton = { TextButton(onClick = onCancel) { Text("Cancel") } },
        containerColor = Palette.surface,
    )
}

private sealed interface Check {
    data object Checking : Check
    data object Ok : Check
    data class Failed(val message: String) : Check
}

/**
 * One account key: connected, saved, failed or missing, with Add/Replace and Remove.
 * The key box appears only while adding one, and a saved key is never shown again.
 */
@Composable
private fun AccountCard(
    app: PhoneApp,
    secret: Secret,
    check: suspend () -> Unit,
    help: String,
    onChanged: () -> Unit = {},
    noun: String = "token",
    startEditing: Boolean = false,
    onCancel: () -> Unit = {},
    onResult: (Check?) -> Unit = {},
) {
    var saved by remember(secret) { mutableStateOf(app.secrets.has(secret)) }
    var result by remember(secret) { mutableStateOf<Check?>(null) }
    var editing by remember(secret) { mutableStateOf(startEditing) }
    var attempt by remember(secret) { mutableIntStateOf(0) }
    LaunchedEffect(result) { onResult(result) }
    LaunchedEffect(secret, saved, attempt) {
        if (!saved) {
            result = null
            return@LaunchedEffect
        }
        result = Check.Checking
        result = try {
            check()
            Check.Ok
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Check.Failed(e.message ?: "The service didn't accept it.")
        }
    }
    val r = result
    val (dot, title, detail) = when {
        !saved -> Triple(Palette.muted, "Not connected", "No $noun on this phone yet.")
        r == Check.Checking -> Triple(Palette.accent, "Checking…", "${noun.cap()} saved on this phone.")
        r == Check.Ok -> Triple(Palette.ok, "Connected", "${noun.cap()} saved on this phone · checked just now")
        r is Check.Failed -> Triple(Palette.error, "Check failed", r.message)
        else -> Triple(Palette.accent, "${noun.cap()} saved", "Saved on this phone.")
    }
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        StatusCard(dot, title, detail, if (editing) null else { {
            run {
                if (!saved) Button(onClick = { editing = true }) { Text("Add $noun") }
                else OutlinedButton(onClick = { editing = true }) { Text("Replace $noun") }
                if (r is Check.Failed) OutlinedButton(onClick = { attempt++ }) { Text("Check again") }
                if (saved) {
                    TextButton(
                        onClick = {
                            app.secrets.set(secret, null)
                            onChanged()
                            saved = false
                        },
                        colors = ButtonDefaults.textButtonColors(contentColor = Palette.error),
                    ) { Text("Remove") }
                }
            }
        } })
        if (editing) {
            TokenEntry(
                label = secret.label,
                noun = noun,
                onSave = { token ->
                    app.secrets.set(secret, token)
                    onChanged()
                    editing = false
                    if (saved) attempt++ else saved = true
                },
                onCancel = {
                    editing = false
                    onCancel()
                },
            )
        }
        Hint(help)
    }
}

/** A status dot, a title and a line, with the card's buttons below. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun StatusCard(dot: Color, title: String, detail: String, buttons: (@Composable () -> Unit)?) {
    Column(
        Modifier.fillMaxWidth().background(Palette.surface, RoundedCornerShape(12.dp)).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Box(Modifier.size(10.dp).background(dot, CircleShape))
            Column(Modifier.weight(1f)) {
                Text(title, style = MaterialTheme.typography.titleSmall, color = Palette.text)
                Text(detail, style = MaterialTheme.typography.bodySmall, color = Palette.muted)
            }
        }
        if (buttons != null) FlowRow(horizontalArrangement = Arrangement.spacedBy(Spacing.buttons), verticalArrangement = Arrangement.spacedBy(Spacing.buttons)) { buttons() }
    }
}

/** A masked key box with Save and check, Show and Cancel. It takes focus when it opens. */
@Composable
private fun TokenEntry(label: String, noun: String, onSave: (String) -> Unit, onCancel: () -> Unit) {
    var draft by remember { mutableStateOf("") }
    var show by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val focus = remember { FocusRequester() }
    LaunchedEffect(Unit) { runCatching { focus.requestFocus() } }
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        OutlinedTextField(
            value = draft,
            onValueChange = {
                draft = it.trim().take(4096)
                error = null
            },
            label = { Text(label) },
            placeholder = { Text("Paste or type the $noun") },
            singleLine = true,
            isError = error != null,
            supportingText = error?.let { e -> { Text(e) } },
            visualTransformation = if (show) VisualTransformation.None else PasswordVisualTransformation(),
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
            trailingIcon = { TextButton(onClick = { show = !show }) { Text(if (show) "Hide" else "Show") } },
            modifier = Modifier.fillMaxWidth().focusRequester(focus),
        )
        Row(horizontalArrangement = Arrangement.spacedBy(Spacing.buttons)) {
            Button(onClick = { if (draft.isBlank()) error = "Type the $noun first." else onSave(draft) }) { Text("Save and check") }
            TextButton(onClick = onCancel) { Text("Cancel") }
        }
    }
}

/** OpenSubtitles sign-in: optional, but downloads need it once the anonymous allowance runs out. */
@Composable
private fun LoginCard(app: PhoneApp) {
    var saved by remember { mutableStateOf(app.secrets.has(Secret.OpenSubtitlesUser) && app.secrets.has(Secret.OpenSubtitlesPassword)) }
    var result by remember { mutableStateOf<Check?>(null) }
    var allowance by remember { mutableStateOf<String?>(null) }
    var editing by remember { mutableStateOf(false) }
    var attempt by remember { mutableIntStateOf(0) }
    LaunchedEffect(saved, attempt) {
        if (!saved) {
            result = null
            return@LaunchedEffect
        }
        result = Check.Checking
        result = try {
            val a = app.openSubtitles.checkLogin(fresh = attempt > 0)
            allowance = when {
                a.remaining != null && a.allowed != null -> "${a.remaining} of ${a.allowed} downloads left today."
                a.remaining != null -> "${a.remaining} downloads left today."
                else -> null
            }
            Check.Ok
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Check.Failed(e.message ?: "OpenSubtitles didn't accept it.")
        }
    }
    val r = result
    val (dot, title, detail) = when {
        !saved -> Triple(Palette.muted, "Not signed in", "Optional. Signing in raises the daily download allowance.")
        r == Check.Checking -> Triple(Palette.accent, "Signing in…", "Login saved on this phone.")
        r == Check.Ok -> Triple(Palette.ok, "Signed in", allowance ?: "Login saved on this phone.")
        r is Check.Failed -> Triple(Palette.error, "Sign-in failed", r.message)
        else -> Triple(Palette.accent, "Login saved", "Saved on this phone.")
    }
    StatusCard(dot, title, detail, if (editing) null else { {
        run {
            OutlinedButton(onClick = { editing = true }) { Text(if (saved) "Change login" else "Sign in") }
            if (r is Check.Failed) OutlinedButton(onClick = { attempt++ }) { Text("Try again") }
            if (saved) {
                TextButton(
                    onClick = {
                        app.secrets.set(Secret.OpenSubtitlesUser, null)
                        app.secrets.set(Secret.OpenSubtitlesPassword, null)
                        app.openSubtitles.reset()
                        saved = false
                    },
                    colors = ButtonDefaults.textButtonColors(contentColor = Palette.error),
                ) { Text("Sign out") }
            }
        }
    } })
    if (editing) {
        var user by remember { mutableStateOf("") }
        var password by remember { mutableStateOf("") }
        var error by remember { mutableStateOf<String?>(null) }
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            OutlinedTextField(user, { user = it.trim().take(256); error = null }, label = { Text("OpenSubtitles username") }, singleLine = true, modifier = Modifier.fillMaxWidth())
            OutlinedTextField(
                password, { password = it.take(256); error = null },
                label = { Text("OpenSubtitles password") },
                singleLine = true,
                visualTransformation = PasswordVisualTransformation(),
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                modifier = Modifier.fillMaxWidth(),
            )
            error?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = Palette.error) }
            Row(horizontalArrangement = Arrangement.spacedBy(Spacing.buttons)) {
                Button(onClick = {
                    if (user.isBlank() || password.isBlank()) {
                        error = "Type both the username and the password."
                    } else {
                        app.secrets.set(Secret.OpenSubtitlesUser, user)
                        app.secrets.set(Secret.OpenSubtitlesPassword, password)
                        app.openSubtitles.reset()
                        editing = false
                        if (saved) attempt++ else saved = true
                    }
                }) { Text("Sign in") }
                TextButton(onClick = { editing = false }) { Text("Cancel") }
            }
        }
    }
}

@Composable
private fun AboutGroup(app: PhoneApp) {
    val context = LocalContext.current
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
        Box(Modifier.size(64.dp).background(Palette.surfaceHigh, RoundedCornerShape(16.dp)), contentAlignment = Alignment.Center) {
            DenLogo(42.dp)
        }
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text("The Den for Android phones", style = MaterialTheme.typography.titleLarge, color = Palette.text)
            Text("Version ${BuildConfig.VERSION_NAME} · Free and open source · Apache 2.0", style = MaterialTheme.typography.bodySmall, color = Palette.muted)
        }
    }
    UpdateSection(app)
    Section("Made by") { Hint("Pasindu Yeshan · yeshandev.com") }
    Section("Credits") {
        Hint("Inspired by Kinema by ThilinaTLM · Catalog from Cinemeta and TMDB · Subtitles from OpenSubtitles.com · Skip times from IntroDB · Player by Media3 · Icons by Lucide")
        Hint("This product uses the TMDB API but is not endorsed or certified by TMDB.")
    }
    OutlinedButton(onClick = { runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, SITE.toUri())) } }) {
        Text("Guide, releases and help")
    }
}

private sealed interface Step {
    data object Idle : Step
    data object Allow : Step
    data class Downloading(val release: AppRelease) : Step
    data object Confirm : Step
    data class Failed(val message: String) : Step
}

/**
 * Where this copy stands and one button. Nothing is checked until the button is
 * pressed. A newer release shows its notes, then downloads and hands over to
 * Android's installer; Android asks once whether The Den may install apps.
 */
@Composable
private fun UpdateSection(app: PhoneApp) {
    val updater = app.updater
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val check by updater.check.collectAsState()
    val installError by updater.installError.collectAsState()
    var step by remember { mutableStateOf<Step>(Step.Idle) }
    var done by remember { mutableLongStateOf(0L) }
    var job by remember { mutableStateOf<Job?>(null) }
    var pendingRelease by remember { mutableStateOf<AppRelease?>(null) }
    val current = BuildConfig.VERSION_NAME

    fun start(release: AppRelease) {
        pendingRelease = release
        if (!updater.canInstall()) {
            step = Step.Allow
            return
        }
        done = 0
        step = Step.Downloading(release)
        job = scope.launch {
            step = try {
                val file = updater.download(release) { done = it }
                updater.install(file)
                Step.Confirm
            } catch (e: ProviderException) {
                Step.Failed(e.message ?: "Couldn't download the update.")
            }
        }
    }

    LaunchedEffect(installError) {
        val error = installError
        if (error != null && step == Step.Confirm) step = if (error == Updater.CANCELLED) Step.Idle else Step.Failed(error)
    }
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) {
        if (step == Step.Allow && updater.canInstall()) pendingRelease?.let(::start)
    }

    Section("Updates") {
        when (val s = step) {
            Step.Allow -> StatusCard(Palette.accent, "Allow The Den to install updates", "Android asks once. On the next screen, turn on The Den, then come back.") {
                Button(onClick = {
                    try {
                        context.startActivity(updater.permissionIntent())
                    } catch (e: ActivityNotFoundException) {
                        step = Step.Failed("In Android's settings, open Apps › Special app access › Install unknown apps, and allow The Den.")
                    }
                }) { Text("Open the setting") }
                TextButton(onClick = { step = Step.Idle }) { Text("Not now") }
            }
            is Step.Downloading -> Column(
                Modifier.fillMaxWidth().background(Palette.surface, RoundedCornerShape(12.dp)).padding(16.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Text("Downloading ${s.release.version}", style = MaterialTheme.typography.titleSmall, color = Palette.text)
                LinearProgressIndicator(progress = { if (s.release.size > 0) (done.toFloat() / s.release.size).coerceIn(0f, 1f) else 0f }, modifier = Modifier.fillMaxWidth())
                Hint(if (s.release.size > 0) "${megabytes(done, unit = false)} of ${megabytes(s.release.size)}" else megabytes(done))
                TextButton(onClick = { job?.cancel(); step = Step.Idle }) { Text("Cancel") }
            }
            Step.Confirm -> StatusCard(Palette.accent, "Update The Den", "Android asks whether to update The Den. Choose Update; The Den closes while it installs.") {
                TextButton(onClick = { step = Step.Idle }) { Text("Close") }
            }
            is Step.Failed -> StatusCard(Palette.error, "Couldn't update", s.message) {
                pendingRelease?.let { r -> Button(onClick = { start(r) }) { Text("Try again") } }
                TextButton(onClick = { step = Step.Idle }) { Text("Close") }
            }
            Step.Idle -> when {
                updater.sourceBuild -> StatusCard(Palette.muted, "Built from source", "Signed with a development key, so it updates from your build, not GitHub.", null)
                else -> when (val c = check) {
                    UpdateCheck.Idle -> StatusCard(Palette.muted, "Updates", "Ask GitHub whether a newer version is out.") {
                        OutlinedButton(onClick = updater::startCheck) { Text("Check for updates") }
                    }
                    UpdateCheck.Checking -> StatusCard(Palette.accent, "Checking…", "Asking GitHub for the newest version.", null)
                    is UpdateCheck.UpToDate -> StatusCard(Palette.ok, "Up to date", "$current is the newest version.") {
                        OutlinedButton(onClick = updater::startCheck) { Text("Check again") }
                    }
                    is UpdateCheck.Failed -> StatusCard(Palette.error, "Couldn't check", c.message) {
                        OutlinedButton(onClick = updater::startCheck) { Text("Try again") }
                    }
                    is UpdateCheck.Available -> Column(
                        Modifier.fillMaxWidth().background(Palette.surface, RoundedCornerShape(12.dp)).padding(16.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        Text("The Den ${c.release.version} is out", style = MaterialTheme.typography.titleSmall, color = Palette.text)
                        Hint(listOfNotNull("You have $current", c.release.size.takeIf { it > 0 }?.let { megabytes(it) }).joinToString(" · "))
                        c.release.notes.take(12).forEach { Text(it, style = MaterialTheme.typography.bodyMedium, color = Palette.text) }
                        Hint("Your library, keys and settings stay.")
                        Spacer(Modifier.width(0.dp))
                        Button(onClick = { start(c.release) }) { Text("Install update") }
                    }
                }
            }
        }
    }
}

private fun megabytes(bytes: Long, unit: Boolean = true): String =
    String.format(Locale.US, "%.1f", bytes / 1_048_576.0) + if (unit) " MB" else ""

private fun String.cap(): String = replaceFirstChar { it.uppercase() }

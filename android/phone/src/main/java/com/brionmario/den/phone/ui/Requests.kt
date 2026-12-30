package com.brionmario.den.phone.ui

import android.text.format.DateFormat
import android.text.format.DateUtils
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Badge
import androidx.compose.material3.BadgedBox
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.material3.Icon
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.dp
import coil3.compose.AsyncImage
import com.brionmario.den.data.FolderNotice
import com.brionmario.den.data.RequestChoice
import com.brionmario.den.data.RequestPace
import com.brionmario.den.data.RequestStage
import com.brionmario.den.data.Wanted
import com.brionmario.den.model.PlayTarget
import com.brionmario.den.model.TitleRef
import com.brionmario.den.phone.PhoneApp
import com.brionmario.den.phone.R
import kotlinx.coroutines.launch
import java.util.Date

// The bell and the popup: how each title asked for is coming along, and what became ready.
// The words are those of web/components/Bell.tsx and Shell.tsx.

/** Beside the profile on every tab, with how many things are new or need an answer. Not there until a folder is connected. */
@Composable
fun BellButton(app: PhoneApp, open: (TitleRef) -> Unit) {
    if (app.folder.state.collectAsState().value.address == null) return
    val unseen = app.requests.state.collectAsState().value.unseen
    var shown by remember { mutableStateOf(false) }
    IconButton(onClick = { shown = true }, modifier = Modifier.semantics { contentDescription = if (unseen > 0) "Notifications, $unseen new" else "Notifications" }) {
        BadgedBox(badge = {
            if (unseen > 0) Badge(containerColor = Palette.accent, contentColor = Palette.onAccent, modifier = Modifier.clearAndSetSemantics {}) { Text(if (unseen > 9) "9+" else "$unseen") }
        }) { AppIcon(R.drawable.ic_bell, contentDescription = null, tint = Palette.text) }
    }
    if (shown) NewsSheet(app, onClose = { shown = false }, open)
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun NewsSheet(app: PhoneApp, onClose: () -> Unit, open: (TitleRef) -> Unit) {
    val list = app.requests
    val state by list.state.collectAsState()
    // What comes while it is open has been seen too.
    LaunchedEffect(state.unseen) { list.see() }
    ModalBottomSheet(onDismissRequest = onClose, containerColor = Palette.surface) {
        LazyColumn(Modifier.navigationBarsPadding(), contentPadding = PaddingValues(bottom = 24.dp)) {
            item(key = "head") {
                Row(Modifier.fillMaxWidth().heightIn(min = 48.dp).padding(start = 24.dp, end = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text("Notifications", style = MaterialTheme.typography.titleLarge, color = Palette.text, modifier = Modifier.weight(1f).semantics { heading() })
                    if (state.ready.isNotEmpty()) TextButton(onClick = list::clearNews) { Text("Clear ready") }
                }
            }
            if (state.waiting.isEmpty() && state.ready.isEmpty()) item(key = "none") {
                Text(
                    "Nothing yet. When you play a title that isn't in your folder, how it is coming along shows here.",
                    style = MaterialTheme.typography.bodyMedium, color = Palette.muted, modifier = Modifier.padding(horizontal = 24.dp, vertical = 8.dp),
                )
            }
            items(state.waiting.asReversed(), key = { "a-" + it.key }) { asked ->
                val stage = state.stage(asked.key)
                NewsRow(asked.wanted, stage.line(), strong = stage.choose || stage.failed, bar = stage.bar) {
                    onClose()
                    app.asks.open(FolderNotice.following(asked.wanted, stage.failed))
                }
            }
            items(state.ready, key = { "n-" + it.key }) { news ->
                NewsRow(news.wanted, "Ready to watch · ${moment(news.at)}") { onClose(); open(news.ref) }
            }
        }
    }
}

/** The time of something today, else its day. */
@Composable
private fun moment(at: Long): String =
    if (DateUtils.isToday(at)) DateFormat.getTimeFormat(LocalContext.current).format(Date(at))
    else DateUtils.formatDateTime(LocalContext.current, at, DateUtils.FORMAT_SHOW_DATE or DateUtils.FORMAT_ABBREV_MONTH or DateUtils.FORMAT_NO_YEAR)

@Composable
private fun NewsRow(wanted: Wanted, words: String, strong: Boolean = false, bar: RequestStage.Bar = RequestStage.Bar.None, onClick: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().clickable(onClick = onClick).padding(horizontal = 24.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Thumb(wanted.ref, 48.dp)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(wanted.ref.name, style = MaterialTheme.typography.titleSmall, color = Palette.text, maxLines = 2, overflow = TextOverflow.Ellipsis)
            wanted.part.words?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = Palette.text) }
            Text(words, style = MaterialTheme.typography.bodySmall, color = if (strong) Palette.accentHigh else Palette.muted)
            RequestBar(bar)
        }
    }
}

@Composable
private fun Thumb(title: TitleRef, width: Dp) {
    Box(Modifier.size(width, width * 1.5f).clip(RoundedCornerShape(8.dp)).background(Palette.surfaceHigh)) {
        if (title.poster != null) AsyncImage(model = title.poster, contentDescription = null, contentScale = ContentScale.Crop, modifier = Modifier.matchParentSize())
    }
}

/** How far a request is. The words beside it say the same, so it isn't read out. */
@Composable
private fun RequestBar(bar: RequestStage.Bar) {
    val line = Modifier.fillMaxWidth().clearAndSetSemantics {}
    when (bar) {
        RequestStage.Bar.None -> {}
        is RequestStage.Bar.At -> ProgressLine(bar.percent / 100f, line.background(Palette.tonal, RoundedCornerShape(2.dp)))
        RequestStage.Bar.Moving -> LinearProgressIndicator(line, color = Palette.accent, trackColor = Palette.tonal)
    }
}

/** The small popup over the pages: a title asked for and how it is coming along, which one to get, or what is ready. */
@Composable
fun NoticeDialog(app: PhoneApp, notice: FolderNotice, open: (TitleRef) -> Unit, play: (PlayTarget) -> Unit) {
    val list by app.requests.state.collectAsState()
    val asked = notice.asked
    val ready = notice.ready
    val queued = asked?.let { list.queued(it.key) }
    val choices = queued?.choices.orEmpty()
    val close = app.asks::close
    fun answer() {
        close()
        val it = ready ?: return
        if (it.part.episode != null) play(PlayTarget(it.ref, it.part.season, it.part.episode)) else open(it.ref)
    }
    AlertDialog(
        onDismissRequest = close,
        title = { Text(if (choices.isEmpty()) notice.title else "Choose which one to get") },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(16.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                    (asked ?: ready ?: notice.want)?.ref?.takeIf { it.poster != null }?.let { Thumb(it, 64.dp) }
                    Text(if (choices.isEmpty()) notice.message else RequestChoice.words(asked?.name.orEmpty(), choices), modifier = Modifier.weight(1f))
                }
                when {
                    notice.want != null -> HowMuch(app, notice.want!!)
                    asked == null -> {}
                    choices.isNotEmpty() -> Choices(app, asked.key, choices)
                    // While downloads are hidden the title doesn't come up when it is here, so there is nothing more to wait for.
                    queued != null -> Coming(asked.key, if (list.hidden && queued.state == "done") RequestStage.READY else list.stage(asked.key))
                }
            }
        },
        confirmButton = { TextButton(onClick = ::answer) { Text(if (ready != null) (if (ready.part.episode != null) "Play" else "Open") else if (choices.isEmpty() && notice.want == null) "OK" else "Not now") } },
        dismissButton = if (ready != null) ({ TextButton(onClick = close) { Text("Not now") } }) else null,
    )
}

/** How the title is coming along: the words, the time left, and the three steps. */
@Composable
private fun Coming(id: String, stage: RequestStage) {
    val pace = remember(id) { RequestPace() }
    var left by remember(id) { mutableStateOf<String?>(null) }
    LaunchedEffect(id, stage.percent) { left = pace.left(stage.percent) }
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}, verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Column(Modifier.weight(1f)) {
                Text(stage.words, style = MaterialTheme.typography.bodyMedium, color = Palette.text)
                left?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = Palette.muted) }
            }
            stage.percent?.let { Text("$it%", style = MaterialTheme.typography.titleSmall, color = Palette.text) }
        }
        stage.step?.let { now ->
            // The words above say the same.
            Row(Modifier.fillMaxWidth().clearAndSetSemantics {}, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                RequestStage.STEPS.forEachIndexed { n, name ->
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        RequestBar(if (n < now) RequestStage.Bar.At(100) else if (n == now) stage.bar else RequestStage.Bar.At(0))
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                            if (n < now) AppIcon(R.drawable.ic_check, contentDescription = null, size = 12.dp, tint = Palette.text)
                            Text(name, style = MaterialTheme.typography.labelMedium, fontWeight = if (n == now) FontWeight.SemiBold else FontWeight.Normal, color = if (n <= now) Palette.text else Palette.muted)
                        }
                    }
                }
            }
        }
        if (!stage.failed && stage.step != RequestStage.STEPS.size) Hint("You can close this. Den says when it is ready to watch.")
    }
}

/** One episode, its season or the whole show. What is on the request list already can't be asked for again. */
@Composable
private fun HowMuch(app: PhoneApp, want: Wanted) {
    val list by app.requests.state.collectAsState()
    var busy by remember(want) { mutableStateOf(false) }
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        want.part.choices.forEach { part ->
            val listed = list.coming(want.ref, part) != null
            Column(
                Modifier.fillMaxWidth().clip(MaterialTheme.shapes.medium).background(Palette.tonal)
                    .clickable(enabled = !busy && !listed) { busy = true; app.asks.get(Wanted(want.ref, part)) }
                    .heightIn(min = 48.dp).padding(horizontal = 16.dp, vertical = 10.dp),
            ) {
                Text(part.choiceName, style = MaterialTheme.typography.bodyMedium, color = if (listed) Palette.muted else Palette.text)
                Text(if (listed) "On the request list" else part.words ?: "Every season", style = MaterialTheme.typography.bodySmall, color = Palette.muted)
            }
        }
    }
}

/** What the computer found for a title when it can't decide between them. */
@Composable
private fun Choices(app: PhoneApp, id: String, choices: List<RequestChoice>) {
    val scope = rememberCoroutineScope()
    // Several start closed: a long one would push the rest out of sight.
    val sections = remember(choices) { RequestChoice.sections(choices) }
    var pressed by remember(id, choices) { mutableStateOf(emptySet<String>()) }
    var busy by remember(id, choices) { mutableStateOf(false) }
    var problem by remember(id, choices) { mutableStateOf<String?>(null) }
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        sections.forEach { section ->
            // `pressed` turns each around from how it starts, so the only one can be closed too.
            val open = section.name.isEmpty() || (sections.size == 1) != (section.name in pressed)
            if (section.name.isNotEmpty()) {
                Row(
                    Modifier.fillMaxWidth().clip(MaterialTheme.shapes.medium)
                        .clickable(role = Role.Button) { pressed = if (section.name in pressed) pressed - section.name else pressed + section.name }
                        .semantics { stateDescription = if (open) "Open" else "Closed" }
                        .heightIn(min = 48.dp).padding(horizontal = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Text(section.name, style = MaterialTheme.typography.titleSmall, color = Palette.text)
                    Text("${section.choices.size}", style = MaterialTheme.typography.bodySmall, color = Palette.muted, modifier = Modifier.weight(1f))
                    Icon(painterResource(R.drawable.ic_chevron_down), contentDescription = null, tint = Palette.muted, modifier = Modifier.size(20.dp).rotate(if (open) 180f else 0f))
                }
            }
            if (open) section.choices.forEach { choice ->
                Row(
                    Modifier.fillMaxWidth().clip(MaterialTheme.shapes.medium).background(Palette.tonal)
                        .clickable(enabled = !busy) { busy = true; scope.launch { problem = app.asks.choose(id, choice.key); busy = false } }
                        .heightIn(min = 48.dp).padding(horizontal = 16.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    Column(Modifier.weight(1f)) {
                        Text(choice.name, style = MaterialTheme.typography.bodyMedium, color = Palette.text, maxLines = 3, overflow = TextOverflow.Ellipsis)
                        choice.line?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = Palette.muted) }
                    }
                    formatSize(choice.size)?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = Palette.muted) }
                }
            }
        }
        problem?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = Palette.error) }
    }
}

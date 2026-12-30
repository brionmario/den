package com.brionmario.den.ui

import android.text.format.DateFormat
import android.text.format.DateUtils
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.key
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.tv.material3.IconButton
import androidx.tv.material3.IconButtonDefaults
import coil3.compose.AsyncImage
import java.util.Date
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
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
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.dp
import androidx.tv.material3.ButtonDefaults
import androidx.tv.material3.Icon
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import com.brionmario.den.DenApp
import com.brionmario.den.R
import com.brionmario.den.data.FolderLibrary
import com.brionmario.den.data.FolderNotice
import com.brionmario.den.data.RequestChoice
import com.brionmario.den.data.RequestPace
import com.brionmario.den.data.RequestStage
import com.brionmario.den.data.Wanted
import com.brionmario.den.model.PlayTarget
import com.brionmario.den.model.TitleRef
import kotlinx.coroutines.launch

/** Beside the profile in the top bar, with how many things are new or need an answer. Not there until a folder is connected. */
@Composable
internal fun BellButton(app: DenApp, open: (TitleRef) -> Unit) {
    if (app.folder.state.collectAsState().value.address == null) return
    val unseen = app.requests.state.collectAsState().value.unseen
    var shown by remember { mutableStateOf(false) }
    Box {
        IconButton(
            onClick = { shown = true },
            modifier = Modifier.semantics { contentDescription = if (unseen > 0) "Notifications, $unseen new" else "Notifications" },
            colors = IconButtonDefaults.colors(focusedContainerColor = Palette.focus, focusedContentColor = Palette.onFocus),
        ) { Icon(painterResource(R.drawable.ic_bell), contentDescription = null) }
        if (unseen > 0) Text(
            if (unseen > 9) "9+" else "$unseen",
            style = MaterialTheme.typography.labelSmall,
            color = Palette.onAccent,
            modifier = Modifier.align(Alignment.TopEnd).clearAndSetSemantics {}.background(Palette.accent, CircleShape).padding(horizontal = 5.dp),
        )
    }
    if (shown) NewsDialog(app, onClose = { shown = false }, open)
}

/** Every title asked for and how it is coming along, then what became ready. The words are those of the phone and the web version. */
@Composable
private fun NewsDialog(app: DenApp, onClose: () -> Unit, open: (TitleRef) -> Unit) {
    val list = app.requests
    val state by list.state.collectAsState()
    val empty = state.waiting.isEmpty() && state.ready.isEmpty()
    val firstRow = remember { FocusRequester() }
    // What comes while it is open has been seen too.
    LaunchedEffect(state.unseen) { list.see() }
    LaunchedEffect(Unit) { if (!empty) runCatching { firstRow.requestFocus() } }
    ConfirmDialog(
        icon = R.drawable.ic_bell,
        title = "Notifications",
        body = if (empty) "Nothing yet. When you play a title that isn't in your folder, how it is coming along shows here." else "",
        first = "Close",
        onFirst = onClose,
        second = if (state.ready.isNotEmpty()) "Clear ready" else null,
        onSecond = { list.clearNews(); onClose() },
        onDismiss = onClose,
        wide = true,
        focusFirst = empty,
    ) {
        Column(Modifier.fillMaxWidth().heightIn(max = 260.dp).verticalScroll(rememberScrollState()).padding(vertical = 4.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            val waiting = state.waiting.asReversed()
            waiting.forEachIndexed { n, asked ->
                val stage = state.stage(asked.key)
                key("a-" + asked.key) {
                    NewsRow(asked.wanted, stage.line(), if (n == 0) Modifier.focusRequester(firstRow) else Modifier, strong = stage.choose || stage.failed, bar = stage.bar) {
                        onClose()
                        app.asks.open(FolderNotice.following(asked.wanted, stage.failed))
                    }
                }
            }
            state.ready.forEachIndexed { n, news ->
                key("n-" + news.key) {
                    NewsRow(news.wanted, "Ready to watch · ${moment(news.at)}", if (n == 0 && waiting.isEmpty()) Modifier.focusRequester(firstRow) else Modifier) { onClose(); open(news.ref) }
                }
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
private fun NewsRow(wanted: Wanted, words: String, modifier: Modifier, strong: Boolean = false, bar: RequestStage.Bar = RequestStage.Bar.None, onClick: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    Button(
        onClick = onClick,
        modifier = modifier.fillMaxWidth().onFocusChanged { focused = it.isFocused },
        scale = ButtonDefaults.scale(focusedScale = 1f),
        shape = ButtonDefaults.shape(RoundedCornerShape(12.dp)),
        colors = ButtonDefaults.colors(containerColor = Palette.raised, contentColor = Palette.text, focusedContainerColor = Palette.focus, focusedContentColor = Palette.onFocus),
        contentPadding = PaddingValues(horizontal = 12.dp, vertical = 8.dp),
    ) {
        Box(Modifier.size(36.dp, 54.dp).clip(RoundedCornerShape(6.dp)).background(Palette.surfaceHigh)) {
            if (wanted.ref.poster != null) AsyncImage(model = wanted.ref.poster, contentDescription = null, contentScale = ContentScale.Crop, modifier = Modifier.matchParentSize())
        }
        Column(Modifier.weight(1f).padding(start = 12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(wanted.name, style = MaterialTheme.typography.titleSmall, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(words, style = MaterialTheme.typography.bodySmall, color = if (strong) (if (focused) Palette.accentOnFocus else Palette.accent) else if (focused) Palette.outline else Palette.muted)
            if (bar != RequestStage.Bar.None) StepBar(bar, onFocus = focused)
        }
    }
}

/** The popup about a request: how the title asked for is coming along, which one to get, or what is ready. */
@Composable
internal fun NoticeDialog(app: DenApp, notice: FolderNotice, open: (TitleRef) -> Unit, play: (PlayTarget) -> Unit) {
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
    // Another popup once one is chosen, so its own button takes focus.
    key(notice.want != null) { ConfirmDialog(
        icon = if (ready != null) R.drawable.ic_check else R.drawable.ic_folder,
        title = if (choices.isEmpty()) notice.title else "Choose which one to get",
        body = if (choices.isEmpty()) notice.message else RequestChoice.words(asked?.name.orEmpty(), choices),
        first = if (ready != null) (if (ready.part.episode != null) "Play" else "Open") else if (choices.isEmpty() && notice.want == null) "OK" else "Not now",
        onFirst = ::answer,
        second = if (ready != null) "Not now" else null,
        onSecond = close,
        onDismiss = close,
        wide = choices.isNotEmpty(),
        focusFirst = notice.want == null,
    ) {
        when {
            notice.want != null -> HowMuch(app, notice.want!!)
            asked == null -> {}
            choices.isNotEmpty() -> Choices(app, asked.key, choices)
            // While downloads are hidden the title doesn't come up when it is here, so there is nothing more to wait for.
            queued != null -> Coming(asked.key, if (list.hidden && queued.state == "done") RequestStage.READY else list.stage(asked.key))
        }
    } }
}

/** How the title is coming along: the words, the time left, and the three steps. */
@Composable
private fun Coming(id: String, stage: RequestStage) {
    val pace = remember(id) { RequestPace() }
    var left by remember(id) { mutableStateOf<String?>(null) }
    LaunchedEffect(id, stage.percent) { left = pace.left(stage.percent) }
    Column(Modifier.fillMaxWidth().padding(vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Text(listOfNotNull(stage.line(), left).joinToString(" · "), style = MaterialTheme.typography.bodyMedium, color = Palette.text)
        stage.step?.let { now ->
            // The words above say the same.
            Row(Modifier.fillMaxWidth().clearAndSetSemantics {}, horizontalArrangement = Arrangement.spacedBy(Spacing.buttons)) {
                RequestStage.STEPS.forEachIndexed { n, name ->
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        StepBar(if (n < now) RequestStage.Bar.At(100) else if (n == now) stage.bar else RequestStage.Bar.At(0))
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                            if (n < now) Icon(painterResource(R.drawable.ic_check), contentDescription = null, tint = Palette.text, modifier = Modifier.size(12.dp))
                            Text(name, style = MaterialTheme.typography.labelMedium, fontWeight = if (n == now) FontWeight.SemiBold else FontWeight.Normal, color = if (n <= now) Palette.text else Palette.muted)
                        }
                    }
                }
            }
        }
        if (!stage.failed && stage.step != RequestStage.STEPS.size) Text("You can close this. Den says when it is ready to watch.", style = MaterialTheme.typography.bodySmall, color = Palette.muted)
    }
}

@Composable
private fun StepBar(bar: RequestStage.Bar, onFocus: Boolean = false) {
    val track = if (onFocus) Palette.onFocus.copy(alpha = 0.2f) else Palette.outline
    val fill = if (onFocus) Palette.accentOnFocus else Palette.accent
    if (bar is RequestStage.Bar.At) {
        Box(Modifier.fillMaxWidth().height(4.dp).background(track, RoundedCornerShape(2.dp))) {
            Box(Modifier.fillMaxWidth(bar.percent / 100f).height(4.dp).background(fill, RoundedCornerShape(2.dp)))
        }
        return
    }
    // Only moves its own layer, so nothing is laid out again while it runs.
    val at by rememberInfiniteTransition(label = "step").animateFloat(0f, 1f, infiniteRepeatable(tween(1_400, easing = LinearEasing)), label = "step")
    Box(Modifier.fillMaxWidth().height(4.dp).clipToBounds().background(track, RoundedCornerShape(2.dp))) {
        Box(Modifier.fillMaxWidth(0.35f).height(4.dp).graphicsLayer { translationX = size.width * (at * 1.35f / 0.35f - 1f) }.background(fill, RoundedCornerShape(2.dp)))
    }
}

/** One episode, its season or the whole show. What is on the request list already can't be asked for again. */
@Composable
private fun HowMuch(app: DenApp, want: Wanted) {
    val list by app.requests.state.collectAsState()
    var busy by remember(want) { mutableStateOf(false) }
    val first = remember { FocusRequester() }
    LaunchedEffect(Unit) { runCatching { first.requestFocus() } }
    Column(Modifier.fillMaxWidth().padding(vertical = 4.dp), verticalArrangement = Arrangement.spacedBy(Spacing.buttons)) {
        want.part.choices.forEachIndexed { n, part ->
            val listed = list.coming(want.ref, part) != null
            Button(
                // Not disabled: focus would jump away.
                onClick = { if (!busy && !listed) { busy = true; app.asks.get(Wanted(want.ref, part)) } },
                modifier = (if (n == 0) Modifier.focusRequester(first) else Modifier).fillMaxWidth(),
                scale = ButtonDefaults.scale(focusedScale = 1f),
                shape = ButtonDefaults.shape(RoundedCornerShape(12.dp)),
                colors = ButtonDefaults.colors(containerColor = Palette.raised, contentColor = Palette.text, focusedContainerColor = Palette.focus, focusedContentColor = Palette.onFocus),
                contentPadding = PaddingValues(horizontal = 16.dp, vertical = 8.dp),
            ) {
                Column(Modifier.weight(1f).alpha(if (listed) 0.6f else 1f)) {
                    Text(part.choiceName, style = MaterialTheme.typography.titleSmall)
                    Text(if (listed) "On the request list" else part.words ?: "Every season", style = MaterialTheme.typography.labelMedium, modifier = Modifier.padding(top = 2.dp).alpha(0.7f))
                }
            }
        }
    }
}

/** What the computer found for a title when it can't decide between them. */
@Composable
private fun Choices(app: DenApp, id: String, choices: List<RequestChoice>) {
    val scope = rememberCoroutineScope()
    // Several start closed: a long one would push the rest out of sight.
    val sections = remember(choices) { RequestChoice.sections(choices) }
    var pressed by remember(id, choices) { mutableStateOf(emptySet<String>()) }
    var busy by remember(id, choices) { mutableStateOf(false) }
    var problem by remember(id, choices) { mutableStateOf<String?>(null) }
    Column(Modifier.fillMaxWidth().heightIn(max = 220.dp).verticalScroll(rememberScrollState()).padding(4.dp), verticalArrangement = Arrangement.spacedBy(Spacing.buttons)) {
        sections.forEach { section ->
            // `pressed` turns each around from how it starts, so the only one can be closed too.
            val open = section.name.isEmpty() || (sections.size == 1) != (section.name in pressed)
            if (section.name.isNotEmpty()) {
                Button(
                    onClick = { pressed = if (section.name in pressed) pressed - section.name else pressed + section.name },
                    modifier = Modifier.fillMaxWidth().semantics { stateDescription = if (open) "Open" else "Closed" },
                    scale = ButtonDefaults.scale(focusedScale = 1f),
                    shape = ButtonDefaults.shape(RoundedCornerShape(12.dp)),
                    colors = ButtonDefaults.colors(containerColor = Color.Transparent, contentColor = Palette.text, focusedContainerColor = Palette.focus, focusedContentColor = Palette.onFocus),
                    contentPadding = PaddingValues(horizontal = 16.dp, vertical = 8.dp),
                ) {
                    Text(section.name, style = MaterialTheme.typography.titleSmall)
                    Text("${section.choices.size}", style = MaterialTheme.typography.labelMedium, modifier = Modifier.weight(1f).padding(start = 8.dp).alpha(0.7f))
                    Icon(painterResource(if (open) R.drawable.ic_chevron_up else R.drawable.ic_chevron_down), contentDescription = null, modifier = Modifier.size(16.dp))
                }
            }
            if (open) section.choices.forEach { choice ->
                Button(
                    // Not disabled while it is sent: focus would jump away.
                    onClick = { if (!busy) { busy = true; scope.launch { problem = app.asks.choose(id, choice.key); busy = false } } },
                    modifier = Modifier.fillMaxWidth(),
                    scale = ButtonDefaults.scale(focusedScale = 1f),
                    shape = ButtonDefaults.shape(RoundedCornerShape(12.dp)),
                    colors = ButtonDefaults.colors(containerColor = Palette.raised, contentColor = Palette.text, focusedContainerColor = Palette.focus, focusedContentColor = Palette.onFocus),
                    contentPadding = PaddingValues(horizontal = 16.dp, vertical = 8.dp),
                ) {
                    Column(Modifier.weight(1f)) {
                        Text(choice.name, style = MaterialTheme.typography.bodySmall, maxLines = 2, overflow = TextOverflow.Ellipsis)
                        // The button's own colour, dimmed, so it reads on the white of focus too.
                        choice.line?.let { Text(it, style = MaterialTheme.typography.labelMedium, modifier = Modifier.padding(top = 2.dp).alpha(0.7f)) }
                    }
                    formatSize(choice.size)?.let { Text(it, style = MaterialTheme.typography.labelMedium, modifier = Modifier.padding(start = 12.dp)) }
                }
            }
        }
        problem?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = Palette.muted) }
    }
}

/** Whether the title is in the folder, else how it is coming along or that it can be asked for. */
@Composable
internal fun WhereLine(app: DenApp, title: TitleRef, inFolder: Boolean, canAsk: Boolean) {
    val requests by app.requests.state.collectAsState()
    // How what was asked for of it is coming along.
    val coming = requests.coming(title)?.let { a -> listOfNotNull(a.wanted.part.words, requests.stage(a.key).line(", ")).joinToString(": ") }
    val words = when {
        inFolder -> listOfNotNull("In your folder", coming.takeIf { app.folder.asksInstead }).joinToString("  ·  ")
        // An account plays what the folder hasn't got.
        !app.folder.asksInstead -> return
        else -> coming ?: if (canAsk) "Not in your folder. Press Play to ask for it." else "Not in your folder"
    }
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Icon(painterResource(if (inFolder) R.drawable.ic_check else R.drawable.ic_folder), contentDescription = null, tint = Palette.muted, modifier = Modifier.size(14.dp))
        Text(words, style = MaterialTheme.typography.bodySmall, color = Palette.muted)
    }
}

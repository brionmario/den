package com.brionmario.den.ui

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
import com.brionmario.den.model.TitleRef
import kotlinx.coroutines.launch

/** The popup about a request: how the title asked for is coming along, which one to get, or what is ready. */
@Composable
internal fun NoticeDialog(app: DenApp, notice: FolderNotice, open: (TitleRef) -> Unit) {
    val list by app.requests.state.collectAsState()
    val asked = notice.asked
    val ready = notice.ready
    val choices = asked?.let { list.queued(it.id) }?.choices.orEmpty()
    val close = app.asks::close
    ConfirmDialog(
        icon = if (ready != null) R.drawable.ic_check else R.drawable.ic_folder,
        title = if (choices.isEmpty()) notice.title else "Choose which one to get",
        body = if (choices.isEmpty()) notice.message else RequestChoice.words(asked?.name.orEmpty(), choices),
        first = if (ready != null) "Open" else if (choices.isEmpty()) "OK" else "Not now",
        onFirst = { close(); ready?.let(open) },
        second = if (ready != null) "Not now" else null,
        onSecond = close,
        onDismiss = close,
        wide = choices.isNotEmpty(),
    ) {
        when {
            asked == null -> {}
            choices.isNotEmpty() -> Choices(app, asked.id, choices)
            list.queued(asked.id) != null -> Coming(asked.id, list.stage(asked.id))
        }
    }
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
        if (!stage.failed) Text("You can close this. Den says when it is ready to watch.", style = MaterialTheme.typography.bodySmall, color = Palette.muted)
    }
}

@Composable
private fun StepBar(bar: RequestStage.Bar) {
    if (bar is RequestStage.Bar.At) return ProgressLine(bar.percent / 100f, Modifier.fillMaxWidth())
    // Only moves its own layer, so nothing is laid out again while it runs.
    val at by rememberInfiniteTransition(label = "step").animateFloat(0f, 1f, infiniteRepeatable(tween(1_400, easing = LinearEasing)), label = "step")
    Box(Modifier.fillMaxWidth().height(4.dp).clipToBounds().background(Palette.outline, RoundedCornerShape(2.dp))) {
        Box(Modifier.fillMaxWidth(0.35f).height(4.dp).graphicsLayer { translationX = size.width * (at * 1.35f / 0.35f - 1f) }.background(Palette.accent, RoundedCornerShape(2.dp)))
    }
}

/** What the computer found for a title when it can't decide between them. */
@Composable
private fun Choices(app: DenApp, id: String, choices: List<RequestChoice>) {
    val scope = rememberCoroutineScope()
    var busy by remember(id, choices) { mutableStateOf(false) }
    var problem by remember(id, choices) { mutableStateOf<String?>(null) }
    Column(Modifier.fillMaxWidth().heightIn(max = 220.dp).verticalScroll(rememberScrollState()).padding(4.dp), verticalArrangement = Arrangement.spacedBy(Spacing.buttons)) {
        choices.forEach { choice ->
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
        problem?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = Palette.muted) }
    }
}

/** Whether the title is in the folder, else how it is coming along or that it can be asked for. */
@Composable
internal fun WhereLine(app: DenApp, title: TitleRef, inFolder: Boolean, canAsk: Boolean) {
    val requests by app.requests.state.collectAsState()
    val words = when {
        inFolder -> "In your folder"
        // An account plays what the folder hasn't got.
        !app.folder.asksInstead -> return
        else -> requests.waiting.firstOrNull { FolderLibrary.same(it.ref, title) }?.let { requests.stage(it.ref.id).line(", ") }
            ?: if (canAsk) "Not in your folder. Press Play to ask for it." else "Not in your folder"
    }
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Icon(painterResource(if (inFolder) R.drawable.ic_check else R.drawable.ic_folder), contentDescription = null, tint = Palette.muted, modifier = Modifier.size(14.dp))
        Text(words, style = MaterialTheme.typography.bodySmall, color = Palette.muted)
    }
}

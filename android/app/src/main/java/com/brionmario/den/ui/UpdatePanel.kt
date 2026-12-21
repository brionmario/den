package com.brionmario.den.ui

import android.content.ActivityNotFoundException
import androidx.compose.foundation.background
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.tv.material3.ButtonDefaults
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import com.brionmario.den.BuildConfig
import com.brionmario.den.DenApp
import com.brionmario.den.data.AppRelease
import com.brionmario.den.data.ProviderException
import com.brionmario.den.data.UpdateCheck
import com.brionmario.den.data.Updater
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.util.Locale

/**
 * Settings › About's update line: where this copy stands and one button. Nothing is
 * checked until the button is pressed. A copy built from source says so instead, as
 * releases are signed with another key and couldn't replace it.
 */
@Composable
internal fun UpdateRow(app: DenApp, button: FocusRequester, onOpen: (AppRelease) -> Unit) {
    val updater = app.updater
    val check by updater.check.collectAsState()
    val current = BuildConfig.VERSION_NAME
    data class Line(val title: String, val detail: String, val action: String?, val onAction: () -> Unit)
    val line = when {
        updater.sourceBuild -> Line("Built from source", "Signed with a development key, so it updates from your build, not GitHub", null) {}
        else -> when (val c = check) {
            UpdateCheck.Idle -> Line("Updates", "Ask GitHub whether a newer Den is out", "Check for updates", updater::startCheck)
            UpdateCheck.Checking -> Line("Checking…", "Asking GitHub for the newest version", "Checking…") {}
            is UpdateCheck.UpToDate -> Line("Up to date", "$current is the newest version", "Check again", updater::startCheck)
            is UpdateCheck.Available -> Line("Den ${c.release.version} is out", "You have $current", "See what's new") { onOpen(c.release) }
            is UpdateCheck.Failed -> Line("Couldn't check", c.message, "Try again", updater::startCheck)
        }
    }
    Row(
        Modifier.fillMaxWidth().background(Palette.raised, RoundedCornerShape(12.dp)).padding(start = 16.dp, end = 12.dp, top = 12.dp, bottom = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(line.title, style = MaterialTheme.typography.titleSmall, color = Palette.text)
            Text(line.detail, style = MaterialTheme.typography.bodySmall, color = Palette.muted)
        }
        if (line.action != null) {
            Button(onClick = line.onAction, modifier = Modifier.focusRequester(button), shape = ButtonDefaults.shape(RoundedCornerShape(50))) {
                Text(line.action, style = MaterialTheme.typography.titleSmall)
            }
        }
    }
}

private sealed interface Step {
    data object Notes : Step
    data object Allow : Step
    data object Downloading : Step
    data object Confirm : Step
    data class Failed(val message: String) : Step
}

/**
 * A release in a panel over the right of Settings: what's new, then the download and
 * Android's own question. Android asks once whether Den may install apps; the
 * panel sends you to that setting and goes on when you come back. [onClose] also
 * stops a download; the caller's BackHandler calls it.
 */
@Composable
internal fun UpdatePanel(app: DenApp, release: AppRelease, onClose: () -> Unit) {
    val updater = app.updater
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var step by remember { mutableStateOf<Step>(Step.Notes) }
    var done by remember { mutableLongStateOf(0L) }
    var job by remember { mutableStateOf<Job?>(null) }
    val installError by updater.installError.collectAsState()
    val primary = remember { FocusRequester() }

    fun start() {
        if (!updater.canInstall()) {
            step = Step.Allow
            return
        }
        done = 0
        step = Step.Downloading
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

    // Android's installer answers later. Cancel there goes back to what's new; a refusal shows why.
    LaunchedEffect(installError) {
        val error = installError
        if (error != null && step == Step.Confirm) {
            step = if (error == Updater.CANCELLED) Step.Notes else Step.Failed(error)
        }
    }
    // Back from Android's "Install unknown apps" setting with Den allowed: go on.
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) {
        if (step == Step.Allow && updater.canInstall()) start()
    }
    LaunchedEffect(step::class) {
        delay(50)
        runCatching { primary.requestFocus() }
    }

    Box(Modifier.fillMaxSize().background(Color(0x9908090C)), contentAlignment = Alignment.CenterEnd) {
        Column(
            Modifier
                .width(460.dp)
                .fillMaxHeight()
                .background(Palette.surface)
                .padding(horizontal = 32.dp, vertical = 32.dp)
                .focusProperties { onExit = { cancelFocusChange() } }
                .focusGroup(),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            when (val s = step) {
                Step.Notes -> {
                    Eyebrow("Update")
                    Text("Den ${release.version}", style = MaterialTheme.typography.headlineSmall, color = Palette.text)
                    Text(
                        listOfNotNull("You have ${BuildConfig.VERSION_NAME}", release.size.takeIf { it > 0 }?.let(::megabytes)).joinToString(" · "),
                        style = MaterialTheme.typography.bodyMedium,
                        color = Palette.muted,
                    )
                    Text("What's new", style = MaterialTheme.typography.titleSmall, color = Palette.text, modifier = Modifier.padding(top = 6.dp))
                    // Each paragraph takes focus, so Up from the buttons scrolls through them.
                    LazyColumn(Modifier.weight(1f).fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        items(release.notes) { NoteLine(it) }
                    }
                    Text("Your library, keys and settings stay.", style = MaterialTheme.typography.bodySmall, color = Palette.muted)
                    Buttons {
                        PanelButton("Install update", Modifier.focusRequester(primary), ::start)
                        PanelButton("Later", onClick = onClose)
                    }
                }
                Step.Allow -> {
                    Eyebrow("One more step, once")
                    Text("Allow Den to install updates", style = MaterialTheme.typography.headlineSmall, color = Palette.text)
                    Text(
                        "Android asks once before an app can install updates. On the next screen, turn on Den, then press Back to come here.",
                        style = MaterialTheme.typography.bodyLarge,
                        color = Palette.text,
                    )
                    Spacer(Modifier.weight(1f))
                    Text(
                        "You can switch it off later in Android's settings under Apps › Special app access › Install unknown apps.",
                        style = MaterialTheme.typography.bodySmall,
                        color = Palette.muted,
                    )
                    Buttons {
                        PanelButton("Open the setting", Modifier.focusRequester(primary)) {
                            try {
                                context.startActivity(updater.permissionIntent())
                            } catch (e: ActivityNotFoundException) {
                                step = Step.Failed("This TV has no screen for it. In Android's settings, open Apps › Special app access › Install unknown apps, and allow Den.")
                            }
                        }
                        PanelButton("Not now", onClick = onClose)
                    }
                }
                Step.Downloading -> {
                    Eyebrow("Update")
                    Text("Downloading ${release.version}", style = MaterialTheme.typography.headlineSmall, color = Palette.text)
                    val fraction = if (release.size > 0) (done.toFloat() / release.size).coerceIn(0f, 1f) else 0f
                    Box(Modifier.padding(top = 8.dp).fillMaxWidth().height(8.dp).background(Palette.outline, RoundedCornerShape(4.dp))) {
                        Box(Modifier.fillMaxWidth(fraction).height(8.dp).background(Palette.accent, RoundedCornerShape(4.dp)))
                    }
                    Text(
                        if (release.size > 0) "${megabytes(done, unit = false)} of ${megabytes(release.size)}" else megabytes(done),
                        style = MaterialTheme.typography.bodyMedium,
                        color = Palette.muted,
                    )
                    NextCard()
                    Spacer(Modifier.weight(1f))
                    Text("Cancel or Back stops the download.", style = MaterialTheme.typography.bodySmall, color = Palette.muted)
                    Buttons {
                        PanelButton("Cancel", Modifier.focusRequester(primary)) {
                            job?.cancel()
                            onClose()
                        }
                    }
                }
                Step.Confirm -> {
                    Eyebrow("Update")
                    Text("Update Den", style = MaterialTheme.typography.headlineSmall, color = Palette.text)
                    NextCard()
                    Spacer(Modifier.weight(1f))
                    Buttons { PanelButton("Close", Modifier.focusRequester(primary), onClick = onClose) }
                }
                is Step.Failed -> {
                    Eyebrow("Update")
                    Text("Couldn't update", style = MaterialTheme.typography.headlineSmall, color = Palette.text)
                    Text(s.message, style = MaterialTheme.typography.bodyLarge, color = Palette.text)
                    Spacer(Modifier.weight(1f))
                    Buttons {
                        PanelButton("Try again", Modifier.focusRequester(primary), ::start)
                        PanelButton("Close", onClick = onClose)
                    }
                }
            }
        }
    }
}

@Composable
private fun Eyebrow(text: String) {
    Text(text.uppercase(Locale.ROOT), style = MaterialTheme.typography.labelMedium.copy(fontWeight = FontWeight.SemiBold), color = Palette.accentHigh)
}

@Composable
private fun NextCard() {
    Column(
        Modifier.fillMaxWidth().background(Palette.raised, RoundedCornerShape(12.dp)).padding(horizontal = 16.dp, vertical = 14.dp),
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Text("Next", style = MaterialTheme.typography.titleSmall, color = Palette.text)
        Text(
            "Android asks whether to update Den. Choose Update. Den closes while it installs; open it again from your apps.",
            style = MaterialTheme.typography.bodyMedium,
            color = Palette.text,
        )
    }
}

/** A paragraph of the release notes; it takes focus only so the list can scroll. */
@Composable
private fun NoteLine(text: String) {
    var focused by remember { mutableStateOf(false) }
    Text(
        text,
        style = MaterialTheme.typography.bodyMedium,
        color = Palette.text,
        modifier = Modifier
            .fillMaxWidth()
            .onFocusChanged { focused = it.isFocused }
            .focusable()
            .background(if (focused) Palette.raised else Color.Transparent, RoundedCornerShape(8.dp))
            .padding(horizontal = 8.dp, vertical = 4.dp),
    )
}

@Composable
private fun Buttons(content: @Composable () -> Unit) {
    Row(horizontalArrangement = Arrangement.spacedBy(Spacing.buttons)) { content() }
}

@Composable
private fun PanelButton(label: String, modifier: Modifier = Modifier, onClick: () -> Unit) {
    Button(onClick = onClick, modifier = modifier, shape = ButtonDefaults.shape(RoundedCornerShape(50))) {
        Text(label, style = MaterialTheme.typography.titleSmall)
    }
}

/** "2.7 MB", or "2.7" without the unit. */
private fun megabytes(bytes: Long, unit: Boolean = true): String =
    String.format(Locale.US, "%.1f", bytes / 1_048_576.0) + if (unit) " MB" else ""

package com.yeshandev.kinematv.phone.ui

import androidx.compose.foundation.layout.navigationBarsPadding
import android.content.ActivityNotFoundException
import android.content.Intent
import androidx.core.net.toUri
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import coil3.compose.AsyncImage
import com.yeshandev.kinematv.core.ReleaseInfo
import com.yeshandev.kinematv.core.languageName
import com.yeshandev.kinematv.data.PlayMode
import com.yeshandev.kinematv.data.SavedRelease
import com.yeshandev.kinematv.data.episodeLabel
import com.yeshandev.kinematv.model.PlayTarget
import com.yeshandev.kinematv.model.SourceRules
import com.yeshandev.kinematv.model.StreamCandidate
import com.yeshandev.kinematv.phone.PhoneApp
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** The label on a source and on the filters: 2160p reads as 4K. */
private fun qualityLabel(s: StreamCandidate, info: ReleaseInfo): String =
    when (val q = s.quality ?: info.resolution) {
        "2160p" -> "4K"
        null -> "Other"
        else -> q
    }

/** Quality filters: 4K, 1080p and 720p, with anything lower or unknown under Other. */
private val FILTERS = setOf("4K", "1080p", "720p")
private fun filterOf(label: String?): String = label?.takeIf { it in FILTERS } ?: "Other"

/** At most this many audio languages are offered as filters, the most useful first. */
private const val MAX_AUDIO = 6

/**
 * Sources for a film or episode, best first: tap one to play it through the debrid
 * account. With Play set to a best-source mode (or from the next-episode countdown)
 * the page starts one by itself and shows the list only if asked or if none starts.
 */
@Composable
fun SourcesScreen(
    app: PhoneApp,
    target: PlayTarget,
    onPlay: (PlayRequest) -> Unit,
    onSettings: () -> Unit,
    onBack: () -> Unit,
    autoPlay: Boolean = false,
    fromStart: Boolean = false,
    switched: Switched? = null,
    /** Opened with Choose source: only the list, even when Play starts a source by itself. */
    choose: Boolean = false,
) {
    val context = LocalContext.current
    val prefs by app.settings.state.collectAsState()
    val library by app.library.state.collectAsState()
    val scope = rememberCoroutineScope()
    var streams by remember { mutableStateOf<List<StreamCandidate>?>(null) }
    var liked by remember { mutableStateOf<StreamCandidate?>(null) }
    var omitted by remember { mutableIntStateOf(0) }
    var cinemaHidden by remember { mutableIntStateOf(0) }
    var ownLanguage by remember { mutableStateOf<String?>(null) }
    var showAll by remember { mutableStateOf(false) }
    var loadError by remember { mutableStateOf<String?>(null) }
    var playError by remember { mutableStateOf<String?>(null) }
    var failedKeys by remember { mutableStateOf(switched?.failedKeys.orEmpty()) }
    var retryNote by remember { mutableStateOf<String?>(null) }
    var preparing by remember { mutableStateOf<StreamCandidate?>(null) }
    var handedOff by remember { mutableStateOf(false) }
    var job by remember { mutableStateOf<Job?>(null) }
    var attempt by remember { mutableIntStateOf(0) }
    var filter by remember { mutableStateOf<String?>(null) }
    var audio by remember { mutableStateOf<String?>(null) }
    var ready by remember { mutableStateOf<Set<String>?>(null) }
    var accountMiss by remember { mutableStateOf(false) }
    var autoPick by remember { mutableStateOf<StreamCandidate?>(null) }

    // Back while a source prepares lets it go and shows the list.
    BackHandler(enabled = preparing != null) {
        job?.cancel()
        preparing = null
        autoPick = null
    }

    if (!app.playback.debridReady()) {
        Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.Center) {
            Message(
                "Add your ${prefs.debrid.label} ${prefs.debrid.noun} to play",
                "The Den plays sources through your own debrid account. Add it in Settings, then come back.",
                action = "Open Settings",
                onAction = onSettings,
            )
        }
        return
    }

    LaunchedEffect(Unit) { ready = app.playback.ready() }

    LaunchedEffect(target, attempt) {
        loadError = null
        try {
            val (result, detail) = coroutineScope {
                val detail = async { quietly { app.catalog.around(target.title, target.season, target.episode) } }
                app.playback.sources(target) to detail.await()
            }
            omitted = result.omitted
            cinemaHidden = result.streams.count { it.cinema }
            val own = detail?.ownLanguage
            val mine = app.settings.state.value.audioLanguage
            ownLanguage = own
            val reference = app.library.state.value.lastRelease[target.title.id]
            // Hundreds of release names to read and rank: off the main thread.
            val (best, list) = withContext(Dispatchers.Default) {
                val kept = result.streams.filterNot { it.cinema }
                val infos = kept.associateWith { app.playback.info(it) }
                // Best quality first; within a quality the film's own audio, then yours, then seeders.
                val sorted = kept.sortedWith(
                    compareByDescending<StreamCandidate> { SourceRules.qualityRank(it.quality ?: infos.getValue(it).resolution) }
                        .thenBy { SourceRules.audioGroup(infos.getValue(it).languages, own, mine) }
                        .thenByDescending { it.seeders ?: -1 },
                )
                // The source the player just left goes first; else a release like the last one played.
                val first = sorted.firstOrNull { switched?.failed == false && streamKey(it) == switched.stream }
                    ?: app.playback.likeRelease(reference, sorted)?.let { sorted[it] }
                first to (listOfNotNull(first) + sorted).distinctBy { SourceRules.releaseKey(it.name, it.size) }
            }
            liked = best
            streams = list
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            loadError = e.message ?: "Couldn't load sources."
        }
    }

    /** True when the built-in player can play its audio, or an external player is on. */
    fun plays(s: StreamCandidate): Boolean =
        prefs.externalPlayer || SourceRules.builtInAudio(listOfNotNull(app.playback.info(s).audio, s.name, s.filename).joinToString(" "))

    fun fallbacksFor(stream: StreamCandidate): List<StreamCandidate> = SourceRules.fallbacks(
        streams.orEmpty(),
        stream,
        rank = { SourceRules.qualityRank(it.quality ?: app.playback.info(it).resolution) },
        playable = ::plays,
        release = { SourceRules.releaseKey(it.name, it.size) },
        skip = { streamKey(it) in failedKeys },
    )

    /** Prepares [first] and hands it to the player; when it can't be prepared, the next fallback is tried. */
    fun play(first: StreamCandidate) {
        if (handedOff || job?.isActive == true) return
        playError = null
        retryNote = null
        val chain = fallbacksFor(first)
        job = scope.launch {
            var stream = first
            val left = chain.toMutableList()
            var tried = 0
            try {
                while (true) {
                    preparing = stream
                    val resolved = try {
                        app.playback.resolve(target, stream)
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: Exception) {
                        failedKeys = failedKeys + streamKey(stream)
                        val next = left.removeFirstOrNull()
                        if (next == null) {
                            retryNote = null
                            playError = if (tried > 0) "None of these sources could be prepared. Pick another." else e.message ?: "Couldn't prepare this stream."
                            return@launch
                        }
                        tried++
                        retryNote = "That source couldn't be prepared. Trying another · $tried of ${chain.size}"
                        stream = next
                        continue
                    }
                    app.library.rememberRelease(target.title.id, SavedRelease(stream.name, stream.filename ?: resolved.fileName, resolved.file.size))
                    app.library.touch(target.title)
                    if (app.settings.state.value.externalPlayer) {
                        // An external player was chosen: it receives the debrid link.
                        val intent = Intent(Intent.ACTION_VIEW).setDataAndType(resolved.url.toUri(), "video/*")
                            .putExtra("title", "${target.title.name} ${target.label}")
                        try {
                            context.startActivity(intent)
                        } catch (e: ActivityNotFoundException) {
                            playError = "No video player app is installed. Install one (VLC, for example) or turn off External player in Settings."
                        }
                    } else {
                        handedOff = true
                        onPlay(PlayRequest(target, resolved.url, stream, resolved.fileName, fromStart = fromStart, fallbacks = left, triedBefore = tried, failed = failedKeys))
                    }
                    return@launch
                }
            } finally {
                preparing = null
            }
        }
    }

    // Opened from the player's Sources: Back goes back to the video, as a tap on the source
    // playing now does, from the same minute. After a source failed, Back leaves as before.
    val carryOn = switched?.takeIf { !it.failed }?.let { sw -> streams?.firstOrNull { streamKey(it) == sw.stream } }
    BackHandler(enabled = carryOn != null && preparing == null && !handedOff) { carryOn?.let(::play) }

    var autoStarted by remember { mutableStateOf(false) }
    val listOnly = switched != null || choose
    val startsAlone = autoPlay || (!listOnly && (prefs.playMode.maxResolution != null || prefs.playMode == PlayMode.Account))
    var decided by remember { mutableStateOf(false) }
    val starting = startsAlone && (!decided || (autoPick != null && (preparing != null || handedOff)))
    LaunchedEffect(streams, ready) {
        val all = streams ?: return@LaunchedEffect
        if (autoStarted || accountMiss) return@LaunchedEffect
        val cap = prefs.playMode.maxResolution
        val fits = { s: StreamCandidate -> SourceRules.withinQuality(s.quality ?: app.playback.info(s).resolution, cap) }
        val best = {
            liked?.takeIf(fits) ?: SourceRules.shortList(
                all.filter { plays(it) && fits(it) && streamKey(it) !in failedKeys },
                { filterOf(qualityLabel(it, app.playback.info(it))) },
                { it.seeders },
            ).firstOrNull()
        }
        val pick = when {
            autoPlay -> if (cap != null) best() else liked
            listOnly -> null
            cap != null -> best()
            prefs.playMode == PlayMode.Account -> {
                val inAccount = ready ?: return@LaunchedEffect
                (liked?.takeIf { it.infoHash in inAccount } ?: all.firstOrNull { it.infoHash in inAccount && plays(it) })
                    .also { if (it == null) accountMiss = true }
            }
            else -> null
        }
        if (pick != null) {
            autoStarted = true
            autoPick = pick
            play(pick)
        }
        decided = true
    }

    val list = streams
    val labels = remember(list) { list.orEmpty().associateWith { qualityLabel(it, app.playback.info(it)) } }
    val audios = remember(list) { list.orEmpty().associateWith { SourceRules.audioLanguages(app.playback.info(it).languages) } }
    val audioChoices = remember(audios, ownLanguage, prefs.audioLanguage) {
        SourceRules.audioChoices(audios.values, ownLanguage, prefs.audioLanguage ?: "en")
            .mapNotNull { code -> languageName(code.lowercase())?.takeIf { !it.equals(code, ignoreCase = true) }?.let { code to it } }
            .take(MAX_AUDIO)
            .takeIf { it.size > 1 }
            .orEmpty()
    }
    val hasAudio = { s: StreamCandidate, a: String? -> a == null || a in audios[s].orEmpty() }
    val hasQuality = { s: StreamCandidate, q: String? -> q == null || filterOf(labels[s]) == q }
    val qualities = remember(list) { list.orEmpty().map { filterOf(labels[it]) }.distinct().takeIf { it.size > 1 }.orEmpty() }
    val inFilter = remember(list, audio, filter) { list?.filter { hasAudio(it, audio) && hasQuality(it, filter) } }
    val short = remember(inFilter, liked) {
        inFilter?.let { l ->
            val like = liked?.takeIf { it in l }
            listOfNotNull(like) + SourceRules.shortList(l - setOfNotNull(like), { filterOf(labels[it]) }, { it.seeders })
        }
    }
    val rest = remember(inFilter, short) { if (inFilter == null || short == null) emptyList() else inFilter - short.toSet() }
    val expanded = showAll || short.isNullOrEmpty()
    val shown = if (starting) null else if (expanded) short.orEmpty() + rest else short
    val kindWord = if (target.season != null) "episode" else "film"
    val summary = listOfNotNull(
        ownLanguage?.takeIf { own -> !own.equals(prefs.audioLanguage ?: "en", ignoreCase = true) }
            ?.let { languageName(it.lowercase()) }?.let { "$it audio first, its own language" },
        if (!expanded && rest.isNotEmpty()) "Best ${short.orEmpty().size} of ${inFilter.orEmpty().size}" else null,
        inFilter.orEmpty().count { it.infoHash in ready.orEmpty() }.takeIf { it > 0 }?.let { "$it in your ${prefs.debrid.label} account" },
        cinemaHidden.takeIf { it > 0 }?.let { if (it == 1) "1 cinema copy hidden" else "$it cinema copies hidden" },
    ).joinToString(" · ")

    Box(Modifier.fillMaxSize()) {
        LazyColumn(Modifier.fillMaxSize().navigationBarsPadding(), contentPadding = PaddingValues(bottom = 24.dp)) {
            item(key = "head") {
                Column(Modifier.padding(horizontal = Spacing.page, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(
                        "From ${prefs.indexer.label} · plays through ${prefs.debrid.label}",
                        style = MaterialTheme.typography.bodySmall,
                        color = Palette.muted,
                    )
                    if (!shown.isNullOrEmpty() && summary.isNotEmpty()) Text(summary, style = MaterialTheme.typography.bodySmall, color = Palette.muted)
                    playError?.let { Text(it, color = Palette.error, style = MaterialTheme.typography.bodyMedium) }
                    if (switched != null && switched.failedKeys.size > 1 && preparing == null && playError == null) {
                        Text("${switched.failedKeys.size} sources wouldn't start on this phone. They're marked below.", color = Palette.error, style = MaterialTheme.typography.bodyMedium)
                    }
                    if (switched != null && preparing == null) {
                        val at = library.entry(target.title.id, target.season, target.episode)?.takeIf { !it.watched && it.positionMs > 5_000 }?.positionMs
                        if (at != null) Text("The source you pick starts at ${clock(at)}, where you were.", color = Palette.accentHigh, style = MaterialTheme.typography.bodyMedium)
                    }
                    if (accountMiss && preparing == null) {
                        Text("Nothing for this $kindWord is in your ${prefs.debrid.label} account yet, so pick a source.", color = Palette.muted, style = MaterialTheme.typography.bodyMedium)
                    }
                }
            }
            if (!shown.isNullOrEmpty() && (qualities.isNotEmpty() || audioChoices.isNotEmpty())) {
                item(key = "filters") {
                    Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = Spacing.page), horizontalArrangement = Arrangement.spacedBy(Spacing.buttons)) {
                        if (qualities.isNotEmpty()) {
                            (listOf<String?>(null) + qualities).forEach { q ->
                                FilterChip(
                                    selected = filter == q,
                                    onClick = {
                                        filter = q
                                        if (list.orEmpty().none { hasAudio(it, audio) && hasQuality(it, q) }) audio = null
                                        showAll = false
                                    },
                                    label = { Text(q ?: "All") },
                                )
                            }
                        }
                        audioChoices.forEach { (code, name) ->
                            FilterChip(
                                selected = audio == code,
                                onClick = {
                                    audio = if (audio == code) null else code
                                    if (list.orEmpty().none { hasAudio(it, audio) && hasQuality(it, filter) }) filter = null
                                    showAll = false
                                },
                                label = { Text("$name audio") },
                            )
                        }
                    }
                }
            }
            when {
                loadError != null -> item(key = "error") { Message("Couldn't load sources", loadError, action = "Try again", onAction = { attempt++ }) }
                shown == null -> item(key = "loading") { if (preparing == null) Loading(if (list == null) "Finding sources…" else "Starting…") }
                shown.isEmpty() && cinemaHidden > 0 && filter == null -> item(key = "cinema") {
                    val inLibrary = library.titles.any { it.title.id == target.title.id }
                    Message(
                        "Only cinema copies so far",
                        "Every source ${prefs.indexer.label} has for this $kindWord was recorded in a cinema, so The Den hides them. " +
                            "A proper copy usually turns up once it is out to stream or on disc.",
                        action = if (inLibrary) "In watchlist" else "Add to watchlist",
                        onAction = { app.library.toggle(target.title) },
                    )
                }
                shown.isEmpty() -> item(key = "none") {
                    Message(
                        "No sources found",
                        "${prefs.indexer.label} has nothing for this $kindWord" + (if (omitted > 0) " ($omitted direct links skipped)" else "") + ". Try the other source finder in Settings.",
                    )
                }
                else -> {
                    items(shown, key = { streamKey(it) }) { s ->
                        SourceRow(
                            app, s, labels[s].orEmpty(),
                            inAccount = s.infoHash in ready.orEmpty(),
                            note = when {
                                streamKey(s) in failedKeys -> "Couldn't play on this phone"
                                switched != null && streamKey(s) == switched.stream -> if (switched.failed) "Couldn't play on this phone" else "Playing now · tap to carry on"
                                s != liked -> null
                                target.season != null -> "Like the last episode you played"
                                else -> "Last played"
                            },
                            failed = streamKey(s) in failedKeys,
                            enabled = preparing == null,
                            onClick = { play(s) },
                        )
                        HorizontalDivider(Modifier.padding(horizontal = Spacing.page), color = Palette.outline.copy(alpha = 0.5f))
                    }
                    if (!expanded && rest.isNotEmpty()) {
                        item(key = "show-all") {
                            TextButton(onClick = { showAll = true }, modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp)) {
                                Text("Show all ${inFilter.orEmpty().size} sources")
                            }
                        }
                    }
                }
            }
        }
        if (preparing != null || starting) {
            Preparing(
                target,
                poster = target.title.poster,
                status = when {
                    preparing != null -> "Getting it ready on ${prefs.debrid.label}"
                    handedOff -> "Starting"
                    else -> "Finding the best source"
                },
                note = retryNote.takeIf { preparing != null },
                onCancel = {
                    if (preparing != null) {
                        job?.cancel()
                        preparing = null
                        autoPick = null
                        decided = true
                    } else {
                        onBack()
                    }
                },
                cancelLabel = if (autoStarted || starting) "Show all sources" else "Cancel",
            )
        }
    }
}

/** One source: its quality, name, what is known of it, size and seeders. Tap plays it. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun SourceRow(app: PhoneApp, s: StreamCandidate, quality: String, inAccount: Boolean, note: String?, failed: Boolean, enabled: Boolean, onClick: () -> Unit) {
    val info = remember(s) { app.playback.info(s) }
    val title = s.name.lines().firstOrNull { it.isNotBlank() }.orEmpty()
    val tags = listOfNotNull(info.audio, info.codec, info.source, info.languages.take(3).joinToString(" ").ifEmpty { null }, info.tracker)
    Row(
        Modifier
            .fillMaxWidth()
            .heightIn(min = 64.dp)
            .clickable(enabled = enabled, onClick = onClick, onClickLabel = "Play")
            .padding(horizontal = Spacing.page, vertical = 10.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Badge(quality, Palette.surfaceHigh, Palette.accentHigh, Modifier.width(52.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            if (note != null) Text(note, style = MaterialTheme.typography.labelSmall, color = if (failed) Palette.error else Palette.accentHigh)
            Text(title, style = MaterialTheme.typography.bodyMedium, color = if (failed) Palette.muted else Palette.text, fontWeight = FontWeight.Medium, maxLines = 2, overflow = TextOverflow.Ellipsis)
            if (inAccount || info.hdr.isNotEmpty() || tags.isNotEmpty()) {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    if (inAccount) Badge("In your account", Palette.ok, Color(0xFF0B2A14))
                    info.hdr.forEach { Badge(it, Palette.accent, Palette.onAccent) }
                    tags.forEach { Badge(it, Palette.surfaceHigh, Color(0xFFC9CCD4)) }
                }
            }
        }
        Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(formatSize(s.size) ?: "–", style = MaterialTheme.typography.bodySmall, color = Palette.text)
            s.seeders?.let { Text("$it seeders", style = MaterialTheme.typography.labelSmall, color = Palette.muted) }
        }
    }
}

@Composable
private fun Badge(text: String, background: Color, color: Color, modifier: Modifier = Modifier) {
    Text(
        text,
        style = MaterialTheme.typography.labelSmall,
        color = color,
        maxLines = 1,
        textAlign = TextAlign.Center,
        modifier = modifier.clip(RoundedCornerShape(4.dp)).background(background).padding(horizontal = 6.dp, vertical = 2.dp),
    )
}

/**
 * Between tapping a source and the picture: the title over its dimmed poster, the episode,
 * a moving bar and what is happening. It can take up to a minute when the debrid service
 * has to fetch the release first.
 */
@Composable
private fun Preparing(target: PlayTarget, poster: String?, status: String, note: String?, onCancel: () -> Unit, cancelLabel: String) {
    Box(Modifier.fillMaxSize().background(Palette.background).clickable(enabled = false) {}) {
        if (poster != null) {
            AsyncImage(model = poster, contentDescription = null, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize(), alpha = 0.25f)
            Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0f to Color.Transparent, 1f to Palette.background)))
        }
        Column(
            Modifier.align(Alignment.Center).fillMaxWidth().padding(32.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Text(target.title.name, style = MaterialTheme.typography.headlineSmall, color = Palette.text, textAlign = TextAlign.Center)
            episodeLabel(target.season, target.episode)?.let { Text(it, color = Palette.muted) }
            LinearProgressIndicator(Modifier.fillMaxWidth(0.6f).padding(vertical = 8.dp))
            Text(status, color = Palette.text, style = MaterialTheme.typography.bodyMedium)
            note?.let { Text(it, color = Palette.muted, style = MaterialTheme.typography.bodySmall, textAlign = TextAlign.Center) }
            OutlinedButton(onClick = onCancel, modifier = Modifier.padding(top = 8.dp)) { Text(cancelLabel) }
        }
    }
}

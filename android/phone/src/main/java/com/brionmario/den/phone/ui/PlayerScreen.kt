package com.brionmario.den.phone.ui

import android.content.Context
import android.os.Looper
import android.view.Gravity
import android.view.ViewGroup
import android.widget.FrameLayout
import android.content.pm.ActivityInfo
import android.graphics.Typeface
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.activity.compose.LocalActivity
import androidx.annotation.OptIn
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.PointerInputScope
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.TrackSelectionOverride
import androidx.media3.common.Tracks
import androidx.media3.common.VideoSize
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.okhttp.OkHttpDataSource
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.DefaultAudioSink
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.CaptionStyleCompat
import androidx.media3.ui.PlayerView
import androidx.media3.ui.SubtitleView
import com.brionmario.den.core.Picture
import com.brionmario.den.core.Role
import com.brionmario.den.core.Speed
import com.brionmario.den.core.Subtitle
import com.brionmario.den.player.moveSubtitles
import com.brionmario.den.player.SubtitleDelay
import com.brionmario.den.core.SubtitleTiming
import androidx.media3.exoplayer.text.TextOutput
import androidx.media3.exoplayer.Renderer
import com.brionmario.den.core.Target
import com.brionmario.den.core.carryTracks
import com.brionmario.den.core.languageName
import com.brionmario.den.core.qualifiesWatched
import com.brionmario.den.core.rankSubtitles
import com.brionmario.den.core.subtitleRejection
import com.brionmario.den.core.subtitleTarget
import com.brionmario.den.core.trackLabels
import com.brionmario.den.data.ADDED_SUBTITLE
import com.brionmario.den.data.Http
import com.brionmario.den.data.PlayerTrack
import com.brionmario.den.data.SavedRelease
import com.brionmario.den.data.SkipMode
import com.brionmario.den.data.SubtitleSize
import com.brionmario.den.data.SubtitleStyle
import com.brionmario.den.data.episodeLabel
import com.brionmario.den.data.playerTracks
import com.brionmario.den.data.streamHash
import com.brionmario.den.data.subtitleConfigurations
import com.brionmario.den.data.subtitleMime
import com.brionmario.den.model.Kind
import com.brionmario.den.model.PlayTarget
import com.brionmario.den.model.Reconnect
import com.brionmario.den.model.Segment
import com.brionmario.den.model.SegmentKind
import com.brionmario.den.model.SkipRule
import com.brionmario.den.model.StreamCandidate
import com.brionmario.den.model.TitleDetail
import com.brionmario.den.phone.PhoneApp
import com.brionmario.den.phone.R
import com.brionmario.den.providers.SubtitleQuery
import com.brionmario.den.sound.NIGHT_MODE_HELP
import com.brionmario.den.sound.NightAudioProcessor
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File

private const val SEEK_STEP_MS = 10_000L
private const val CONTROLS_TIMEOUT_MS = 4_000L
/** Without known credit times, the next-episode card shows this long before the end. */
private const val UP_NEXT_BEFORE_END_MS = 30_000L
private const val UP_NEXT_SECONDS = 10
private const val SKIPPED_NOTE_MS = 6_000L
private const val FELL_BACK_NOTE_MS = 5_000L
/** Downloaded subtitle files, under the app cache; cleared when the player closes. */
private const val SUBTITLE_DIR = "subtitles"

/** A sheet over the video. */
private enum class Sheet { Tracks, Search, Speed, Timing }

/** What the subtitle search found, or why it couldn't. */
private sealed interface SubtitleSearch {
    data object Searching : SubtitleSearch
    data class Failed(val message: String) : SubtitleSearch
    data class Found(val results: List<Subtitle>, val downloading: ULong? = null, val error: String? = null) : SubtitleSearch
}

/**
 * The player, full screen and sideways. Tap shows or hides the controls; a double tap on
 * the left or right half goes back or on 10 seconds; a pinch fills the screen. It resumes where you stopped, saves
 * as it plays, tries the next source when one won't start, skips intros with IntroDB
 * times, and counts down to the next episode.
 */
@OptIn(UnstableApi::class)
@kotlin.OptIn(ExperimentalMaterial3Api::class)
@Composable
fun PlayerScreen(
    app: PhoneApp,
    request: PlayRequest,
    onExit: () -> Unit,
    /** The next episode's sources; [auto] starts one without asking. */
    onNext: (PlayTarget, auto: Boolean) -> Unit,
    /** The list in place of the player: [stream] is the source left, [failed] when it couldn't play. */
    onSources: (stream: StreamCandidate, failed: Boolean, failedKeys: Set<String>) -> Unit,
    /** Leaves the player for the title's page. */
    onTitle: () -> Unit,
) {
    val context = LocalContext.current
    val target = request.target
    val prefs by app.settings.state.collectAsState()
    val scope = rememberCoroutineScope()
    val hasSources = remember { request.folder == null || (target.title.imdbId != null && app.playback.debridReady()) }
    var error by remember { mutableStateOf<String?>(null) }
    var ended by remember { mutableStateOf(false) }
    var next by remember { mutableStateOf<PlayTarget?>(null) }
    var detail by remember { mutableStateOf<TitleDetail?>(null) }
    var playing by remember { mutableStateOf(false) }
    var buffering by remember { mutableStateOf(true) }
    var position by remember { mutableLongStateOf(0L) }
    var duration by remember { mutableLongStateOf(0L) }
    var controls by remember { mutableStateOf(false) }
    var sheet by remember { mutableStateOf<Sheet?>(null) }
    var interaction by remember { mutableIntStateOf(0) }
    // Dragging the seek bar: where it would go, shown until let go.
    var scrubbing by remember { mutableStateOf<Long?>(null) }
    // The last double tap: -1 back, 1 on, with a counter so the mark shows again.
    var jump by remember { mutableStateOf<Pair<Int, Int>?>(null) }
    var tracks by remember { mutableStateOf<List<PlayerTrack>>(emptyList()) }
    var search by remember { mutableStateOf<SubtitleSearch>(SubtitleSearch.Searching) }
    var hash by remember { mutableStateOf<ULong?>(null) }
    var hashTried by remember { mutableStateOf(false) }
    var restore by remember { mutableStateOf(Handoff.carriedTracks?.takeIf { it.first == target.title.id }?.second) }
    var pendingAdded by remember { mutableStateOf<String?>(null) }
    var speed by remember { mutableFloatStateOf(Handoff.carriedSpeed?.takeIf { it.first == target.title.id }?.second ?: 1f) }
    var firstFrameShown by remember { mutableStateOf(false) }
    var leaving by remember { mutableStateOf(false) }
    var segments by remember { mutableStateOf<List<Segment>>(emptyList()) }
    var active by remember { mutableStateOf<Segment?>(null) }
    var autoSkipped by remember { mutableStateOf<Set<Segment>>(emptySet()) }
    var skippedNote by remember { mutableStateOf<Segment?>(null) }
    var creditsDismissed by remember { mutableStateOf(false) }
    var upNext by remember { mutableStateOf(false) }
    var upNextLeft by remember { mutableIntStateOf(UP_NEXT_SECONDS) }
    var upNextDismissed by remember { mutableStateOf(false) }
    var positionJumps by remember { mutableIntStateOf(0) }
    LaunchedEffect(Unit) {
        Handoff.carriedTracks = null
        Handoff.carriedSpeed = null
    }
    var stream by remember { mutableStateOf(request.stream) }
    var url by remember { mutableStateOf(request.url) }
    var fallbacks by remember { mutableStateOf(request.fallbacks) }
    var failedKeys by remember { mutableStateOf(request.failed) }
    val fallbackTotal = remember { request.triedBefore + request.fallbacks.size }
    var tried by remember { mutableIntStateOf(request.triedBefore) }
    var trying by remember { mutableStateOf<StreamCandidate?>(null) }
    var tryJob by remember { mutableStateOf<Job?>(null) }
    var fellBack by remember { mutableStateOf(false) }
    var reconnects by remember { mutableIntStateOf(0) }
    var reconnecting by remember { mutableStateOf(false) }
    var shape by remember { mutableStateOf(0 to 0) }

    // Sideways and with the system bars away while the player is up; as before when it goes.
    val activity = LocalActivity.current
    val view = LocalView.current
    DisposableEffect(activity) {
        val window = activity?.window
        val before = activity?.requestedOrientation
        activity?.requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
        val bars = window?.let { WindowCompat.getInsetsController(it, view) }
        bars?.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        bars?.hide(WindowInsetsCompat.Type.systemBars())
        onDispose {
            bars?.show(WindowInsetsCompat.Type.systemBars())
            activity?.requestedOrientation = before ?: ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
        }
    }

    val startAt = remember {
        val saved = app.library.progress(target.title.id, target.season, target.episode)
        if (!request.fromStart && saved != null && !saved.watched && saved.positionMs > 5_000) saved.positionMs else 0L
    }
    fun mediaItem(link: String) = MediaItem.Builder()
        .setUri(link)
        .setMediaMetadata(MediaMetadata.Builder().setTitle("${target.title.name} ${target.label}").build())
        .setSubtitleConfigurations(request.folder?.subtitleConfigurations().orEmpty())
        .build()

    // Whether the picture fills the screen, cutting off what doesn't fit, for this video only.
    var fill by remember { mutableStateOf(false) }
    var screen by remember { mutableStateOf(IntSize.Zero) }

    // How far the subtitles are moved, for this video and these subtitles only.
    var timing by remember { mutableIntStateOf(0) }
    val subtitleDelay = remember { SubtitleDelay() }
    fun setTiming(ms: Int) {
        timing = ms
        subtitleDelay.ms = ms
    }

    val night = remember { NightAudioProcessor().apply { on = app.settings.state.value.nightMode } }
    LaunchedEffect(prefs.nightMode) { night.on = prefs.nightMode }
    val player = remember {
        val dataSource = DefaultDataSource.Factory(context, if (request.folder == null) OkHttpDataSource.Factory(Http.media) else OkHttpDataSource.Factory(Http.folderMedia).setDefaultRequestProperties(request.folder.headers))
        val renderers = PhoneRenderersFactory(context, night, subtitleDelay).setEnableDecoderFallback(true)
        ExoPlayer.Builder(context, renderers)
            .setMediaSourceFactory(DefaultMediaSourceFactory(dataSource))
            .setSeekBackIncrementMs(SEEK_STEP_MS)
            .setSeekForwardIncrementMs(SEEK_STEP_MS)
            .build()
            .apply {
                val p = app.settings.state.value
                trackSelectionParameters = trackSelectionParameters.buildUpon()
                    .setPreferredAudioLanguage(p.audioLanguage)
                    .apply {
                        // Off: a track the file marks as default stays off too; forced subtitles still show.
                        if (p.autoSubtitles) setPreferredTextLanguages(*p.subtitleLanguages.toTypedArray())
                        else setIgnoredTextSelectionFlags(C.SELECTION_FLAG_DEFAULT)
                    }
                    .build()
                setMediaItem(mediaItem(request.url), startAt)
                if (speed != 1f) setPlaybackSpeed(speed)
                playWhenReady = true
                prepare()
            }
    }

    fun save() {
        val p = player.currentPosition
        val d = player.duration.takeIf { it != C.TIME_UNSET && it > 0 }
        // Nothing seen yet: what was saved before stays as it is.
        if (d == null && (p <= 0 || p == startAt)) return
        app.library.record(target.title, target.season, target.episode, p, d, watched = qualifiesWatched(p, d))
    }

    fun refreshTime() {
        position = player.currentPosition.coerceAtLeast(0)
        duration = player.duration.takeIf { it != C.TIME_UNSET && it > 0 } ?: 0
    }

    fun toSources(failedNow: Boolean = false) {
        if (leaving) return
        leaving = true
        tryJob?.cancel()
        val failed = if (failedNow) failedKeys + streamKey(stream) else failedKeys
        onSources(stream, streamKey(stream) in failed, failed)
    }

    /** The source playing wouldn't start: the next fallback plays from the same place; with none left, the list. */
    fun tryNext() {
        failedKeys = failedKeys + streamKey(stream)
        tryJob = scope.launch {
            while (true) {
                val candidate = fallbacks.firstOrNull()
                if (candidate == null) {
                    trying = null
                    toSources()
                    return@launch
                }
                fallbacks = fallbacks.drop(1)
                tried++
                trying = candidate
                try {
                    val resolved = app.playback.resolve(target, candidate)
                    app.library.rememberRelease(target.title.id, SavedRelease(candidate.name, candidate.filename ?: resolved.fileName, resolved.file.size))
                    stream = candidate
                    url = resolved.url
                    hash = null
                    hashTried = false
                    player.setMediaItem(mediaItem(resolved.url), startAt)
                    player.prepare()
                    player.play()
                    return@launch
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    failedKeys = failedKeys + streamKey(candidate)
                }
            }
        }
    }

    fun showControls() {
        refreshTime()
        controls = true
        interaction++
    }

    fun togglePause() {
        if (player.isPlaying) player.pause() else player.play()
        interaction++
    }

    fun seekBy(ms: Long) {
        val end = player.duration.takeIf { it != C.TIME_UNSET && it > 0 } ?: Long.MAX_VALUE
        player.seekTo((player.currentPosition + ms).coerceIn(0, end))
        refreshTime()
        interaction++
    }

    fun selectSubtitle(key: Long?) {
        val t = tracks.firstOrNull { it.track.id == key && it.track.role == Role.SUBTITLE }
        // Other subtitles have a timing of their own.
        if (t != null && !t.track.selected) setTiming(0)
        val b = player.trackSelectionParameters.buildUpon().clearOverridesOfType(C.TRACK_TYPE_TEXT)
        if (t == null) b.setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true)
        else b.setTrackTypeDisabled(C.TRACK_TYPE_TEXT, false).setOverrideForType(TrackSelectionOverride(t.group.mediaTrackGroup, t.index))
        player.trackSelectionParameters = b.build()
    }

    fun selectAudio(key: Long) {
        val t = tracks.firstOrNull { it.track.id == key && it.track.role == Role.AUDIO } ?: return
        player.trackSelectionParameters = player.trackSelectionParameters.buildUpon()
            .setOverrideForType(TrackSelectionOverride(t.group.mediaTrackGroup, t.index))
            .build()
    }

    fun setSpeed(s: Float) {
        speed = s
        player.setPlaybackSpeed(s)
    }

    fun goNext(n: PlayTarget, auto: Boolean = false) {
        if (leaving) return
        leaving = true
        player.pause()
        save()
        Handoff.carriedTracks = target.title.id to tracks.map { it.track }
        Handoff.carriedSpeed = target.title.id to speed
        onNext(n, auto)
    }

    fun runSearch() {
        search = SubtitleSearch.Searching
        scope.launch {
            search = try {
                if (!app.openSubtitles.ready) {
                    SubtitleSearch.Failed("Subtitle search isn't set up.")
                } else {
                    val languages = app.settings.state.value.subtitleLanguages
                    val at = target.title.imdbId?.let {
                        runCatching { subtitleTarget(Target(it, target.season?.toUInt(), target.episode?.toUInt())) }.getOrNull()
                    }
                    if (!hashTried) {
                        hash = streamHash(url, request.folder)
                        hashTried = true
                    }
                    val query = SubtitleQuery(
                        imdb = at?.imdb,
                        season = at?.season,
                        episode = at?.episode,
                        text = if (at == null) target.title.name else null,
                        languages = languages,
                        movieHash = hash,
                    )
                    SubtitleSearch.Found(rankSubtitles(app.openSubtitles.search(query).distinctBy { it.fileId }, languages).take(60))
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                SubtitleSearch.Failed(e.message ?: "The search failed. Try again.")
            }
        }
    }

    fun addSubtitle(sub: Subtitle) {
        val found = search as? SubtitleSearch.Found ?: return
        search = found.copy(downloading = sub.fileId, error = null)
        scope.launch {
            try {
                val file = app.openSubtitles.download(sub.fileId)
                val ext = file.fileName?.substringAfterLast('.', "")?.lowercase()?.takeIf { it.isNotEmpty() && it.all(Char::isLetterOrDigit) } ?: sub.format
                subtitleRejection(ext, file.bytes.size.toULong())?.let { throw IllegalStateException(it) }
                val mime = subtitleMime(ext) ?: throw IllegalStateException("The player can't show ${ext?.uppercase() ?: "these"} subtitles. Pick another.")
                val saved = withContext(Dispatchers.IO) {
                    File(context.cacheDir, SUBTITLE_DIR).apply { mkdirs() }.resolve("${sub.fileId}.$ext").apply { writeBytes(file.bytes) }
                }
                val id = ADDED_SUBTITLE + sub.fileId
                val config = MediaItem.SubtitleConfiguration.Builder(Uri.fromFile(saved))
                    .setMimeType(mime)
                    .setLanguage(sub.language)
                    .setLabel(file.fileName ?: sub.release.ifBlank { null })
                    .setId(id)
                    .build()
                val item = player.currentMediaItem ?: return@launch
                val configs = item.localConfiguration?.subtitleConfigurations.orEmpty().filter { it.id != id } + config
                restore = tracks.map { it.track }
                pendingAdded = id
                // Reloading the item with the file keeps the position; the tracks come back with it.
                player.setMediaItem(item.buildUpon().setSubtitleConfigurations(configs).build(), false)
                player.prepare()
                sheet = null
                player.play()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                search = found.copy(downloading = null, error = e.message ?: "The download failed. Try another.")
            }
        }
    }

    LaunchedEffect(target) {
        val d = quietly { app.catalog.around(target.title, target.season, target.episode) } ?: return@LaunchedEffect
        detail = d
        val s = target.season ?: return@LaunchedEffect
        val e = target.episode ?: return@LaunchedEffect
        next = d.episodeAfter(s, e)?.let { PlayTarget(target.title, it.season, it.episode) }
    }

    DisposableEffect(player) {
        val listener = object : Player.Listener {
            override fun onRenderedFirstFrame() {
                if (firstFrameShown) return
                firstFrameShown = true
                if (tried > 0) fellBack = true
                trying = null
            }

            override fun onVideoSizeChanged(size: VideoSize) {
                shape = (size.width * size.pixelWidthHeightRatio).toInt() to size.height
            }

            override fun onIsPlayingChanged(isPlaying: Boolean) { playing = isPlaying }

            override fun onPlaybackParametersChanged(params: PlaybackParameters) {
                if (params.speed != speed) speed = params.speed
            }

            override fun onPositionDiscontinuity(oldPosition: Player.PositionInfo, newPosition: Player.PositionInfo, reason: Int) {
                positionJumps++
            }

            override fun onTracksChanged(t: Tracks) {
                val list = playerTracks(t)
                tracks = list
                if (list.isEmpty()) return
                restore?.let { previous ->
                    restore = null
                    val plan = carryTracks(previous, list.map { it.track })
                    plan.audio?.let(::selectAudio)
                    if (pendingAdded == null) plan.subtitle?.let { selectSubtitle(it) }
                }
                pendingAdded?.let { id ->
                    val added = list.firstOrNull { p -> p.track.external && p.group.getTrackFormat(p.index).id?.endsWith(id) == true }
                    if (added != null) {
                        pendingAdded = null
                        selectSubtitle(added.track.id)
                    }
                }
            }

            override fun onPlaybackStateChanged(state: Int) {
                buffering = state == Player.STATE_BUFFERING || state == Player.STATE_IDLE
                if (state == Player.STATE_READY) {
                    reconnecting = false
                    reconnects = 0
                }
                if (state == Player.STATE_ENDED) {
                    save()
                    app.library.record(target.title, target.season, target.episode, player.duration.coerceAtLeast(0), player.duration.takeIf { it > 0 }, watched = true)
                    if (upNext) {
                        upNextLeft = 0
                        return
                    }
                    controls = false
                    ended = true
                }
            }

            override fun onPlayerError(e: PlaybackException) {
                if (!firstFrameShown && (fallbacks.isNotEmpty() || tried > 0)) {
                    tryNext()
                    return
                }
                save()
                // The connection dropped while it played: try again from the same place a few times.
                val connection = e.errorCode == PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_FAILED ||
                    e.errorCode == PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_TIMEOUT
                val wait = if (firstFrameShown) Reconnect.waitMs(connection, reconnects) else null
                if (wait != null) {
                    reconnects++
                    reconnecting = true
                    scope.launch {
                        delay(wait)
                        if (!leaving) player.prepare()
                    }
                    return
                }
                reconnecting = false
                controls = false
                error = if (request.folder != null) when (e.errorCode) {
                    PlaybackException.ERROR_CODE_DECODER_INIT_FAILED,
                    PlaybackException.ERROR_CODE_DECODING_FORMAT_UNSUPPORTED,
                    PlaybackException.ERROR_CODE_DECODING_FAILED,
                    -> "This phone can't decode this file's video or audio."
                    PlaybackException.ERROR_CODE_IO_BAD_HTTP_STATUS -> "This video isn't in your folder any more, or this phone needs pairing again in Settings."
                    PlaybackException.ERROR_CODE_IO_UNSPECIFIED,
                    PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_FAILED,
                    PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_TIMEOUT,
                    -> "${app.folder.state.value.address?.name ?: "Your computer"} isn't answering. Check that the folder server is running and both are on the same network."
                    else -> "Playback failed (${e.errorCodeName})."
                } else when (e.errorCode) {
                    PlaybackException.ERROR_CODE_DECODER_INIT_FAILED,
                    PlaybackException.ERROR_CODE_DECODING_FORMAT_UNSUPPORTED,
                    PlaybackException.ERROR_CODE_DECODING_FAILED,
                    -> "This phone can't decode this file's video or audio. Try another source, or turn on External player in Settings."
                    PlaybackException.ERROR_CODE_IO_BAD_HTTP_STATUS,
                    PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_FAILED,
                    PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_TIMEOUT,
                    -> "The stream stopped responding. The link may have expired: pick the source again."
                    else -> "Playback failed (${e.errorCodeName}). Try another source."
                }
            }
        }
        player.addListener(listener)
        onDispose {
            save()
            player.removeListener(listener)
            player.release()
            File(context.cacheDir, SUBTITLE_DIR).listFiles()?.forEach { it.delete() }
        }
    }

    // Save every 10 seconds while playing.
    LaunchedEffect(player) {
        while (true) {
            delay(10_000)
            if (player.isPlaying) save()
        }
    }

    // Keep the time current while the controls are up.
    LaunchedEffect(controls, sheet) {
        while (controls || sheet != null) {
            refreshTime()
            delay(500)
        }
    }

    // The controls hide after a few seconds of playback with nothing touched.
    LaunchedEffect(controls, playing, interaction, scrubbing, sheet) {
        if (controls && playing && scrubbing == null && sheet == null) {
            delay(CONTROLS_TIMEOUT_MS)
            controls = false
        }
    }

    LaunchedEffect(jump) {
        if (jump == null) return@LaunchedEffect
        delay(700)
        jump = null
    }

    // Near the end of an episode, the next one with a countdown, unless turned off or away.
    LaunchedEffect(next, prefs.autoplayNext, upNextDismissed) {
        if (next == null || !prefs.autoplayNext || upNextDismissed) return@LaunchedEffect
        while (true) {
            val d = player.duration
            val nearEnd = d != C.TIME_UNSET && d > UP_NEXT_BEFORE_END_MS * 4 && d - player.currentPosition <= UP_NEXT_BEFORE_END_MS
            if ((active?.kind == SegmentKind.Credits || nearEnd) && player.isPlaying) {
                upNextLeft = UP_NEXT_SECONDS
                upNext = true
                return@LaunchedEffect
            }
            delay(500)
        }
    }

    LaunchedEffect(upNext) {
        if (!upNext) return@LaunchedEffect
        next?.let { n -> if (prefs.skipMode != SkipMode.Off) launch { quietly { app.introDb.segments(n.title, n.season, n.episode) } } }
        while (upNextLeft > 0) {
            delay(1_000)
            if (player.isPlaying && upNextLeft > 0) upNextLeft--
        }
        next?.let { goNext(it, auto = true) }
    }

    // Skip times, in the background; without them nothing changes.
    LaunchedEffect(target, prefs.skipMode == SkipMode.Off) {
        segments = if (prefs.skipMode == SkipMode.Off) emptyList() else quietly { app.introDb.segments(target.title, target.season, target.episode) }.orEmpty()
    }

    // Which segment is playing: wakes at the next start or end, and after a seek, pause or play.
    LaunchedEffect(segments, playing, positionJumps) {
        if (segments.isEmpty()) {
            active = null
            return@LaunchedEffect
        }
        while (true) {
            val d = player.duration.takeIf { it != C.TIME_UNSET && it > 0 }
            if (d == null) {
                delay(500)
                continue
            }
            val usable = SkipRule.usable(segments, d)
            val p = player.currentPosition
            active = SkipRule.activeAt(usable, p)
            if (!player.isPlaying) return@LaunchedEffect
            val at = SkipRule.nextChange(usable, p) ?: return@LaunchedEffect
            delay((at - p).coerceIn(100, 30_000))
        }
    }

    // In Skip automatically, an intro or recap is skipped the first time it plays, with a note.
    LaunchedEffect(active) {
        val s = active ?: return@LaunchedEffect
        if (s.kind != SegmentKind.Credits && prefs.skipMode == SkipMode.Auto && s !in autoSkipped) {
            autoSkipped = autoSkipped + s
            player.seekTo(s.endMs)
            skippedNote = s
        }
    }
    LaunchedEffect(skippedNote) {
        if (skippedNote == null) return@LaunchedEffect
        delay(SKIPPED_NOTE_MS)
        skippedNote = null
    }

    fun skip(s: Segment) {
        if (s.kind == SegmentKind.Credits) player.seekTo(player.duration.takeIf { it != C.TIME_UNSET && it > 0 } ?: s.endMs)
        else player.seekTo(s.endMs)
        player.play()
    }

    LaunchedEffect(fellBack) {
        if (!fellBack) return@LaunchedEffect
        delay(FELL_BACK_NOTE_MS)
        fellBack = false
    }

    DisposableEffect(view, playing) {
        view.keepScreenOn = playing
        onDispose { view.keepScreenOn = false }
    }

    // In the small window there is only the video.
    val pip = rememberPip(playing, shape.first, shape.second, onToggle = ::togglePause)
    LaunchedEffect(pip.on) {
        if (!pip.on) return@LaunchedEffect
        controls = false
        sheet = null
    }

    // Leaving the app pauses, so the film doesn't play on unseen, and saves. In the small window it is still seen;
    // closing that comes here too.
    LifecycleEventEffect(Lifecycle.Event.ON_STOP) {
        player.pause()
        save()
    }

    BackHandler {
        when {
            sheet == Sheet.Search -> sheet = Sheet.Tracks
            sheet != null -> sheet = null
            trying != null -> toSources()
            else -> onExit()
        }
    }

    val timeFormat = remember { android.text.format.DateFormat.getTimeFormat(context) }
    val endsAt = if (duration > 0) "Ends at " + timeFormat.format(java.util.Date(System.currentTimeMillis() + ((duration - position) / speed).toLong())) else null
    val episodeName = detail?.episodes?.firstOrNull { it.season == target.season && it.episode == target.episode }?.title
    val episodeLine = episodeLabel(target.season, target.episode)?.let { listOfNotNull(it, episodeName).joinToString(" · ") }
    val finished = error != null || ended

    Box(
        Modifier
            .fillMaxSize()
            .background(Color.Black)
            .pointerInput(finished) {
                if (finished) return@pointerInput
                detectTapGestures(
                    onTap = { if (sheet == Sheet.Timing) sheet = null else if (controls) controls = false else showControls() },
                    onDoubleTap = { at ->
                        val back = at.x < size.width / 2
                        seekBy(if (back) -SEEK_STEP_MS else SEEK_STEP_MS)
                        jump = (if (back) -1 else 1) to ((jump?.second ?: 0) + 1)
                    },
                )
            }
            .pointerInput(finished) {
                if (!finished) detectPinch { fill = it }
            },
    ) {
        AndroidView(
            factory = { ctx ->
                PlayerView(ctx).apply {
                    useController = false
                    resizeMode = AspectRatioFrameLayout.RESIZE_MODE_FIT
                    setShutterBackgroundColor(android.graphics.Color.BLACK)
                    setKeepContentOnPlayerReset(true)
                    this.player = player
                }
            },
            update = { v ->
                // The small window has the video's own shape.
                val filled = fill && !pip.on
                v.resizeMode = if (filled) AspectRatioFrameLayout.RESIZE_MODE_ZOOM else AspectRatioFrameLayout.RESIZE_MODE_FIT
                v.subtitleView?.let {
                    keepOnScreen(it, screen.takeIf { filled })
                    styleSubtitles(it, prefs.subtitleStyle, prefs.subtitleSize, lifted = controls)
                }
            },
            modifier = Modifier.fillMaxSize().onSizeChanged { screen = it },
        )

        if ((buffering || trying != null) && !finished) {
            CircularProgressIndicator(Modifier.align(Alignment.Center).size(48.dp), color = Palette.accentHigh, strokeWidth = 3.dp)
        }

        if (pip.on) return@Box

        jump?.let { (direction, _) ->
            Box(
                Modifier.align(if (direction < 0) Alignment.CenterStart else Alignment.CenterEnd).padding(horizontal = 64.dp)
                    .clip(CircleShape).background(Color.Black.copy(alpha = 0.5f)).padding(16.dp),
            ) {
                Text(if (direction < 0) "−10 s" else "+10 s", color = Color.White, style = MaterialTheme.typography.titleMedium)
            }
        }

        AnimatedVisibility(visible = controls && !finished, enter = fadeIn(), exit = fadeOut(), modifier = Modifier.fillMaxSize()) {
            Controls(
                title = target.title.name,
                subtitle = episodeLine,
                playing = playing,
                position = scrubbing ?: position,
                duration = duration,
                endsAt = endsAt,
                speed = speed,
                hasNext = next != null,
                onBack = onExit,
                onToggle = ::togglePause,
                onSeekBy = ::seekBy,
                onScrub = { scrubbing = it; interaction++ },
                onScrubDone = {
                    scrubbing?.let { player.seekTo(it); refreshTime() }
                    scrubbing = null
                },
                onTracks = { sheet = Sheet.Tracks },
                onSpeed = { sheet = Sheet.Speed },
                onPip = pip.enter,
                fill = fill,
                onFill = if (Picture.leavesBars(screen.width, screen.height, shape.first.toFloat() / shape.second)) ({ fill = !fill; interaction++ }) else null,
                onSources = if (hasSources) ({ toSources() }) else null,
                onEpisodes = if (target.title.kind == Kind.Series) onTitle else null,
                onNext = { next?.let { goNext(it) } },
            )
        }

        // At the top, so the subtitles stay in view.
        if (sheet == Sheet.Timing && !finished) TimingCard(timing, onMove = ::setTiming, onDone = { sheet = null })

        // Bottom right: Skip intro, the skipped note, or the next-episode card.
        Column(Modifier.align(Alignment.BottomEnd).safeDrawingPadding().padding(end = 24.dp, bottom = if (controls) 120.dp else 24.dp), horizontalAlignment = Alignment.End) {
            val s = active
            val n = next
            when {
                finished -> Unit
                upNext && n != null -> UpNextCard(
                    label = episodeLabel(n.season, n.episode)?.let { e -> listOfNotNull(e, detail?.episodes?.firstOrNull { it.season == n.season && it.episode == n.episode }?.title).joinToString(" · ") } ?: "Next episode",
                    secondsLeft = upNextLeft,
                    onPlay = { goNext(n, auto = true) },
                    onCredits = { upNextDismissed = true; creditsDismissed = true; upNext = false },
                )
                skippedNote != null -> skippedNote?.let { note ->
                    PillButton("${note.kind.doneLabel} · ${note.kind.watchLabel}") {
                        player.seekTo(note.startMs)
                        skippedNote = null
                        player.play()
                    }
                }
                s != null && s.kind == SegmentKind.Credits && !creditsDismissed && !(n != null && prefs.autoplayNext && !upNextDismissed) ->
                    Row(horizontalArrangement = Arrangement.spacedBy(Spacing.buttons)) {
                        PillButton("Watch credits", filled = false) { creditsDismissed = true }
                        PillButton(if (n != null) "Next episode" else s.kind.skipLabel) { if (n != null) goNext(n) else skip(s) }
                    }
                s != null && s.kind != SegmentKind.Credits && s !in autoSkipped -> PillButton(s.kind.skipLabel) { skip(s) }
            }
        }

        // Top: what is happening with the source or the connection.
        val note: Pair<String, String>? = when {
            trying != null -> "Trying another source · $tried of $fallbackTotal" to "The last one wouldn't start."
            reconnecting && error == null -> "Connection lost" to "Trying again from where it stopped."
            fellBack -> "Playing another source" to "The first one wouldn't start."
            else -> null
        }
        note?.let { (title, body) ->
            Column(
                Modifier.align(Alignment.TopCenter).safeDrawingPadding().padding(top = 16.dp)
                    .clip(RoundedCornerShape(12.dp)).background(Palette.surface.copy(alpha = 0.92f)).padding(horizontal = 16.dp, vertical = 10.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Text(title, color = Palette.text, style = MaterialTheme.typography.titleSmall)
                Text(body, color = Palette.muted, style = MaterialTheme.typography.bodySmall)
                if (trying != null) TextButton(onClick = { toSources() }) { Text("Choose a source") }
            }
        }

        val message = error
        if (message != null) {
            EndPanel {
                Text(message, style = MaterialTheme.typography.titleMedium, color = Palette.error, textAlign = TextAlign.Center)
                Row(horizontalArrangement = Arrangement.spacedBy(Spacing.buttons)) {
                    OutlinedButton(onClick = onExit) { Text("Back") }
                    if (hasSources) Button(onClick = { toSources(failedNow = true) }) { Text("Other sources") }
                }
            }
        } else if (ended) {
            val n = next
            EndPanel {
                Text(episodeLabel(target.season, target.episode)?.let { "You finished $it" } ?: "You finished ${target.title.name}", style = MaterialTheme.typography.titleMedium, color = Palette.text)
                if (n != null) {
                    Text("Next: " + (episodeLabel(n.season, n.episode) ?: ""), color = Palette.muted)
                    Row(horizontalArrangement = Arrangement.spacedBy(Spacing.buttons)) {
                        OutlinedButton(onClick = onExit) { Text("Back") }
                        Button(onClick = { goNext(n, auto = true) }) { Text("Next episode") }
                    }
                } else {
                    Row(horizontalArrangement = Arrangement.spacedBy(Spacing.buttons)) {
                        OutlinedButton(onClick = { ended = false; player.seekTo(0); player.play() }) { Text("Watch again") }
                        Button(onClick = onExit) { Text("Back") }
                    }
                }
            }
        }
    }

    when (sheet) {
        Sheet.Tracks -> {
            fun rows(role: Role): List<TrackRow> {
                val of = tracks.filter { it.track.role == role }
                val labels = trackLabels(role, of.map { it.track }, target.title.name, episodeName)
                return of.mapIndexed { i, p -> TrackRow(p.track.id, labels[i].primary, labels[i].detail, p.track.selected) }
            }
            val subs = rows(Role.SUBTITLE)
            TracksSheet(
                subtitles = listOf(TrackRow(null, "Off", null, subs.none { it.selected })) + subs,
                audio = rows(Role.AUDIO),
                style = prefs.subtitleStyle,
                night = prefs.nightMode,
                onSubtitle = { selectSubtitle(it); sheet = null },
                onAudio = { selectAudio(it); sheet = null },
                onSearch = {
                    sheet = Sheet.Search
                    if (search !is SubtitleSearch.Found) runSearch()
                },
                timing = if (subs.any { it.selected }) SubtitleTiming.label(timing) else null,
                onTiming = { controls = false; sheet = Sheet.Timing },
                onStyle = { app.settings.update { p -> p.copy(subtitleStyle = it) } },
                onNight = { app.settings.update { p -> p.copy(nightMode = it) } },
                onDismiss = { sheet = null },
            )
        }
        Sheet.Search -> SearchSheet(
            languages = prefs.subtitleLanguages.joinToString(", ") { languageName(it) ?: it },
            state = search,
            onPick = ::addSubtitle,
            onRetry = ::runSearch,
            onDismiss = { sheet = null },
        )
        Sheet.Speed -> SpeedSheet(speed, onPick = { setSpeed(it) }, onDismiss = { sheet = null })
        Sheet.Timing, null -> Unit
    }
}

/** The player's usual parts, with [night] in the way of the sound and [subtitleDelay] of the subtitles. */
@OptIn(UnstableApi::class)
private class PhoneRenderersFactory(context: Context, private val night: NightAudioProcessor, private val subtitleDelay: SubtitleDelay) : DefaultRenderersFactory(context) {
    override fun buildTextRenderers(context: Context, output: TextOutput, outputLooper: Looper, extensionRendererMode: Int, out: ArrayList<Renderer>) {
        super.buildTextRenderers(context, output, outputLooper, extensionRendererMode, out)
        out.moveSubtitles(subtitleDelay)
    }

    override fun buildAudioSink(context: Context, enableFloatOutput: Boolean, enableAudioTrackPlaybackParams: Boolean): AudioSink =
        DefaultAudioSink.Builder(context)
            .setEnableFloatOutput(enableFloatOutput)
            .setEnableAudioOutputPlaybackParameters(enableAudioTrackPlaybackParams)
            .setAudioProcessors(arrayOf(night))
            .build()
}

/** Calls [onFill] as a pinch ends: true when the fingers moved apart, false when together. */
private suspend fun PointerInputScope.detectPinch(onFill: (Boolean) -> Unit) = awaitEachGesture {
    awaitFirstDown(requireUnconsumed = false)
    var zoom = 1f
    do {
        val event = awaitPointerEvent()
        zoom *= event.calculateZoom()
        // Two fingers never count as a tap.
        if (event.changes.size > 1) event.changes.forEach { it.consume() }
    } while (event.changes.any { it.pressed })
    if (zoom > 1.08f) onFill(true) else if (zoom < 0.92f) onFill(false)
}

/** The subtitles are inside the picture, which is larger than the [screen] when it fills it: they keep to the screen then. Null for the picture. */
@OptIn(UnstableApi::class)
private fun keepOnScreen(view: SubtitleView, screen: IntSize?) {
    val width = screen?.width ?: ViewGroup.LayoutParams.MATCH_PARENT
    val height = screen?.height ?: ViewGroup.LayoutParams.MATCH_PARENT
    if (view.layoutParams.width == width && view.layoutParams.height == height) return
    view.layoutParams = FrameLayout.LayoutParams(width, height, Gravity.CENTER)
}

@OptIn(UnstableApi::class)
private fun styleSubtitles(view: SubtitleView, style: SubtitleStyle, size: SubtitleSize, lifted: Boolean) {
    view.setApplyEmbeddedStyles(false)
    view.setApplyEmbeddedFontSizes(false)
    view.setStyle(
        when (style) {
            SubtitleStyle.Shadow -> CaptionStyleCompat(
                android.graphics.Color.WHITE, android.graphics.Color.TRANSPARENT, android.graphics.Color.TRANSPARENT,
                CaptionStyleCompat.EDGE_TYPE_DROP_SHADOW, 0xCC000000.toInt(), Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD),
            )
            SubtitleStyle.Box -> CaptionStyleCompat(
                android.graphics.Color.WHITE, android.graphics.Color.BLACK, android.graphics.Color.TRANSPARENT,
                CaptionStyleCompat.EDGE_TYPE_NONE, android.graphics.Color.TRANSPARENT, Typeface.create("sans-serif-medium", Typeface.NORMAL),
            )
        },
    )
    view.setFractionalTextSize(SubtitleView.DEFAULT_TEXT_SIZE_FRACTION * size.scale)
    // Above the seek bar while the controls are up.
    view.setBottomPaddingFraction(if (lifted) 0.28f else SubtitleView.DEFAULT_BOTTOM_PADDING_FRACTION)
}

/** Over the video: a top bar, the middle buttons, and along the bottom the seek bar and actions. */
@Composable
private fun Controls(
    title: String,
    subtitle: String?,
    playing: Boolean,
    position: Long,
    duration: Long,
    endsAt: String?,
    speed: Float,
    hasNext: Boolean,
    onBack: () -> Unit,
    onToggle: () -> Unit,
    onSeekBy: (Long) -> Unit,
    onScrub: (Long) -> Unit,
    onScrubDone: () -> Unit,
    onTracks: () -> Unit,
    onSpeed: () -> Unit,
    /** Null on a phone without Picture in Picture. */
    onPip: (() -> Unit)?,
    fill: Boolean,
    /** Null when the picture has the screen's shape already. */
    onFill: (() -> Unit)?,
    /** Null when there are none to change to: a file from the folder and no debrid account. */
    onSources: (() -> Unit)?,
    /** Series only: leaves for the show's page and its episodes. */
    onEpisodes: (() -> Unit)?,
    onNext: () -> Unit,
) {
    Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.45f))) {
        Row(Modifier.align(Alignment.TopStart).fillMaxWidth().safeDrawingPadding().padding(8.dp), verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = onBack) { AppIcon(R.drawable.ic_back, contentDescription = "Close the player", tint = Color.White) }
            Column(Modifier.weight(1f)) {
                Text(title, color = Color.White, style = MaterialTheme.typography.titleMedium, maxLines = 1, overflow = TextOverflow.Ellipsis)
                subtitle?.let { Text(it, color = Color.White.copy(alpha = 0.75f), style = MaterialTheme.typography.bodySmall, maxLines = 1, overflow = TextOverflow.Ellipsis) }
            }
            if (onFill != null) {
                IconButton(onClick = onFill) { AppIcon(if (fill) R.drawable.ic_fit else R.drawable.ic_fill, contentDescription = if (fill) "Fit to screen" else "Fill screen", tint = Color.White) }
            }
            if (onPip != null) IconButton(onClick = onPip) { AppIcon(R.drawable.ic_pip, contentDescription = "Picture in Picture", tint = Color.White) }
        }
        Row(Modifier.align(Alignment.Center), horizontalArrangement = Arrangement.spacedBy(48.dp), verticalAlignment = Alignment.CenterVertically) {
            RoundButton(R.drawable.ic_replay, "Back 10 seconds", 52) { onSeekBy(-SEEK_STEP_MS) }
            RoundButton(if (playing) R.drawable.ic_pause else R.drawable.ic_play, if (playing) "Pause" else "Play", 72, onToggle)
            RoundButton(R.drawable.ic_forward10, "On 10 seconds", 52) { onSeekBy(SEEK_STEP_MS) }
        }
        Column(Modifier.align(Alignment.BottomCenter).fillMaxWidth().safeDrawingPadding().padding(horizontal = 16.dp, vertical = 4.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(clock(position), color = Color.White, style = MaterialTheme.typography.labelMedium)
                Slider(
                    value = if (duration > 0) position.toFloat() / duration else 0f,
                    onValueChange = { if (duration > 0) onScrub((it * duration).toLong()) },
                    onValueChangeFinished = onScrubDone,
                    enabled = duration > 0,
                    colors = SliderDefaults.colors(thumbColor = Palette.accentHigh, activeTrackColor = Palette.accent, inactiveTrackColor = Color.White.copy(alpha = 0.3f)),
                    modifier = Modifier.weight(1f).padding(horizontal = 12.dp),
                )
                Text(if (duration > 0) "-" + clock(duration - position) else "--:--", color = Color.White, style = MaterialTheme.typography.labelMedium)
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                endsAt?.let { Text(it, color = Color.White.copy(alpha = 0.75f), style = MaterialTheme.typography.labelSmall, modifier = Modifier.weight(1f)) } ?: Spacer(Modifier.weight(1f))
                // A show with other sources has the fullest row: on a small phone it scrolls.
                Row(Modifier.horizontalScroll(rememberScrollState())) {
                    ActionButton(R.drawable.ic_captions, "Subtitles", onTracks)
                    ActionButton(R.drawable.ic_speed, Speed.label(speed).let { if (it == "Normal") "Speed" else it }, onSpeed)
                    if (onSources != null) ActionButton(R.drawable.ic_sources, "Sources", onSources)
                    if (onEpisodes != null) ActionButton(R.drawable.ic_episodes, "Episodes", onEpisodes)
                    if (hasNext) ActionButton(R.drawable.ic_skip_next, "Next episode", onNext)
                }
            }
        }
    }
}

@Composable
private fun RoundButton(icon: Int, label: String, sizeDp: Int, onClick: () -> Unit) {
    Box(
        Modifier.size(sizeDp.dp).clip(CircleShape).background(Color.Black.copy(alpha = 0.35f)).clickable(onClickLabel = label, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) { AppIcon(icon, contentDescription = label, tint = Color.White, size = (sizeDp * 0.45f).dp) }
}

@Composable
private fun ActionButton(icon: Int, label: String, onClick: () -> Unit) {
    TextButton(onClick = onClick, modifier = Modifier.heightIn(min = 44.dp)) {
        AppIcon(icon, contentDescription = null, tint = Color.White, size = 18.dp)
        Spacer(Modifier.width(6.dp))
        Text(label, color = Color.White, style = MaterialTheme.typography.labelLarge)
    }
}

@Composable
private fun PillButton(label: String, filled: Boolean = true, onClick: () -> Unit) {
    if (filled) {
        Button(onClick = onClick, modifier = Modifier.heightIn(min = 44.dp)) { Text(label, fontWeight = FontWeight.SemiBold) }
    } else {
        FilledTonalButton(onClick = onClick, modifier = Modifier.heightIn(min = 44.dp)) { Text(label) }
    }
}

@Composable
private fun UpNextCard(label: String, secondsLeft: Int, onPlay: () -> Unit, onCredits: () -> Unit) {
    Column(
        Modifier.widthIn(max = 320.dp).clip(RoundedCornerShape(12.dp)).background(Palette.surface.copy(alpha = 0.94f)).padding(14.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Text("Next episode in $secondsLeft s", color = Palette.muted, style = MaterialTheme.typography.labelMedium)
        Text(label, color = Palette.text, style = MaterialTheme.typography.titleSmall, maxLines = 2, overflow = TextOverflow.Ellipsis)
        Row(horizontalArrangement = Arrangement.spacedBy(Spacing.buttons)) {
            OutlinedButton(onClick = onCredits) { Text("Watch credits") }
            Button(onClick = onPlay) { Text("Play now") }
        }
    }
}

@Composable
private fun BoxScope.EndPanel(content: @Composable () -> Unit) {
    Column(
        Modifier.align(Alignment.Center).widthIn(max = 420.dp).padding(24.dp).clip(RoundedCornerShape(16.dp)).background(Palette.surface).padding(24.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) { content() }
}

private class TrackRow(val key: Long?, val primary: String, val detail: String?, val selected: Boolean)

@kotlin.OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun TracksSheet(
    subtitles: List<TrackRow>,
    audio: List<TrackRow>,
    style: SubtitleStyle,
    night: Boolean,
    onSubtitle: (Long?) -> Unit,
    onAudio: (Long) -> Unit,
    onSearch: () -> Unit,
    /** How far the subtitles are moved, or null while they are off. */
    timing: String?,
    onTiming: () -> Unit,
    onStyle: (SubtitleStyle) -> Unit,
    onNight: (Boolean) -> Unit,
    onDismiss: () -> Unit,
) {
    fun LazyListScope.audioRows() {
        item { SheetHeading("Audio") }
        items(audio, key = { "a${it.key}" }) { r -> ChoiceRow(r.primary, r.selected, r.detail) { r.key?.let(onAudio) } }
        item { Box(Modifier.padding(horizontal = 24.dp)) { SwitchRow("Night mode", NIGHT_MODE_HELP, night, onNight) } }
    }
    @kotlin.OptIn(ExperimentalLayoutApi::class)
    fun LazyListScope.subtitleRows() {
        item { SheetHeading("Subtitles") }
        items(subtitles, key = { "s${it.key}" }) { r -> ChoiceRow(r.primary, r.selected, r.detail) { onSubtitle(r.key) } }
        item {
            FlowRow(Modifier.padding(horizontal = 24.dp, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(Spacing.buttons), itemVerticalAlignment = Alignment.CenterVertically) {
                OutlinedButton(onClick = onSearch) {
                    AppIcon(R.drawable.ic_search, contentDescription = null, size = 18.dp)
                    Spacer(Modifier.width(6.dp))
                    Text("Find subtitles")
                }
                SubtitleStyle.entries.forEach { s -> FilterChip(selected = s == style, onClick = { onStyle(s) }, label = { Text(s.label) }) }
            }
        }
        if (timing != null) item { ChoiceRow("Timing", selected = false, detail = timing, onClick = onTiming) }
    }
    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        sheetMaxWidth = 840.dp,
        containerColor = Palette.surface,
    ) {
        BoxWithConstraints(Modifier.navigationBarsPadding()) {
            val bottom = PaddingValues(bottom = 16.dp)
            if (audio.isNotEmpty() && maxWidth >= 560.dp) {
                // Side by side, each with its own scrolling, as on a TV.
                Row {
                    LazyColumn(Modifier.weight(1f), contentPadding = bottom) { audioRows() }
                    LazyColumn(Modifier.weight(1f), contentPadding = bottom) { subtitleRows() }
                }
            } else {
                LazyColumn(contentPadding = bottom) {
                    if (audio.isNotEmpty()) {
                        audioRows()
                        item { HorizontalDivider(Modifier.padding(vertical = 8.dp), color = Palette.outline) }
                    }
                    subtitleRows()
                }
            }
        }
    }
}

/** Moves the subtitles by a quarter of a second at a time, over the playing video. */
@Composable
private fun BoxScope.TimingCard(ms: Int, onMove: (Int) -> Unit, onDone: () -> Unit) {
    Column(
        Modifier.align(Alignment.TopCenter).safeDrawingPadding().padding(16.dp).widthIn(max = 420.dp)
            .clip(RoundedCornerShape(16.dp)).background(Palette.surface.copy(alpha = 0.94f)).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("Subtitle timing", style = MaterialTheme.typography.titleMedium, color = Palette.text, modifier = Modifier.weight(1f))
            TextButton(onClick = { onMove(0) }, enabled = ms != 0) { Text("Reset") }
            TextButton(onClick = onDone) { Text("Done") }
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            OutlinedButton(onClick = { onMove(SubtitleTiming.move(ms, -1)) }, enabled = ms > -SubtitleTiming.MOST_MS, modifier = Modifier.heightIn(min = 44.dp)) { Text("Earlier") }
            Text(SubtitleTiming.label(ms), style = MaterialTheme.typography.titleMedium, color = Palette.text, textAlign = TextAlign.Center, modifier = Modifier.weight(1f))
            OutlinedButton(onClick = { onMove(SubtitleTiming.move(ms, 1)) }, enabled = ms < SubtitleTiming.MOST_MS, modifier = Modifier.heightIn(min = 44.dp)) { Text("Later") }
        }
    }
}

@Composable
private fun SheetHeading(text: String) {
    Text(text, style = MaterialTheme.typography.titleMedium, color = Palette.text, modifier = Modifier.padding(horizontal = 24.dp, vertical = 8.dp))
}

@kotlin.OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun SearchSheet(languages: String, state: SubtitleSearch, onPick: (Subtitle) -> Unit, onRetry: () -> Unit, onDismiss: () -> Unit) {
    ModalBottomSheet(onDismissRequest = onDismiss, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true), containerColor = Palette.surface) {
        LazyColumn(Modifier.navigationBarsPadding(), contentPadding = PaddingValues(bottom = 16.dp)) {
            item {
                SheetHeading("Find subtitles")
                Text("From OpenSubtitles in $languages", color = Palette.muted, style = MaterialTheme.typography.bodySmall, modifier = Modifier.padding(horizontal = 24.dp))
            }
            when (state) {
                SubtitleSearch.Searching -> item { Loading("Searching…") }
                is SubtitleSearch.Failed -> item { Message("Couldn't search", state.message, "Try again", onRetry) }
                is SubtitleSearch.Found -> {
                    state.error?.let { e -> item { Text(e, color = Palette.error, modifier = Modifier.padding(horizontal = 24.dp, vertical = 8.dp)) } }
                    if (state.results.isEmpty()) item { Message("No subtitles found", "Try other languages in Settings › Subtitles.") }
                    items(state.results, key = { it.fileId.toString() }) { s ->
                        ChoiceRow(
                            resultTitle(s) + if (state.downloading == s.fileId) " · downloading…" else "",
                            selected = false,
                            detail = resultDetail(s),
                        ) { if (state.downloading == null) onPick(s) }
                    }
                }
            }
        }
    }
}

private fun resultTitle(s: Subtitle): String {
    val parts = mutableListOf(languageName(s.language) ?: s.language.uppercase())
    if (s.hearingImpaired) parts += "SDH"
    if (s.foreignPartsOnly) parts += "Foreign parts only"
    if (s.moviehashMatch) parts += "Matches this file"
    return parts.joinToString(" · ")
}

private fun resultDetail(s: Subtitle): String {
    val parts = mutableListOf<String>()
    s.release.trim().ifEmpty { s.fileName }?.let { parts += it }
    if (s.aiTranslated) parts += "AI translated"
    parts += when {
        s.downloadCount >= 1_000_000u -> "${s.downloadCount / 1_000_000u}M downloads"
        s.downloadCount >= 1_000u -> "${s.downloadCount / 1_000u}k downloads"
        else -> "${s.downloadCount} downloads"
    }
    return parts.joinToString(" · ")
}

@kotlin.OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun SpeedSheet(speed: Float, onPick: (Float) -> Unit, onDismiss: () -> Unit) {
    ModalBottomSheet(onDismissRequest = onDismiss, containerColor = Palette.surface) {
        Column(Modifier.navigationBarsPadding().padding(bottom = 24.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(16.dp)) {
            SheetHeading("Playback speed")
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(24.dp)) {
                OutlinedButton(onClick = { onPick(Speed.step(speed, -1)) }, enabled = speed > Speed.MIN) { Text("−") }
                Text(Speed.label(speed), style = MaterialTheme.typography.headlineSmall, color = Palette.text, modifier = Modifier.widthIn(min = 96.dp), textAlign = TextAlign.Center)
                OutlinedButton(onClick = { onPick(Speed.step(speed, 1)) }, enabled = speed < Speed.MAX) { Text("+") }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(Spacing.buttons)) {
                Speed.choices.forEach { s -> FilterChip(selected = s == speed, onClick = { onPick(s) }, label = { Text(Speed.label(s)) }) }
            }
            Spacer(Modifier.height(4.dp))
        }
    }
}

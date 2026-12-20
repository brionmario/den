package com.yeshandev.kinematv.data

import com.yeshandev.kinematv.model.EpisodeInfo
import com.yeshandev.kinematv.model.FolderName
import com.yeshandev.kinematv.model.Kind
import com.yeshandev.kinematv.model.PlayTarget
import com.yeshandev.kinematv.model.StreamCandidate
import com.yeshandev.kinematv.model.TitleDetail
import com.yeshandev.kinematv.model.TitleRef
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.updateAndGet
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.sync.withPermit
import kotlinx.serialization.Serializable
import java.io.File
import java.util.concurrent.ConcurrentHashMap

/** One movie or show in the folder, with its files. */
@Serializable
data class FolderTitle(val ref: TitleRef, val items: List<Item>) {
    @Serializable
    data class Item(val file: FolderFile, val season: Int? = null, val episode: Int? = null)

    val addedAt: Long get() = items.maxOfOrNull { it.file.modified } ?: 0
}

@Serializable
data class FolderState(
    val address: FolderAddress? = null,
    val titles: List<FolderTitle> = emptyList(),
    /** The catalog's answer per name, so a title is looked up once. */
    val matches: Map<String, TitleRef> = emptyMap(),
)

/** What the last look in the folder came to. */
sealed interface FolderStatus {
    data object Idle : FolderStatus
    data object Loading : FolderStatus
    data class Failed(val message: String) : FolderStatus
}

/** What the player needs to play a file from the folder. */
class FolderPlay(val file: FolderFile, val url: String, val headers: Map<String, String>, val subtitles: List<Pair<FolderSubtitle, String>>) {
    /** The file in the shape the player takes a source in. */
    val source get() = StreamCandidate("folder:${file.id}", filename = file.name, name = file.name, size = file.size)
}

/**
 * The paired folder server and its titles, kept on the device so Home draws at
 * once. Names are looked up in the catalog; a file that can't be matched for
 * certain keeps its own name rather than a guessed title.
 */
class FolderLibrary(
    dir: File?,
    private val token: () -> String?,
    private val saveToken: (String?) -> Unit,
    /** Finds a paired server again when its address changed. */
    private val locate: suspend (id: String) -> Pair<String, Int>? = { null },
) {
    private val file = dir?.let { File(it, "folder.json") }
    private val _state = MutableStateFlow(load())
    val state: StateFlow<FolderState> = _state.asStateFlow()
    private val _status = MutableStateFlow<FolderStatus>(FolderStatus.Idle)
    val status: StateFlow<FolderStatus> = _status.asStateFlow()
    private val refreshing = Mutex()
    private var readAt = 0L

    /** Names the catalog doesn't have: not asked for again until the app restarts. */
    private val missed = ConcurrentHashMap.newKeySet<String>()

    private fun load(): FolderState =
        file?.takeIf { it.exists() }?.let { f -> runCatching { json.decodeFromString(FolderState.serializer(), f.readText()) }.getOrNull() } ?: FolderState()

    @Synchronized
    private fun update(change: (FolderState) -> FolderState) {
        val next = _state.updateAndGet(change)
        val file = file ?: return
        // Written beside it, then moved over it, so a stop midway leaves the old one.
        runCatching {
            val fresh = File(file.path + ".new")
            fresh.writeText(json.encodeToString(FolderState.serializer(), next))
            if (!fresh.renameTo(file)) fresh.delete()
        }
    }

    val connected: Boolean get() = state.value.address != null && !token().isNullOrBlank()

    suspend fun pair(host: String, port: Int, code: String) {
        val (address, token) = FolderServer.pair(host, port, code)
        saveToken(token)
        _status.value = FolderStatus.Idle
        update { s -> if (s.address?.id == address.id) s.copy(address = address) else FolderState(address, matches = s.matches) }
    }

    fun disconnect() {
        saveToken(null)
        update { FolderState() }
        _status.value = FolderStatus.Idle
    }

    /** Asks again for names nobody knew, as after another catalog was added. */
    fun retryMissed() = missed.clear()

    /** Reads the folder again and matches what is new with [match]; at most every half minute unless [now]. */
    suspend fun refresh(now: Boolean = false, match: suspend (FolderName) -> TitleRef?) {
        if (!connected || !refreshing.tryLock()) return
        try {
            if (!now && System.nanoTime() - readAt < HALF_MINUTE_NS && readAt != 0L) return
            _status.value = FolderStatus.Loading
            _status.value = try {
                read(match)
                readAt = System.nanoTime()
                FolderStatus.Idle
            } catch (e: CancellationException) {
                _status.value = FolderStatus.Idle
                throw e
            } catch (e: ProviderException.CredentialRejected) {
                FolderStatus.Failed("This device needs pairing again. Disconnect, then connect with the new code.")
            } catch (e: Exception) {
                val name = state.value.address?.name ?: "your computer"
                FolderStatus.Failed("Can't reach $name. Check that the folder server is running there and both are on the same network.")
            }
            // Disconnected while it loaded: nothing to say about a folder that isn't there.
            if (!connected) _status.value = FolderStatus.Idle
        } finally {
            refreshing.unlock()
        }
    }

    private suspend fun read(match: suspend (FolderName) -> TitleRef?) {
        var at = state.value.address ?: return
        val token = token() ?: return
        val files = try {
            FolderServer.files(at, token)
        } catch (e: ProviderException.Network) {
            // The router may have given the computer a new address.
            val (host, port) = locate(at.id) ?: throw e
            at = at.copy(host = host, port = port)
            FolderServer.files(at, token)
        }
        val parsed = files.map { it to FolderName.parse(it.path) }
        val known = state.value.matches

        // What is known shows at once; the rest takes its poster as the catalog answers.
        fun show(matches: Map<String, TitleRef>) {
            val titles = group(parsed, matches)
            update { s ->
                // Disconnected, or paired with another computer, while this was loading.
                if (s.address?.id != at.id) s else s.copy(address = at, matches = s.matches + matches, titles = titles)
            }
        }
        show(known)
        val wanted = parsed.map { it.second }.associateBy(::matchKey).filterKeys { it !in known && it !in missed }
        if (wanted.isEmpty()) return
        val few = Semaphore(4)
        val found = coroutineScope {
            wanted.map { (key, name) -> async { few.withPermit { key to find(key, name, match) } } }.awaitAll()
        }
        show(known + found.mapNotNull { (key, ref) -> ref?.let { key to it } })
    }

    private suspend fun find(key: String, name: FolderName, match: suspend (FolderName) -> TitleRef?): TitleRef? {
        name.imdbId?.let { id ->
            return TitleRef(id, name.kind, name.title, "https://images.metahub.space/poster/medium/$id/img", name.year?.toString())
        }
        return try {
            match(name).also { if (it == null) missed.add(key) }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            null // Offline or an error: asked again next time.
        }
    }

    fun title(id: String): FolderTitle? = state.value.titles.firstOrNull { it.ref.id == id }

    fun titles(kind: Kind? = null): List<TitleRef> = state.value.titles.map { it.ref }.filter { kind == null || it.kind == kind }

    /** Submit a TMDB title/episode to the paired server's background request worker. */
    suspend fun request(ref: TitleRef, season: Int? = null, episode: Int? = null): FolderServer.RequestItem {
        val at = state.value.address ?: throw PlaybackException("Connect to a folder server first.")
        val secret = token() ?: throw ProviderException.CredentialRejected(FolderServer.SERVICE)
        return FolderServer.request(at, secret, ref, season, episode)
    }

    /** Current shared queue, including requests submitted by other devices. */
    suspend fun requests(): List<FolderServer.RequestItem> {
        val at = state.value.address ?: return emptyList()
        val secret = token() ?: return emptyList()
        return FolderServer.requests(at, secret)
    }

    /** The file for a movie or episode: the largest, when there are several. */
    fun file(target: PlayTarget): FolderFile? =
        title(target.title.id)?.items?.firstOrNull { it.season == target.season && it.episode == target.episode }?.file

    /** [target] from the folder, or null when it isn't there. */
    fun play(target: PlayTarget): FolderPlay? {
        val file = file(target) ?: return null
        val at = state.value.address ?: return null
        val token = token() ?: return null
        val url = FolderServer.link(at, file.id, file.name.substringAfterLast('.', "")) ?: return null
        return FolderPlay(file, url, FolderServer.headers(token), file.subtitles.mapNotNull { s -> FolderServer.link(at, s.id, s.ext)?.let { s to it } })
    }

    /** The page of a title from its files alone. */
    fun detail(ref: TitleRef): TitleDetail? {
        val t = title(ref.id) ?: return null
        val episodes = t.items.mapNotNull { i ->
            if (i.season == null || i.episode == null) null else EpisodeInfo(i.season, i.episode, "Episode ${i.episode}")
        }.distinctBy { it.season to it.episode }
        return TitleDetail(t.ref, episodes = episodes, sources = listOf("your folder"))
    }

    /** [detail] with only the episodes that are in the folder, adding any the catalog lacks. */
    fun narrowed(detail: TitleDetail): TitleDetail {
        val own = detail(detail.ref)?.episodes.orEmpty()
        if (detail.ref.kind != Kind.Series || own.isEmpty()) return detail
        return detail.copy(episodes = own.map { mine -> detail.episodes.firstOrNull { it.season == mine.season && it.episode == mine.episode } ?: mine })
    }

    companion object {
        private const val HALF_MINUTE_NS = 30_000_000_000L
        private const val ID_PREFIX = "folder-"

        /** True for a title the catalog doesn't know. */
        fun isUnmatched(ref: TitleRef): Boolean = ref.id.startsWith(ID_PREFIX)

        internal fun matchKey(n: FolderName): String = n.imdbId ?: "${n.kind}|${FolderName.key(n.title)}|${n.year ?: ""}"

        /** A title only this folder knows. Its ID comes from its name, so progress survives a moved file. */
        private fun unmatched(n: FolderName) = TitleRef(
            ID_PREFIX + matchKey(n).encodeToByteArray().joinToString("") { "%02x".format(it) },
            n.kind, n.title, year = n.year?.toString(),
        )

        /** Files under their titles: newest first, episodes in order. */
        internal fun group(files: List<Pair<FolderFile, FolderName>>, matches: Map<String, TitleRef>): List<FolderTitle> =
            files.groupBy({ (_, name) -> matches[matchKey(name)] ?: unmatched(name) }) { (file, name) -> FolderTitle.Item(file, name.season, name.episode) }
                // Two names can lead to one title, in refs that differ a little.
                .entries.groupBy { it.key.id }.values.map { same ->
                    FolderTitle(
                        same.first().key,
                        same.flatMap { it.value }.sortedWith(compareBy({ it.season ?: 0 }, { it.episode ?: 0 }, { -it.file.size }, { it.file.path })),
                    )
                }.sortedWith(compareByDescending<FolderTitle> { it.addedAt }.thenBy { it.ref.name })
    }
}

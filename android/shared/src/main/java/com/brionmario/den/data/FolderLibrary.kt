package com.brionmario.den.data

import com.brionmario.den.model.EpisodeInfo
import com.brionmario.den.model.FolderName
import com.brionmario.den.model.Kind
import com.brionmario.den.model.PlayTarget
import com.brionmario.den.model.StreamCandidate
import com.brionmario.den.model.TitleDetail
import com.brionmario.den.model.TitleRef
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
    /** What the computer said last; nothing until it answers. */
    val settings: ServerSettings = ServerSettings(),
    /** Asked for from this device and not in the folder yet. */
    val requested: List<TitleRef> = emptyList(),
    /** Asked for and in the folder now; nobody has been told yet. */
    val arrived: List<TitleRef> = emptyList(),
)

/** What a small popup says after a title was asked for, or has arrived. */
data class FolderNotice(
    val title: String,
    val message: String,
    /** Set when there is something new to watch. */
    val ready: TitleRef? = null,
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
    /** This device and app, as the admin page lists them. */
    private val device: String = "",
    private val app: String = "",
    /** The computer's settings, each time they are read. */
    private val onSettings: (ServerSettings) -> Unit = {},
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

    /** The way to [service] through the computer, or null when it has no key for it. */
    fun via(service: String): Via? {
        val s = state.value
        val has = when (service) {
            TMDB -> s.settings.keys.tmdb
            OPEN_SUBTITLES -> s.settings.keys.opensubtitles
            else -> s.settings.keys.debrid == service
        }
        val at = s.address?.takeIf { has } ?: return null
        return token()?.takeIf { it.isNotBlank() }?.let { FolderServer.via(at, it, service) }
    }

    /** The debrid account the computer holds, if any: what isn't in the folder plays through it. */
    val debrid: DebridService? get() = if (connected) state.value.settings.service else null

    suspend fun pair(host: String, port: Int, code: String) {
        val (address, token) = FolderServer.pair(host, port, code, device, app)
        saveToken(token)
        _status.value = FolderStatus.Idle
        update { s -> if (s.address?.id == address.id) s.copy(address = address) else FolderState(address, matches = s.matches) }
    }

    fun disconnect() {
        saveToken(null)
        update { FolderState() }
        onSettings(ServerSettings())
        _status.value = FolderStatus.Idle
    }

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
        // Before any name is looked up: a key on the computer makes better matches.
        (FolderServer.settings(at, token) ?: ServerSettings()).let { settings ->
            // Another catalog may know the names that the last one didn't.
            if (settings.keys.tmdb && !state.value.settings.keys.tmdb) missed.clear()
            update { s -> if (s.address?.id != at.id) s else s.copy(address = at, settings = settings) }
            if (connected) onSettings(settings)
        }
        val parsed = files.map { f -> f to named(f) }
        // A title chosen on the computer goes by its own name, whatever the file is called.
        val known = state.value.matches + parsed.filter { (f, _) -> f.matchName != null }.associate { (_, n) -> matchKey(n) to byId(n, n.imdbId!!) }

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
        if (wanted.isEmpty()) return welcome(at, token)
        val few = Semaphore(4)
        val found = coroutineScope {
            wanted.map { (key, name) -> async { few.withPermit { key to find(key, name, match) } } }.awaitAll()
        }
        show(known + found.mapNotNull { (key, ref) -> ref?.let { key to it } })
        welcome(at, token)
    }

    private val _notice = MutableStateFlow<FolderNotice?>(null)
    val notice: StateFlow<FolderNotice?> = _notice.asStateFlow()

    fun closeNotice() { _notice.value = null }

    /** Nothing else could play what isn't in the folder, so it can only be asked for. */
    val asksInstead: Boolean get() = connected && debrid == null

    private val asking = Mutex()

    /** Puts a title on the computer's request list; [notice] says how it went. */
    suspend fun request(ref: TitleRef) {
        val at = state.value.address ?: return
        val token = token() ?: return
        if (!asking.tryLock()) return
        try {
            val name = ref.year?.let { "${ref.name} (${it.take(4)})" } ?: ref.name
            _notice.value = FolderNotice(
                "This isn't in your folder yet",
                try {
                    val added = FolderServer.request(at, token, ref)
                    update { s -> if (s.address?.id != at.id || s.requested.any { it.id == ref.id }) s else s.copy(requested = s.requested + ref) }
                    if (added) "We've added $name to the request list on ${at.name}." else "$name is already on the request list on ${at.name}."
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    "$name couldn't be added to the request list. ${e.message.orEmpty()}".trim()
                },
            )
        } finally {
            asking.unlock()
        }
    }

    /** Says so when something asked for has arrived, and takes it off the computer's list. */
    private suspend fun welcome(at: FolderAddress, token: String) {
        val now = state.value
        if (now.address?.id != at.id) return
        val here = now.requested.mapNotNull { wanted -> now.titles.firstOrNull { same(it.ref, wanted) }?.let { wanted.id to it.ref } }
        if (here.isNotEmpty()) {
            val ids = here.map { it.first }
            update { s -> if (s.address?.id != at.id) s else s.copy(requested = s.requested.filter { it.id !in ids }, arrived = s.arrived + here.map { it.second }) }
            try { FolderServer.ready(at, token, ids) } catch (e: CancellationException) { throw e } catch (e: Exception) { /* The admin page clears it too. */ }
        }
        val new = state.value.arrived.ifEmpty { return }
        _notice.value = FolderNotice(
            "Ready to watch",
            if (new.size == 1) "${new[0].name} is in your folder now." else "${new.joinToString { it.name }} are in your folder now.",
            ready = new[0],
        )
        update { it.copy(arrived = emptyList()) }
    }

    /** True when a search result is in the folder already. */
    fun has(ref: TitleRef): Boolean = state.value.titles.any { same(it.ref, ref) }

    private suspend fun find(key: String, name: FolderName, match: suspend (FolderName) -> TitleRef?): TitleRef? {
        name.imdbId?.let { return byId(name, it) }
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
        const val TMDB = "tmdb"
        const val OPEN_SUBTITLES = "opensubtitles"
        private const val ID_PREFIX = "folder-"

        /** One title, though the catalogs gave it two IDs. */
        internal fun same(a: TitleRef, b: TitleRef): Boolean =
            a.id == b.id || (a.kind == b.kind && FolderName.key(a.name) == FolderName.key(b.name) && a.year != null && a.year.take(4) == b.year?.take(4))

        /** True for a title the catalog doesn't know. */
        fun isUnmatched(ref: TitleRef): Boolean = ref.id.startsWith(ID_PREFIX)

        /** What a file is: the title chosen on the computer, else what its name says. */
        private fun named(f: FolderFile): FolderName {
            val name = FolderName.parse(f.path)
            return when {
                f.match == null -> name
                f.matchName == null -> name.copy(imdbId = f.match)
                else -> name.copy(imdbId = f.match, title = f.matchName, year = f.matchYear)
            }
        }

        private fun byId(n: FolderName, id: String) =
            TitleRef(id, n.kind, n.title, "https://images.metahub.space/poster/medium/$id/img", n.year?.toString())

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

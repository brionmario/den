package com.brionmario.den.data

import com.brionmario.den.model.EpisodeInfo
import com.brionmario.den.model.FolderName
import com.brionmario.den.model.Kind
import com.brionmario.den.model.PlayTarget
import com.brionmario.den.model.Release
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
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.Semaphore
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
    /** The profile the titles were read for: another may not see all of them. Null in a file from an earlier version. */
    val viewer: String? = null,
    /** Asked for before each profile kept its own [RequestList], as is [arrived]. */
    val requested: List<TitleRef> = emptyList(),
    val arrived: List<TitleRef> = emptyList(),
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

    /** Who is watching, and what their private account's password opened. */
    private data class Watching(
        val viewer: String = "",
        val token: String? = null,
        val downloads: Boolean = true,
        val adult: Boolean = false,
        /** Goes up with each change, so an answer meant for whoever watched before is dropped. */
        val turn: Int = 0,
        /** What each profile sees without a password, to change between them at once. */
        val closed: Map<String, List<FolderTitle>> = emptyMap(),
        /** The names known before the account was opened: those found since are forgotten with it, and never saved. */
        val matches: Map<String, TitleRef>? = null,
    ) {
        /** Opens the library too, unless its downloads stay hidden. */
        val pass: String? get() = if (downloads) token else null
    }

    /** Read and changed while holding this, as [_state] is. */
    private var watching = Watching(closed = _state.value.let { s -> s.viewer?.let { mapOf(it to s.titles) }.orEmpty() })

    /** What the computer said to an open private account. [open]: false when its time is up, or its password was changed. */
    data class Seen(val open: Boolean, val adult: Boolean)

    /**
     * Another profile watches, or their private account was opened or closed. What they may not see goes at once.
     * [again]: what they may see changed on the computer. True when the folder has to be read again.
     */
    @Synchronized
    fun watch(viewer: String, token: String? = null, downloads: Boolean = true, again: Boolean = false): Boolean {
        val before = watching
        val same = before.viewer == viewer
        var next = before.copy(viewer = viewer, token = token, downloads = downloads)
        if (same && before.pass == next.pass && !again) {
            // Only what the account may ask of TMDB can have changed.
            watching = if (before.token != token) next.copy(adult = false) else next
            return before.token != token
        }
        next = next.copy(adult = same && before.token == token && before.adult, turn = next.turn + 1, closed = if (again) next.closed - viewer else next.closed)
        val opening = next.pass != null
        // The names an open account found go when it is closed, and when another one is opened.
        val forget = if (before.pass != null && !(same && opening)) next.matches else null
        if (forget != null) next = next.copy(matches = null)
        if (opening && next.matches == null) next = next.copy(matches = forget ?: _state.value.matches)
        watching = next
        // The profile the app starts with keeps the list it saved, also one saved before profiles mattered.
        val kept = _state.value.viewer
        val first = before.viewer.isEmpty() && !again && (kept == null || kept == viewer)
        if (!first && !(same && opening)) update { s -> s.copy(titles = next.closed[viewer].orEmpty(), viewer = viewer, matches = forget ?: s.matches) }
        return true
    }

    @Synchronized
    private fun update(change: (FolderState) -> FolderState) {
        // The folder is read every few seconds while something is on its way: the same list redraws and writes nothing.
        val old = _state.value
        val next = change(old)
        if (next == old) return
        _state.value = next
        val file = file ?: return
        // What a password opened is never written down.
        val now = watching
        val disk = if (now.pass == null) next else next.copy(titles = now.closed[now.viewer].orEmpty(), matches = now.matches.orEmpty())
        replace(file, json.encodeToString(FolderState.serializer(), disk))
    }

    @Synchronized
    private fun forget() {
        watching = watching.let { it.copy(turn = it.turn + 1, closed = emptyMap(), matches = it.matches?.let { emptyMap() }) }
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

    /** The way to TMDB for an open private account that may have its adult titles. */
    fun openTmdb(): Via? {
        val open = synchronized(this) { watching.takeIf { it.adult }?.token } ?: return null
        return via(TMDB)?.let { Via(it.base, it.token, open) }
    }

    /** The debrid account the computer holds, if any: what isn't in the folder plays through it. */
    val debrid: DebridService? get() = if (connected) state.value.settings.service else null

    suspend fun pair(host: String, port: Int, code: String) {
        val (address, token) = FolderServer.pair(host, port, code, device, app)
        saveToken(token)
        _status.value = FolderStatus.Idle
        if (state.value.address?.id != address.id) forget()
        update { s -> if (s.address?.id == address.id) s.copy(address = address) else FolderState(address, matches = s.matches) }
    }

    fun disconnect() {
        saveToken(null)
        forget()
        update { FolderState() }
        onSettings(ServerSettings())
        _status.value = FolderStatus.Idle
    }

    /**
     * Reads the folder again and matches what is new with [match]; at most every half minute unless [now].
     * [quiet]: without saying so on the page. Gives what an open private account was told, if one asked.
     */
    suspend fun refresh(now: Boolean = false, quiet: Boolean = false, match: suspend (FolderName) -> TitleRef?): Seen? {
        if (!connected) return null
        // Someone else may be watching than when the read under way began, so one asked for now waits its turn.
        if (now) refreshing.lock() else if (!refreshing.tryLock()) return null
        var seen: Seen? = null
        try {
            if (!now && System.nanoTime() - readAt < HALF_MINUTE_NS && readAt != 0L) return null
            if (!quiet) _status.value = FolderStatus.Loading
            val came = try {
                seen = read(match)
                readAt = System.nanoTime()
                FolderStatus.Idle
            } catch (e: CancellationException) {
                if (!quiet) _status.value = FolderStatus.Idle
                throw e
            } catch (e: ProviderException.CredentialRejected) {
                FolderStatus.Failed("This device needs pairing again. Disconnect, then connect with the new code.")
            } catch (e: Exception) {
                val name = state.value.address?.name ?: "your computer"
                FolderStatus.Failed("Can't reach $name. Check that the folder server is running there and both are on the same network.")
            }
            if (!quiet || came == FolderStatus.Idle) _status.value = came
            // Disconnected while it loaded: nothing to say about a folder that isn't there.
            if (!connected) _status.value = FolderStatus.Idle
        } finally {
            refreshing.unlock()
        }
        return seen
    }

    private suspend fun read(match: suspend (FolderName) -> TitleRef?): Seen? {
        var at = state.value.address ?: return null
        val token = token() ?: return null
        val now = synchronized(this) { watching }
        val answer = try {
            FolderServer.files(at, token, now.viewer, now.pass)
        } catch (e: ProviderException.Network) {
            // The router may have given the computer a new address.
            val (host, port) = locate(at.id) ?: throw e
            at = at.copy(host = host, port = port)
            FolderServer.files(at, token, now.viewer, now.pass)
        }
        // Before any name is looked up: a key on the computer makes better matches.
        val said = FolderServer.settings(at, token, now.token) ?: ServerSettings()
        val adult = said.adult == true
        val settings = said.copy(adult = null)
        synchronized(this) {
            // Someone else watches by now: this answer isn't for them.
            if (watching.turn != now.turn || watching.token != now.token) return null
            watching = watching.copy(adult = adult)
        }
        val seen = if (now.token == null) null else Seen(open = now.pass == null || answer.open, adult = adult)
        // Another catalog may know the names that the last one didn't.
        if (settings.keys.tmdb && !state.value.settings.keys.tmdb) missed.clear()
        update { s -> if (s.address?.id != at.id) s else s.copy(address = at, settings = settings) }
        if (connected) onSettings(settings)
        val parsed = answer.items.map { f -> f to named(f) }
        // A title chosen on the computer goes by its own name, whatever the file is called.
        val known = state.value.matches + parsed.filter { (f, _) -> f.matchName != null }.associate { (_, n) -> matchKey(n) to byId(n, n.imdbId!!) }

        // What is known shows at once; the rest takes its poster as the catalog answers.
        fun show(matches: Map<String, TitleRef>) {
            val titles = group(parsed, matches)
            synchronized(this) {
                if (watching.turn != now.turn) return
                if (now.pass == null) watching = watching.copy(closed = watching.closed + (now.viewer to titles))
                update { s ->
                    // Disconnected, or paired with another computer, while this was loading.
                    if (s.address?.id != at.id) s else s.copy(address = at, viewer = now.viewer, matches = s.matches + matches, titles = titles)
                }
            }
        }
        show(known)
        val wanted = parsed.map { it.second }.associateBy(::matchKey).filterKeys { it !in known && it !in missed }
        if (wanted.isEmpty()) return seen
        val few = Semaphore(4)
        val found = coroutineScope {
            wanted.map { (key, name) -> async { few.withPermit { key to find(key, name, match) } } }.awaitAll()
        }
        show(known + found.mapNotNull { (key, ref) -> ref?.let { key to it } })
        return seen
    }

    /** Nothing else could play what isn't in the folder, so it can only be asked for. */
    val asksInstead: Boolean get() = connected && debrid == null

    /** What an earlier version kept as asked for; it goes to the first profile's [RequestList], once. */
    fun takeEarlierRequests(): List<TitleRef> {
        val all = state.value.let { it.requested + it.arrived }
        if (all.isNotEmpty()) update { it.copy(requested = emptyList(), arrived = emptyList()) }
        return all
    }

    private fun pass(): Pair<FolderAddress, String> =
        (state.value.address ?: throw ProviderException.Network()) to (token() ?: throw ProviderException.Network())

    /** Asks for a title that isn't in the folder: it goes on the computer's list. */
    suspend fun request(ref: TitleRef, profile: String = "", part: Part = Part()): RequestAnswer {
        val (at, token) = pass()
        val now = synchronized(this) { watching }
        return FolderServer.request(at, token, ref, profile, now.viewer, now.pass, part)
    }

    /** These are here now, so [profile] waits for them no more. */
    suspend fun ready(ids: List<String>, profile: String) = pass().let { (at, token) -> FolderServer.ready(at, token, ids, profile, who().viewer) }

    private fun who() = synchronized(this) { watching }

    /** The computer's request list, or null when nothing works through it. */
    suspend fun queue(): List<QueuedRequest>? = pass().let { (at, token) -> who().let { FolderServer.queue(at, token, it.viewer, it.pass) } }

    /** Says which of several to get for a title. */
    suspend fun choose(id: String, key: String) = pass().let { (at, token) -> who().let { FolderServer.choose(at, token, id, key, it.viewer, it.pass) } }

    /** What became of this device's own profiles: which of the computer's each one is, and those with no place to go there. */
    class Met(val ids: Map<String, String>, val aside: Set<String>, val everyone: Everyone)

    /**
     * This device's own profiles become the computer's, each with what it kept, which goes there with it. Nothing on this
     * device has moved yet. [store] gives what a profile keeps here.
     */
    suspend fun join(profiles: List<Profile>, locked: Set<String>, store: (String) -> KeptStore): Met {
        val (at, token) = pass()
        val joined = FolderServer.join(at, token, profiles, locked)
        // First, as until then an ID can still mean the one this device had by it. Asking to join again gives the same.
        val everyone = FolderServer.moved(at, token)
        // What was hidden here isn't sent to where nothing hides it.
        val aside = profiles.map { it.id }.filterTo(HashSet()) { it in locked && it in joined.ids && joined.accounts[it]?.private != true }
        for (p in profiles) {
            val id = joined.ids[p.id]?.takeIf { p.id !in aside } ?: continue
            val its = store(p.id)
            its.belong(at.id)
            while (share(its, id, pass = null).second) { /* There was more to send. */ }
        }
        return Met(joined.ids, aside, everyone)
    }

    /** What a profile keeps, to the computer and back. Gives the profiles there are, and whether there is more to send. */
    suspend fun share(store: KeptStore, viewer: String, pass: String?): Pair<Everyone, Boolean> {
        val (at, token) = pass()
        return store.exchange { cursor, records -> FolderServer.sync(at, token, viewer, pass, cursor, records) }
    }

    /** Tells the computer of a profile that was added, changed or removed here. Null when it won't have it. */
    suspend fun send(one: ProfilesData.Unsent): Everyone? = pass().let { (at, token) -> FolderServer.send(at, token, one) }

    /** Opens [viewer]'s private account. Gives what goes with each call until it is closed. */
    suspend fun open(viewer: String, password: String): String = pass().let { (at, token) -> FolderServer.open(at, token, viewer, password) }

    suspend fun close(viewer: String, open: String) = pass().let { (at, token) -> FolderServer.close(at, token, viewer, open) }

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

    /** [detail] with the folder's episodes and every other one that is out, which can be asked for. */
    fun withMissing(detail: TitleDetail, today: String = Release.today()): TitleDetail {
        if (title(detail.ref.id) == null) return detail
        val d = narrowed(detail)
        if (detail.ref.imdbId == null || detail.ref.kind != Kind.Series) return d
        val here = d.episodes.map { it.season to it.episode }.toSet()
        return d.copy(episodes = d.episodes + detail.episodes.filter { e -> (e.season to e.episode) !in here && (Release.date(e.released)?.let { it <= today } ?: true) })
    }

    companion object {
        private const val HALF_MINUTE_NS = 30_000_000_000L
        const val TMDB = "tmdb"
        const val OPEN_SUBTITLES = "opensubtitles"
        internal const val ID_PREFIX = "folder-"

        /** One title, though the catalogs gave it two IDs. */
        fun same(a: TitleRef, b: TitleRef): Boolean =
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

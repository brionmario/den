package com.brionmario.den.data

import com.brionmario.den.model.Kind
import com.brionmario.den.model.TitleRef
import kotlinx.serialization.Serializable
import java.io.File

// What a profile keeps, and how it stays the same on every device: records with a time each, of which the newest wins.
// server/den_kept.py stores them. web/lib/kept.ts and Kept.swift make the same records: change the three together.

/** A title as every app writes it. */
@Serializable
internal data class SharedTitle(
    val id: String,
    val kind: String,
    val name: String,
    val year: String? = null,
    val poster: String? = null,
    val released: String? = null,
    val adult: Boolean? = null,
    /** Only the browser has it: the title came from TMDB, so it shows only while the account that found it is open. */
    val tmdb: Int? = null,
) {
    constructor(t: TitleRef) : this(shared(t.id), if (t.kind == Kind.Movie) "movie" else "series", t.name, t.year, t.poster, t.released, t.adult)

    val ref: TitleRef? get() = when (kind) { "movie" -> Kind.Movie; "series" -> Kind.Series; else -> null }?.let {
        TitleRef(own(id), it, name, poster, year, released, adult = true.takeIf { adult == true || tmdb != null })
    }

    companion object {
        private const val PREFIX = "folder|"

        /** A title only the folder knows goes by its name. Each app has its own ID for one, with an episode after it in a place. */
        fun shared(id: String): String {
            if (!id.startsWith(FolderLibrary.ID_PREFIX)) return id
            val rest = id.removePrefix(FolderLibrary.ID_PREFIX)
            val hex = rest.substringBefore(':')
            val bytes = hex.chunked(2).map { (it.toIntOrNull(16) ?: return id).toByte() }.toByteArray()
            return PREFIX + bytes.decodeToString().replaceFirstChar { it.lowercaseChar() } + rest.removePrefix(hex)
        }

        fun own(id: String): String {
            if (!id.startsWith(PREFIX)) return id
            val rest = id.removePrefix(PREFIX)
            val name = rest.substringBefore(':')
            return FolderLibrary.ID_PREFIX + name.replaceFirstChar { it.uppercaseChar() }.encodeToByteArray().joinToString("") { "%02x".format(it) } + rest.removePrefix(name)
        }
    }
}

/** What a record holds: only the parts its kind has. */
@Serializable
internal data class SharedValue(
    val title: SharedTitle? = null,
    val season: Int? = null,
    val episode: Int? = null,
    val ms: Long? = null,
    val of: Long? = null,
    val done: Boolean? = null,
    val at: Long? = null,
    val seen: Boolean? = null,
    val `as`: String? = null,
    val list: List<String>? = null,
    /** How many episodes the folder had when it was asked for. */
    val had: Int? = null,
) {
    /** Short, so what was sent isn't kept twice. */
    val mark: String get() {
        var hash = -0x340d631b7bdddcdbL
        for (b in json.encodeToString(serializer(), this).encodeToByteArray()) hash = (hash xor (b.toLong() and 0xFF)) * 0x100000001b3L
        return hash.toULong().toString(36)
    }
}

/** A null [value] is one that was taken away. */
@Serializable
internal data class SharedRecord(val key: String, val at: Long, val value: SharedValue? = null) {
    val kind: String get() = key.substringBefore(':')
    /** This app's own ID, or progress key. */
    val id: String get() = SharedTitle.own(key.substringAfter(':', ""))
}

/** All that one profile keeps. */
internal data class Kept(
    val library: LibraryData = LibraryData(historyStarted = true),
    val searches: List<String> = emptyList(),
    val asked: List<RequestList.Asked> = emptyList(),
    val news: List<RequestList.News> = emptyList(),
) {
    class Entry(val value: SharedValue, val at: Long? = null)

    private val known: List<TitleRef> get() = library.history.map { it.title } + library.recent + library.titles.map { it.title }

    fun records(): Map<String, Entry> = buildMap {
        val titles = known.asReversed().associateBy { it.id }
        library.titles.forEach { put("list:" + SharedTitle.shared(it.title.id), Entry(SharedValue(SharedTitle(it.title)), it.addedAt)) }
        library.progress.forEach { (key, p) ->
            val k = parseProgressKey(key)
            put("place:" + SharedTitle.shared(key), Entry(SharedValue(titles[k.id]?.let(::SharedTitle), k.season, k.episode, ms = p.positionMs, of = p.durationMs, done = p.watched), p.updatedAt))
        }
        library.history.forEach {
            put("seen:" + SharedTitle.shared(progressKey(it.title.id, it.season, it.episode)), Entry(SharedValue(SharedTitle(it.title), it.season, it.episode, at = it.at), it.at))
        }
        library.hiddenFromContinue.forEach { put("hidden:" + SharedTitle.shared(it), Entry(SharedValue())) }
        asked.forEach { put("asked:" + SharedTitle.shared(it.key), Entry(SharedValue(SharedTitle(it.ref), it.season, it.episode, `as` = it.by, had = it.had))) }
        news.forEach { put("news:" + SharedTitle.shared(it.key), Entry(SharedValue(SharedTitle(it.ref), it.season, it.episode, at = it.at, seen = it.seen), it.at)) }
        if (searches.isNotEmpty()) put("searches", Entry(SharedValue(list = searches)))
    }

    fun with(r: SharedRecord, joining: Boolean): Kept {
        val id = r.id
        val title = r.value?.title?.ref
        return when (r.kind) {
            "list" -> copy(library = library.copy(titles = (library.titles.filter { it.title.id != id } + listOfNotNull(title?.let { SavedTitle(it, r.at) })).sortedByDescending { it.addedAt }))
            "place" -> {
                val ms = r.value?.ms ?: return copy(library = library.copy(progress = library.progress - id))
                copy(library = library.copy(
                    progress = library.progress + (id to Progress(ms.coerceAtLeast(0), r.value.of, r.value.done == true, r.at)),
                    // So Continue watching has its name, before it has run long enough for the history.
                    recent = if (title != null && known.none { it.id == title.id }) library.recent + title else library.recent,
                ))
            }
            "seen" -> {
                val k = parseProgressKey(id)
                val rest = library.history.filterNot { it.title.id == k.id && it.season == k.season && it.episode == k.episode }
                copy(library = library.copy(history = (rest + listOfNotNull(title?.let { HistoryEntry(it, k.season, k.episode, r.at) })).sortedByDescending { it.at }.take(HISTORY_MAX)))
            }
            "hidden" -> copy(library = library.copy(hiddenFromContinue = if (r.value == null) library.hiddenFromContinue - id else library.hiddenFromContinue + id))
            "searches" -> r.value?.list.orEmpty().let { copy(searches = (if (joining) (searches + it).distinct() else it).take(RecentSearches.MAX)) }
            "asked" -> copy(asked = asked.filter { it.key != id } + listOfNotNull(title?.let { RequestList.Asked(it, r.value.`as`.orEmpty(), r.value.season, r.value.episode, r.value.had) }))
            "news" -> copy(news = (news.filter { it.key != id } + listOfNotNull(title?.let { RequestList.News(it, r.value.at ?: r.at, r.value.seen == true, r.value.season, r.value.episode) })).sortedByDescending { it.at }.take(RequestList.MOST))
            else -> this
        }
    }
}

/** What this device knows the computer has of one profile, and how far it has read. */
@Serializable
internal data class KeptState(val computer: String? = null, val cursor: String = "", val sent: Map<String, Sent> = emptyMap()) {
    /** A null [mark] is for one taken away. */
    @Serializable
    data class Sent(val at: Long, val mark: String? = null)

    /** What the computer hasn't heard of yet. */
    fun changes(kept: Kept, now: Long): List<SharedRecord> = buildList {
        val all = kept.records()
        for ((key, entry) in all) {
            val last = sent[key]
            // These say when they happened, so a record is new only when that is later.
            val timed = key.startsWith("place:") || key.startsWith("seen:")
            when {
                // Searches here from before join the others, in [follow].
                last == null -> add(SharedRecord(key, if (key == "searches") 1 else entry.at ?: now, entry.value))
                timed && (entry.at ?: 0) <= last.at -> {}
                entry.value.mark == last.mark -> {}
                else -> add(SharedRecord(key, if (timed) entry.at ?: now else maxOf(now, last.at + 1), entry.value))
            }
        }
        for ((key, last) in sent) {
            if (last.mark == null || key in all || key.startsWith("place:")) continue
            // The oldest leave a full history by themselves. Only one that was cleared goes everywhere.
            if (key.startsWith("seen:") && kept.library.history.size >= HISTORY_MAX) continue
            add(SharedRecord(key, maxOf(now, last.at + 1)))
        }
    }

    /** After the computer took [pushed] and answered with [given]. Something changed here meanwhile stays, and goes next. */
    fun follow(kept: Kept, pushed: List<SharedRecord>, given: List<SharedRecord>, cursor: String, now: Long): Pair<Kept, KeptState> {
        val joining = "searches" !in sent
        val told = copy(cursor = cursor, sent = sent + pushed.associate { it.key to Sent(it.at, it.value?.mark) })
        val newer = told.changes(kept, now).associate { it.key to it.at }
        val taken = given.filter { (newer[it.key] ?: 0) <= it.at }
        val next = taken.fold(kept) { k, r -> k.with(r, joining) }
        val all = next.records()
        // What was joined of the searches goes back as something new.
        return next to told.copy(sent = told.sent + taken.associate { r -> r.key to Sent(r.at, (if (r.key == "searches" && joining) r.value else all[r.key]?.value)?.mark) })
    }
}

/** Everyone's profiles as the computer has them, and what each may do. */
@Serializable
data class Everyone(val profiles: List<Profile>, val accounts: Map<String, Account.Rules>)

/** One profile's things on this device, and how they stay the same as the computer's. Call it on the main thread, where the rest of the app changes them. */
class KeptStore(dir: File, val searches: RecentSearches) {
    val library = Library(dir)
    val requests = RequestList(dir)
    val account = Account(dir)
    private val file = File(dir, "sync.json")
    // Without the library's file it says what of, nothing here was taken away: it has to come back.
    private var state = file.takeIf { it.exists() && library.wasRead }?.let { f -> runCatching { json.decodeFromString(KeptState.serializer(), f.readText()) }.getOrNull() } ?: KeptState()

    /** The kept things [waiting] last found the computer to know all of. */
    private var settled: Kept? = null

    private val kept: Kept get() = requests.state.value.let { Kept(library.everything, searches.everything, it.asked, it.news) }

    /** Another computer knows nothing of these yet. */
    fun belong(computer: String) {
        requests.belong(computer)
        if (state.computer != computer) save(KeptState(computer))
    }

    /** Something was changed here that the computer hasn't heard of. */
    val waiting: Boolean get() {
        val now = kept
        if (now == settled) return false
        if (state.changes(now, System.currentTimeMillis()).isNotEmpty()) return true
        settled = now
        return false
    }

    /** One round to the computer and back. Gives the profiles there are, and whether there is more to send. */
    internal suspend fun exchange(ask: suspend (cursor: String, records: List<SharedRecord>) -> FolderServer.Shared): Pair<Everyone, Boolean> {
        val all = state.changes(kept, System.currentTimeMillis())
        val pushed = all.take(MOST_AT_ONCE)
        val answer = ask(state.cursor, pushed)
        // One that was removed gives no cursor, and nothing to follow.
        if (answer.cursor.isEmpty()) return answer.everyone to false
        val (next, then) = state.follow(kept, pushed, answer.records, answer.cursor, System.currentTimeMillis())
        put(next, then)
        return answer.everyone to (all.size > pushed.size)
    }

    private suspend fun put(next: Kept, then: KeptState) {
        val now = kept
        if (next.library != now.library) library.take(next.library)
        if (next.searches != now.searches) searches.take(next.searches)
        if (next.asked != now.asked || next.news != now.news) requests.take(next.asked, next.news)
        state = then
        // Last: a stop before it only sends some of it again, where one the other way round would take things away.
        library.flush()
        save(then)
    }

    /** All that is here, to go to where another profile's things are kept. */
    fun contents(): Contents = Contents(kept, state)

    /** Takes the place of what is here. */
    suspend fun put(contents: Contents) {
        contents.state.computer?.let(requests::belong)
        put(contents.kept, contents.state)
    }

    class Contents internal constructor(internal val kept: Kept, internal val state: KeptState) {
        constructor() : this(Kept(), KeptState())
    }

    private fun save(next: KeptState) {
        state = next
        replace(file, json.encodeToString(KeptState.serializer(), next))
    }

    private companion object {
        const val MOST_AT_ONCE = 500
    }
}

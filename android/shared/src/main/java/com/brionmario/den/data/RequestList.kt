package com.brionmario.den.data

import com.brionmario.den.model.TitleRef
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.Serializable
import kotlinx.serialization.Transient
import java.io.File
import kotlin.math.roundToInt

// Titles asked for that aren't in the folder yet, and the ones that became ready.
// The words and rules are those of `stage` and `DenProvider` in web/lib/den.tsx; RequestList.swift has them too. Change the three together.

/** One of several the computer found for a title, when it can't decide between them. */
@Serializable
data class RequestChoice(
    val key: String,
    val name: String,
    val size: Long? = null,
    /** It isn't the title asked for but another one, saved under its own name: `movie`, `series`, or `title` when the kind isn't known. */
    val other: String? = null,
    /** What sets it apart, written by the computer: "54 seeders · 1080p · HEVC". */
    val about: String? = null,
) {
    /** What kind of other title it is, in words. */
    val otherWords: String? get() = when (other) {
        null -> null
        "movie" -> "Another movie"
        "series" -> "Another show"
        else -> "Another title"
    }

    /** The line under its name, or null when there is nothing to say. */
    val line: String? get() = listOfNotNull(otherWords, about?.ifEmpty { null }).joinToString(" · ").ifEmpty { null }

    companion object {
        /** Above the choices: whether the title itself is among them. */
        fun words(name: String, choices: List<RequestChoice>): String =
            if (choices.all { it.other != null }) "Den couldn't find $name. These come closest, and are added under their own name."
            else "There is more than one $name."
    }
}

/** A title on the computer's request list. */
@Serializable
data class QueuedRequest(
    val id: String,
    /** `waiting`, `working`, `done`, `failed`, `missing` or `choose`; a newer server may say more. */
    val state: String,
    /** 0 to 100, or null when it isn't known. */
    val progress: Double? = null,
    /** Only for a title this device asked for, while the state is `choose`. */
    val choices: List<RequestChoice> = emptyList(),
    /** Another title was chosen in its place: the path of its file in the folder. */
    val became: String? = null,
) {
    val percent: Int? get() = progress?.coerceIn(0.0, 100.0)?.toInt()
}

/** How a title on the request list is coming along, in words. */
data class RequestStage(
    val words: String,
    /** How far [step] is. */
    val bar: Bar = Bar.None,
    /** Which of [STEPS] it is at; null when nothing is going on, and one past the last when it is here. */
    val step: Int? = null,
    val choose: Boolean = false,
    val failed: Boolean = false,
) {
    sealed interface Bar {
        /** There is nothing to measure. */
        data object None : Bar
        /** Under way, but how far isn't known. */
        data object Moving : Bar
        data class At(val percent: Int) : Bar
    }

    /** The percentage to write beside the words, while there is one between nothing and all. */
    val percent: Int? get() = (bar as? Bar.At)?.percent?.takeIf { it in 1..99 }

    /** The words with the percentage after them. */
    fun line(between: String = " · "): String = percent?.let { "$words$between$it%" } ?: words

    companion object {
        /** What it goes through, in order. */
        val STEPS = listOf("Find it", "Get it", "Ready")
        val READY = RequestStage("Ready", step = STEPS.size)
    }
}

/** About how long the rest takes, from how fast it went since it was first looked at. */
class RequestPace {
    private var from: Pair<Int, Long>? = null

    /** Null until that says enough. */
    fun left(percent: Int?, now: Long = System.currentTimeMillis()): String? {
        val start = from
        if (percent == null || start == null || percent < start.first) {
            from = percent?.let { it to now }
            return null
        }
        val gone = percent - start.first
        val time = (now - start.second) / 1000.0
        if (gone < 2 || time < 8) return null
        val minutes = ((100 - percent) * time / gone / 60).roundToInt()
        return when {
            minutes < 1 -> "Less than a minute left"
            minutes == 1 -> "About a minute left"
            minutes < 90 -> "About $minutes minutes left"
            else -> "About ${(minutes / 60.0).roundToInt()} hours left"
        }
    }
}

private val ADDING = RequestStage("Adding it to your folder", RequestStage.Bar.Moving, step = 2)

/** What one profile asked for and what became ready. The list on the computer is only kept in memory, as is everything with a null [dir]. */
class RequestList(dir: File?) {
    @Serializable
    data class Asked(
        val ref: TitleRef,
        /** The profile's name when it was asked for: the computer has it by that, whatever the name is now. */
        val by: String = "",
    )

    /** Something asked for that became ready. */
    @Serializable
    data class News(val ref: TitleRef, val at: Long, val seen: Boolean = false)

    @Serializable
    data class State(
        /** The computer it was asked of. */
        val computer: String? = null,
        internal val asked: List<Asked> = emptyList(),
        /** Newest first. */
        internal val news: List<News> = emptyList(),
        /** The failed ones the viewer has looked at. */
        internal val seenFailed: List<String> = emptyList(),
        /** The computer's list, oldest first; null when nothing there works through it. */
        @Transient val queue: List<QueuedRequest>? = null,
        /** A private account that isn't open: what it asked for is kept, and doesn't show. */
        @Transient val hidden: Boolean = false,
    ) {
        /** What shows of what was asked for, oldest first. */
        val waiting: List<Asked> get() = if (hidden) emptyList() else asked
        /** What shows of what became ready, newest first. */
        val ready: List<News> get() = if (hidden) emptyList() else news

        fun queued(id: String): QueuedRequest? = queue?.firstOrNull { it.id == id }

        fun stage(id: String): RequestStage {
            val at = queue?.indexOfFirst { it.id == id } ?: -1
            if (queue == null || at < 0) return RequestStage("On the request list")
            val it = queue[at]
            return when (it.state) {
                "failed" -> RequestStage("It couldn't be added to your folder.", failed = true)
                "choose" -> RequestStage("Choose which one to get", choose = true)
                "missing" -> RequestStage("Not found yet. Den keeps looking.")
                "done" -> ADDING
                "working" -> when (val percent = it.percent) {
                    null -> RequestStage("Looking for it", RequestStage.Bar.Moving, step = 0)
                    100 -> ADDING
                    // 0% says only that it began.
                    else -> RequestStage("Getting it", if (percent == 0) RequestStage.Bar.Moving else RequestStage.Bar.At(percent), step = 1)
                }
                "waiting" -> {
                    val ahead = queue.take(at).count { q -> q.state == "waiting" || q.state == "working" }
                    if (ahead > 0) RequestStage("Waiting, $ahead ahead of it", RequestStage.Bar.At(0), step = 0) else RequestStage("Starting", RequestStage.Bar.Moving, step = 0)
                }
                else -> RequestStage("On the request list")
            }
        }

        internal val failed: List<String> get() = waiting.map { it.ref.id }.filter { queued(it)?.state == "failed" }

        /** How many things in the bell are new or need an answer. */
        val unseen: Int get() = ready.count { !it.seen } + failed.count { it !in seenFailed } + waiting.count { queued(it.ref.id)?.choices.orEmpty().isNotEmpty() }

        /** Whether a file asked for may be in the folder: finished, cleared by another device, or fetched by something else. */
        val worthALook: Boolean get() = if (queue == null) waiting.isNotEmpty() else waiting.any { a -> queued(a.ref.id)?.let { it.state == "done" || it.state == "missing" } ?: true }

        /** Until the list is asked for again: soon while its popup is open or something is under way. */
        fun pauseMs(following: Boolean): Long = when {
            queue == null -> 60_000
            following || waiting.any { queued(it.ref.id)?.state == "working" } -> 2_000
            else -> 10_000
        }
    }

    private val file = dir?.let { File(it, "requests.json") }
    private val _state = MutableStateFlow(file?.takeIf { it.exists() }?.let { f -> runCatching { json.decodeFromString(State.serializer(), f.readText()) }.getOrNull() } ?: State())
    val state: StateFlow<State> = _state.asStateFlow()

    /** Choices the viewer has been asked to make already, so each opens by itself once. */
    private val told = HashSet<String>()

    /** Nothing is redrawn or written when nothing changed: the list is asked for every few seconds. */
    @Synchronized
    private fun update(change: (State) -> State) {
        val old = _state.value
        val next = change(old)
        _state.value = next
        fun kept(s: State) = s.copy(queue = null, hidden = false)
        if (file != null && kept(next) != kept(old)) replace(file, json.encodeToString(State.serializer(), next))
    }

    fun hide(hidden: Boolean) = update { it.copy(hidden = hidden) }

    /** Another computer has another list. Null: none is connected. */
    fun belong(computer: String?) = update { s ->
        if (s.computer != null && s.computer != computer) State(computer, hidden = s.hidden) else s.copy(computer = computer)
    }

    fun add(ref: TitleRef, by: String) = update { s -> if (s.asked.any { FolderLibrary.same(it.ref, ref) }) s else s.copy(asked = s.asked + Asked(ref, by)) }

    /** What the computer's list says now. */
    fun follow(queue: List<QueuedRequest>?) = update { it.copy(queue = queue) }

    /** One was chosen: it waits for its turn, until the computer says more. */
    fun chosen(id: String) = update { s -> s.copy(queue = s.queue?.map { if (it.id == id) QueuedRequest(id, "waiting") else it }) }

    /**
     * Moves what is in the folder now to the news. Gives what was asked for, and the folder's own title for each:
     * another one when that was chosen in its place.
     */
    @Synchronized
    fun arrive(titles: List<FolderTitle>, now: Long = System.currentTimeMillis()): List<Pair<Asked, TitleRef>> {
        val s = _state.value
        val here = s.waiting.mapNotNull { a ->
            val path = s.queued(a.ref.id)?.became
            titles.firstOrNull { t -> if (path != null) t.items.any { it.file.path == path } else FolderLibrary.same(t.ref, a.ref) }?.let { a to it.ref }
        }
        if (here.isEmpty()) return here
        update { old ->
            val before = old.news.filter { n -> here.none { FolderLibrary.same(it.second, n.ref) } }
            old.copy(asked = old.asked.filter { a -> here.none { it.first == a } }, news = (here.map { News(it.second, now) } + before).take(MOST))
        }
        return here
    }

    /** The bell was looked at. A choice still to be made keeps counting. */
    fun see() = update { s ->
        // Only those that failed and still have: one that fails again is new.
        s.copy(news = s.news.map { it.copy(seen = true) }, seenFailed = if (s.queue != null) s.failed else s.seenFailed)
    }

    fun clearNews() = update { it.copy(news = emptyList()) }

    /**
     * A title whose choice should open by itself: once for each set of choices. [open] is the title a popup
     * follows now; with [busy], a popup about something else or a video is up, so the choice waits its turn.
     */
    @Synchronized
    fun choiceToOffer(open: String?, busy: Boolean): TitleRef? {
        val s = _state.value
        for (q in s.queue.orEmpty()) {
            val first = q.choices.firstOrNull() ?: continue
            val title = s.waiting.firstOrNull { it.ref.id == q.id }?.ref ?: continue
            val which = "${q.id} ${first.key}"
            if (which in told || (busy && open != q.id)) continue
            told += which
            return title
        }
        return null
    }

    /** What the computer had joined this. */
    internal fun take(asked: List<Asked>, news: List<News>) = update { it.copy(asked = asked, news = news) }

    internal companion object {
        const val MOST = 30
    }
}

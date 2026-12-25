package com.brionmario.den.data

import com.brionmario.den.model.Kind
import com.brionmario.den.model.PlayTarget
import com.brionmario.den.model.TitleRef
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex

/** What a small popup says after a title was asked for, or has arrived. */
data class FolderNotice(
    val title: String,
    val message: String,
    /** Set when there is something new to watch. */
    val ready: Wanted? = null,
    /** The title on the request list that it follows. */
    val asked: Wanted? = null,
    /** An episode that isn't in the folder: it asks how much of the show to get. */
    val want: Wanted? = null,
) {
    companion object {
        fun following(title: Wanted, failed: Boolean = false) =
            FolderNotice("On the request list", if (failed) title.name else "Den is getting ${title.name}.", asked = title)
    }
}

/**
 * Asks the computer for what isn't in the folder, follows it until it is here, and says so in [notice].
 * Both Android apps use it; AppModel.swift does the same on iOS.
 */
class Asks(
    private val folder: FolderLibrary,
    /** The list of whoever is watching. */
    private val list: () -> RequestList,
    /** Who asks, by name; nothing when that says no more than the device's name does. */
    private val by: () -> String = { "" },
    /** Whether what they ask for is theirs alone, so the computer has to know whose it is. */
    private val alone: () -> Boolean = { false },
    /** A title's IMDb ID, when it has one. */
    private val imdb: suspend (TitleRef) -> String?,
    /** Reads the folder again without saying so on the page. */
    private val look: suspend () -> Unit,
    /** The computer doesn't know this device any more: the page has to say so. */
    private val refused: () -> Unit = {},
    private val scope: CoroutineScope,
) {
    private val _notice = MutableStateFlow<FolderNotice?>(null)
    val notice: StateFlow<FolderNotice?> = _notice.asStateFlow()
    private val asking = Mutex()

    /** A video is up. It isn't disturbed: what there is to say is said after. */
    @Volatile
    var playing = false
        set(value) {
            field = value
            if (!value) {
                arrived()
                offerChoice()
            }
        }

    fun close() { _notice.value = null }

    fun open(notice: FolderNotice) { _notice.value = notice }

    /** What to play isn't in the folder. A movie is asked for at once. Of a show the popup asks how much, unless this episode is on its way. */
    fun want(target: PlayTarget) {
        if (target.title.kind == Kind.Movie) return get(Wanted(target.title))
        val part = Part(target.season, target.episode)
        _notice.value = list().state.value.coming(target.title, part)?.let { FolderNotice.following(it.wanted) }
            ?: FolderNotice(NOT_HERE, "${part.named(target.title.name)} can be added to the request list. How much do you want?", want = Wanted(target.title, part))
    }

    /** [ask] in its own job, so it goes on when the popup it was pressed in has closed. */
    fun get(wanted: Wanted) { scope.launch { ask(wanted) } }

    /** Puts a title that isn't in the folder on the computer's request list, and a popup follows it. */
    suspend fun ask(wanted: Wanted) {
        if (!asking.tryLock()) return
        val list = list()
        // Another profile may be watching by the time the computer answers.
        fun say(notice: FolderNotice) { if (list === list()) _notice.value = notice }
        val part = wanted.part
        val name = part.named(wanted.ref.year?.let { "${wanted.ref.name} (${it.take(4)})" } ?: wanted.ref.name)
        try {
            var title = wanted.ref
            // The computer knows whose a title is by IMDb's ID. Without one it couldn't keep it from everyone else's list.
            if (title.imdbId == null && !FolderLibrary.isUnmatched(title)) {
                val own = alone() || title.adult == true
                try {
                    imdb(title)?.let { title = title.copy(id = it) }
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    if (own) throw e
                }
                if (own && title.imdbId == null) return say(FolderNotice(NOT_HERE, "$name can't be asked for, as it isn't on IMDb."))
            }
            val profile = by()
            val answer = folder.request(title, profile, part)
            if (answer == RequestAnswer.Here) {
                look()
                return say(FolderNotice(READY, "${part.named(title.name)} is in your folder now.", ready = Wanted(title, part)))
            }
            val at = folder.state.value.address
            list.belong(at?.id)
            val own = folder.state.value.titles.firstOrNull { FolderLibrary.same(it.ref, title) }
            list.add(title, profile, part, had = if (title.kind == Kind.Series) part.countIn(own) else 0)
            val place = "the request list on ${at?.name ?: "your computer"}"
            say(FolderNotice(NOT_HERE, if (answer == RequestAnswer.Added) "We've added $name to $place." else "$name is already on $place.", asked = Wanted(title, part)))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            say(FolderNotice(NOT_HERE, "$name couldn't be added to the request list. ${e.message.orEmpty()}".trim()))
        } finally {
            asking.unlock()
        }
    }

    /** Follows what was asked for until all of it is here, for as long as it is left running. */
    suspend fun follow() {
        val list = list()
        list.belong(folder.state.value.address?.id)
        arrived()
        // While a private account isn't open, only what was just asked for.
        while (folder.connected && (list.state.value.waiting.isNotEmpty() || notice.value?.asked != null)) {
            var pause = 10_000L
            try {
                list.follow(folder.queue())
                sayLost(list.forgetLost())
                offerChoice()
                if (list.state.value.worthALook) look()
                // What is ready is said after the video, and needs its request until then.
                if (!playing) list.looked()
                pause = list.state.value.pauseMs(following = notice.value?.asked != null)
            } catch (e: CancellationException) {
                throw e
            } catch (e: ProviderException.CredentialRejected) {
                return refused()
            } catch (e: Exception) {
                // The computer isn't answering: asked again soon.
            }
            delay(pause)
        }
    }

    /** The popup may be about something that was taken off the computer's list. */
    private fun sayLost(lost: List<Wanted>) {
        val title = notice.value?.asked?.takeIf { a -> lost.any { it.key == a.key } } ?: return
        _notice.value = FolderNotice("No longer on the request list", "${title.name} was taken off it. Press Play to ask for it again.")
    }

    /** Says so when something asked for is in the folder now, and takes it off the computer's list. */
    fun arrived() {
        if (playing) return
        val here = list().arrive(folder.state.value.titles).ifEmpty { return }
        here.groupBy { it.first.by }.forEach { (by, part) ->
            // Its own job: what follows the list may end with it. The admin page clears it too.
            scope.launch { try { folder.ready(part.map { it.first.key }, by) } catch (e: CancellationException) { throw e } catch (_: Exception) {} }
        }
        val names = here.joinToString { it.second.name }
        _notice.value = FolderNotice(READY, "$names ${if (here.size == 1) "is" else "are"} in your folder now.", ready = here[0].second)
    }

    /** Asks which one to get when the computer can't decide, once. */
    private fun offerChoice() {
        val now = notice.value
        val title = list().choiceToOffer(open = now?.asked?.key, busy = now != null || playing) ?: return
        if (now == null) _notice.value = FolderNotice.following(title)
    }

    /** Says which one to get. Gives the problem, or null. */
    suspend fun choose(id: String, key: String): String? {
        val list = list()
        return try {
            folder.choose(id, key)
            list.chosen(id)
            // It can be another title than the one asked for.
            notice.value?.asked?.takeIf { it.key == id }?.let { _notice.value = FolderNotice("On the request list", "Den is getting the one you chose.", asked = it) }
            null
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            e.message ?: "Your computer isn't answering."
        }
    }

    private companion object {
        const val NOT_HERE = "This isn't in your folder yet"
        const val READY = "Ready to watch"
    }
}

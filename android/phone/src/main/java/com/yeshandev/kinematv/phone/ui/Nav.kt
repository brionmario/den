package com.yeshandev.kinematv.phone.ui

import android.net.Uri
import com.yeshandev.kinematv.data.FolderPlay
import com.yeshandev.kinematv.model.Category
import com.yeshandev.kinematv.model.Kind
import com.yeshandev.kinematv.model.PlayTarget
import com.yeshandev.kinematv.model.StreamCandidate
import com.yeshandev.kinematv.model.TitleRef
import java.util.concurrent.ConcurrentHashMap

/**
 * Objects handed between screens by key, so routes carry only short IDs and
 * the debrid link never enters a route, the back stack or saved state.
 */
object Handoff {
    private val titles = ConcurrentHashMap<String, TitleRef>()
    private val targets = ConcurrentHashMap<String, PlayTarget>()
    private val plays = ConcurrentHashMap<String, PlayRequest>()
    private val people = ConcurrentHashMap<String, Category>()
    private var next = 0L

    fun title(ref: TitleRef): String = ref.id.also { titles[it] = ref }
    fun title(key: String): TitleRef? = titles[key]

    /** A genre or region needs only its key; a person's name is kept here. */
    fun category(category: Category): String = category.key.also { if (category is Category.Person) people[it] = category }
    fun category(key: String): Category? = Category.parse(key) ?: people[key]

    @Synchronized fun target(target: PlayTarget): String = "t${next++}".also { targets[it] = target }
    fun target(key: String): PlayTarget? = targets[key]

    @Synchronized fun play(request: PlayRequest): String = "p${next++}".also { plays[it] = request }
    fun play(key: String): PlayRequest? = plays[key]
    fun dropPlay(key: String) { plays.remove(key) }

    /** The sources page to start on its own: the next-episode countdown went to it. Read once. */
    @Volatile var autoPlay: String? = null

    /** The sources page opened with Choose source: only the list, nothing starts by itself. Read once. */
    @Volatile var choose: String? = null

    /** The source the player left for the list, so the list can mark it. Read once by its page. */
    @Volatile var switched: Switched? = null

    /** The audio and subtitle tracks of the episode just left for the next one, by title ID. */
    @Volatile var carriedTracks: Pair<String, List<com.yeshandev.kinematv.core.Track>>? = null

    /** The playback speed of the episode just left for the next one, by title ID. */
    @Volatile var carriedSpeed: Pair<String, Float>? = null

    /** Nothing goes over from one profile to the next. */
    fun forgetCarried() {
        carriedTracks = null
        carriedSpeed = null
        switched = null
    }
}

/** A source the player left: `stream` is its [streamKey]; `failed` when it couldn't play. */
class Switched(val key: String, val stream: String, val failed: Boolean, val failedKeys: Set<String> = emptySet())

/**
 * What the player needs. `url` is the debrid link: memory only. `fallbacks` are the
 * sources to try in turn if this one won't start.
 */
class PlayRequest(
    val target: PlayTarget,
    val url: String,
    val stream: StreamCandidate,
    val fileName: String,
    val fromStart: Boolean = false,
    val fallbacks: List<StreamCandidate> = emptyList(),
    val triedBefore: Int = 0,
    val failed: Set<String> = emptySet(),
    /** Set when it plays from the viewer's own folder. */
    val folder: FolderPlay? = null,
)

/** A file in the viewer's own folder, ready to play. */
fun folderRequest(target: PlayTarget, play: FolderPlay, fromStart: Boolean) =
    PlayRequest(target, play.url, play.source, play.file.name, fromStart, folder = play)

/** One source of one torrent: its info hash and file index. */
fun streamKey(s: StreamCandidate) = "${s.infoHash}:${s.fileIndex}"

object Routes {
    const val TABS = "tabs"
    const val SETTINGS = "settings"
    const val SETTINGS_PAGE = "settings/{page}"
    /** One settings page, such as "debrid" or "catalog". */
    fun settings(page: String) = "settings/$page"
    /** The whole watchlist, or the watch history. */
    const val LIBRARY = "library/{view}"
    fun library(history: Boolean) = "library/${if (history) "history" else "watchlist"}"
    /** A profile to change, or "new". */
    const val PROFILE = "profile/{id}"
    const val NEW_PROFILE = "new"
    fun profile(id: String) = "profile/$id"
    const val DETAIL = "detail/{key}"
    const val SOURCES = "sources/{key}/{start}"
    const val PLAYER = "player/{key}"
    const val CATEGORY = "category/{key}/{kind}"
    fun detail(key: String) = "detail/${Uri.encode(key)}"
    /** [fromStart]: the picked source starts at the beginning, not where it stopped. */
    fun sources(key: String, fromStart: Boolean = false) = "sources/$key/${if (fromStart) "start" else "resume"}"
    fun player(key: String) = "player/$key"
    /** [kind] is the one to show first; null lets the page choose. */
    fun category(key: String, kind: Kind?) = "category/${Uri.encode(key)}/${kind?.name ?: "any"}"
}

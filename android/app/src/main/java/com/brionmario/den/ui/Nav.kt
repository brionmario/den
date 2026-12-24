package com.brionmario.den.ui

import com.brionmario.den.DenApp
import com.brionmario.den.data.FolderPlay
import com.brionmario.den.model.Category
import com.brionmario.den.model.Kind
import com.brionmario.den.model.PlayTarget
import com.brionmario.den.model.StreamCandidate
import com.brionmario.den.model.TitleRef
import java.util.concurrent.ConcurrentHashMap

/**
 * Objects handed between screens by key, so routes carry only short IDs and
 * the resolved media URL never enters a route, the back stack or saved state.
 */
object Handoff {
    private val titles = ConcurrentHashMap<String, TitleRef>()
    private val targets = ConcurrentHashMap<String, PlayTarget>()
    private val plays = ConcurrentHashMap<String, PlayRequest>()
    private var next = 0L

    private val people = ConcurrentHashMap<String, Category>()

    fun title(ref: TitleRef): String = ref.id.also { titles[it] = ref }

    /** A genre or region needs only its key; a person's name is kept here. */
    fun category(category: Category): String = category.key.also { if (category is Category.Person) people[it] = category }
    fun category(key: String): Category? = Category.parse(key) ?: people[key]
    fun title(key: String): TitleRef? = titles[key]

    @Synchronized fun target(target: PlayTarget): String = "t${next++}".also { targets[it] = target }
    fun target(key: String): PlayTarget? = targets[key]

    @Synchronized fun play(request: PlayRequest): String = "p${next++}".also { plays[it] = request }
    fun play(key: String): PlayRequest? = plays[key]
    fun dropPlay(key: String) { plays.remove(key) }

    /** The sources page to start on its own: the next-episode countdown went to it. Read once. */
    @Volatile var autoPlay: String? = null

    /** The sources page opened with Choose source: only the list, nothing starts by itself. Read once. */
    @Volatile var choose: String? = null

    /** The sources page whose playback starts at the beginning, not where it stopped: Play from beginning went to it. Read once. */
    @Volatile var fromStart: String? = null

    /**
     * The source the player left for the list (Other sources, or after it failed), so the
     * list can put it first and mark it. Read once by the sources page of [Switched.key].
     */
    @Volatile var switched: Switched? = null

    /** The audio and subtitle tracks of the episode just left for the next one, by title ID. */
    @Volatile var carriedTracks: Pair<String, List<com.brionmario.den.core.Track>>? = null

    /** The playback speed of the episode just left for the next one, by title ID. */
    @Volatile var carriedSpeed: Pair<String, Float>? = null

    /** Nothing goes over from one profile to the next. */
    fun forgetCarried() {
        carriedTracks = null
        carriedSpeed = null
        switched = null
    }
}

/**
 * A source the player left: `stream` is its [streamKey]; `failed` when it couldn't play.
 * `failedKeys` are every source that wouldn't start on the way here, marked on the list.
 */
class Switched(val key: String, val stream: String, val failed: Boolean, val failedKeys: Set<String> = emptySet())

/**
 * What the player needs. `url` is the debrid link: memory only. `fallbacks` are the
 * sources to try in turn if this one won't start; `triedBefore` is how many were
 * already tried before this one (it is itself a fallback when above 0), and
 * `failed` the keys of those that wouldn't start.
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

/** The route that plays [target] from the viewer's own folder, or null when it isn't there. */
fun folderRoute(app: DenApp, target: PlayTarget, fromStart: Boolean = false): String? = app.folder.play(target)?.let { play ->
    Routes.player(Handoff.play(PlayRequest(target, play.url, play.source, play.file.name, fromStart, folder = play)))
}

/** One source of one torrent: its info hash and file index. */
internal fun streamKey(s: StreamCandidate) = "${s.infoHash}:${s.fileIndex}"

object Routes {
    const val HOME = "home"
    const val SEARCH = "search"
    const val WHO = "who"
    const val DETAIL = "detail/{key}"
    const val RESUME = "resume/{key}"
    const val SOURCES = "sources/{key}"
    const val PLAYER = "player/{key}"
    const val CATEGORY = "category/{key}/{kind}"
    fun detail(key: String) = "detail/${android.net.Uri.encode(key)}"
    fun resume(key: String) = "resume/${android.net.Uri.encode(key)}"
    fun sources(key: String) = "sources/$key"
    fun player(key: String) = "player/$key"

    /** [kind] is the one to show first; null lets the page choose. */
    fun category(key: String, kind: Kind?) = "category/${android.net.Uri.encode(key)}/${kind?.name ?: "any"}"
}

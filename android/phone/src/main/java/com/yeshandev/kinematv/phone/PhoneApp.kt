package com.yeshandev.kinematv.phone

import android.app.Application
import coil3.ImageLoader
import coil3.PlatformContext
import coil3.SingletonImageLoader
import coil3.network.okhttp.OkHttpNetworkFetcherFactory
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import coil3.request.crossfade
import com.yeshandev.kinematv.data.Catalog
import com.yeshandev.kinematv.data.FolderFinder
import com.yeshandev.kinematv.data.FolderLibrary
import com.yeshandev.kinematv.data.Http
import com.yeshandev.kinematv.data.Library
import com.yeshandev.kinematv.data.Playback
import com.yeshandev.kinematv.data.Profile
import com.yeshandev.kinematv.data.ProfileStore
import com.yeshandev.kinematv.data.RecentSearches
import com.yeshandev.kinematv.data.Releases
import com.yeshandev.kinematv.data.Secret
import com.yeshandev.kinematv.data.SecretStore
import com.yeshandev.kinematv.data.Settings
import com.yeshandev.kinematv.data.Updater
import com.yeshandev.kinematv.data.UpdaterHost
import com.yeshandev.kinematv.phone.ui.Handoff
import com.yeshandev.kinematv.phone.ui.Palette
import com.yeshandev.kinematv.providers.IntroDb
import com.yeshandev.kinematv.providers.OpenSubtitles
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

/** Holds the app's single instances, as the TV app does; there is no DI framework. */
class PhoneApp : Application(), SingletonImageLoader.Factory, UpdaterHost {
    lateinit var secrets: SecretStore
    lateinit var settings: Settings
    lateinit var profiles: ProfileStore
    lateinit var finder: FolderFinder
    lateinit var folder: FolderLibrary
    lateinit var catalog: Catalog
    lateinit var playback: Playback
    lateinit var openSubtitles: OpenSubtitles
    override lateinit var updater: Updater
    val introDb = IntroDb()

    /** "Who's watching?" is up: when the app opens with more than one profile, and from the profile menu. */
    var choosingProfile by mutableStateOf(false)

    // Each opened once and kept: a library saves in the background, so a second copy could read an old file.
    private val libraries = HashMap<String, Library>()
    private val searches = HashMap<String, RecentSearches>()

    /** The watchlist, history and places of the profile in use. */
    val library: Library get() = profiles.state.value.currentId.let { libraries.getOrPut(it) { Library(profiles.folder(it)) } }
    val recentSearches: RecentSearches get() = profiles.state.value.currentId.let { searches.getOrPut(it) { RecentSearches(this, searchesFile(it)) } }

    private fun searchesFile(id: String) = if (id == ProfileStore.FIRST_ID) RecentSearches.FILE else "${RecentSearches.FILE}_$id"

    private val appScope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    override fun onCreate() {
        super.onCreate()
        secrets = SecretStore(this)
        // The Keystore and the HTTP clients are slow to start; get them ready off the main thread.
        appScope.launch {
            secrets.warm()
            Http.client
        }
        settings = Settings(this)
        profiles = ProfileStore(filesDir)
        choosingProfile = profiles.state.value.profiles.size > 1
        Palette.theme = profiles.state.value.current.theme
        finder = FolderFinder(this)
        folder = FolderLibrary(filesDir, { secrets.get(Secret.FolderToken) }, { secrets.set(Secret.FolderToken, it) }, finder::locate)
        catalog = Catalog(settings, secrets, folder)
        updater = Updater(this, BuildConfig.VERSION_NAME, BuildConfig.VERSION_CODE.toLong(), Releases.PHONE_APK_NAME, device = "phone", latestUrl = LATEST_URL)
        playback = Playback(settings, secrets)
        openSubtitles = OpenSubtitles(
            apiKey = { secrets.get(Secret.OpenSubtitlesKey) },
            login = {
                val user = secrets.get(Secret.OpenSubtitlesUser)?.takeIf { it.isNotBlank() }
                val password = secrets.get(Secret.OpenSubtitlesPassword)?.takeIf { it.isNotBlank() }
                if (user != null && password != null) user to password else null
            },
            userAgent = "KinemaTV v${BuildConfig.VERSION_NAME}",
        )
    }

    /** Reads the folder again in the background; at most every half minute unless [now]. */
    fun refreshFolder(now: Boolean = false) {
        appScope.launch { folder.refresh(now, catalog::match) }
    }

    suspend fun connectFolder(host: String, port: Int, code: String) {
        folder.pair(host, port, code)
        // With no other way to play, the folder is all there is to show.
        if (!secrets.has(settings.state.value.debrid.secret)) settings.update { it.copy(folderOnly = true) }
        refreshFolder(now = true)
    }

    /** Changes to a profile with its own watchlist, history, searches and theme. */
    fun use(id: String) {
        profiles.select(id)
        Handoff.forgetCarried()
        Palette.theme = profiles.state.value.current.theme
        choosingProfile = false
    }

    fun saveProfile(profile: Profile) {
        profiles.save(profile)
        Palette.theme = profiles.state.value.current.theme
    }

    fun removeProfile(id: String) {
        if (!profiles.remove(id)) return
        libraries.remove(id)
        searches.remove(id)
        deleteSharedPreferences(searchesFile(id))
    }

    private companion object {
        const val LATEST_URL = "https://api.github.com/repos/brionmario/den/releases/latest"
    }

    override fun newImageLoader(context: PlatformContext): ImageLoader =
        ImageLoader.Builder(context)
            .components { add(OkHttpNetworkFetcherFactory(callFactory = { Http.media })) }
            .crossfade(true)
            .build()
}

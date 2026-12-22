package com.brionmario.den

import android.app.Application
import android.util.AtomicFile
import coil3.ImageLoader
import coil3.PlatformContext
import coil3.SingletonImageLoader
import coil3.network.okhttp.OkHttpNetworkFetcherFactory
import coil3.request.crossfade
import com.brionmario.den.data.Catalog
import com.brionmario.den.data.ContinueProvider
import com.brionmario.den.data.FolderFinder
import com.brionmario.den.data.FolderLibrary
import com.brionmario.den.data.Http
import com.brionmario.den.data.Library
import com.brionmario.den.data.Playback
import com.brionmario.den.data.RecentSearches
import com.brionmario.den.data.SecretStore
import com.brionmario.den.data.Secret
import com.brionmario.den.data.Settings
import com.brionmario.den.data.Releases
import com.brionmario.den.data.Updater
import com.brionmario.den.data.UpdaterHost
import com.brionmario.den.providers.IntroDb
import com.brionmario.den.data.Asks
import com.brionmario.den.data.RequestList
import com.brionmario.den.providers.OpenSubtitles
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.util.concurrent.CountDownLatch
import java.io.File

/** Holds the app's single instances; there is no DI framework. */
class DenApp : Application(), SingletonImageLoader.Factory, UpdaterHost {
    lateinit var secrets: SecretStore
    lateinit var settings: Settings
    lateinit var library: Library
    lateinit var finder: FolderFinder
    lateinit var folder: FolderLibrary
    lateinit var catalog: Catalog
    lateinit var recentSearches: RecentSearches
    lateinit var playback: Playback
    lateinit var openSubtitles: OpenSubtitles
    /** What was asked for on this TV that isn't in the folder yet, and what became ready. */
    lateinit var requests: RequestList
    lateinit var asks: Asks
    override lateinit var updater: Updater
    val introDb = IntroDb()

    /** Open once onCreate has set everything up; [ContinueProvider] waits on it. */
    val ready = CountDownLatch(1)
    private val appScope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    override fun onCreate() {
        super.onCreate()
        secrets = SecretStore(this)
        com.brionmario.den.data.HttpCache.dir = File(cacheDir, "catalog")
        // The Keystore and the HTTP clients are slow to start on a TV; get them ready off the
        // main thread while the first screen draws, so it doesn't wait on them.
        appScope.launch {
            secrets.forgetServiceKeys()
            secrets.warm()
            Http.client
        }
        settings = Settings(this)
        library = Library(filesDir)
        finder = FolderFinder(this)
        folder = FolderLibrary(filesDir, { secrets.get(Secret.FolderToken) }, { secrets.set(Secret.FolderToken, it) }, finder::locate, deviceName(), "Den for TV") { server ->
            if (settings.follow(server)) playback.onCredentialChanged()
            catalog.retryTmdb()
        }
        catalog = Catalog(settings, folder)
        recentSearches = RecentSearches(this)
        requests = RequestList(filesDir)
        folder.takeEarlierRequests().takeIf { it.isNotEmpty() }?.let { earlier ->
            requests.belong(folder.state.value.address?.id)
            earlier.forEach { requests.add(it, by = "") }
        }
        asks = Asks(
            folder, { requests },
            imdb = { catalog.detail(it).ref.imdbId },
            look = {
                withContext(Dispatchers.Default) { folder.refresh(now = true, quiet = true, match = catalog::match) }
                asks.arrived()
            },
            refused = { refreshFolder(now = true) },
            scope = appScope,
        )
        updater = Updater(this, BuildConfig.VERSION_NAME, BuildConfig.VERSION_CODE.toLong(), Releases.APK_NAME, device = "TV")
        playback = Playback(settings, folder)
        openSubtitles = OpenSubtitles(
            via = { folder.via(FolderLibrary.OPEN_SUBTITLES) },
            userAgent = "Den v${BuildConfig.VERSION_NAME}",
        )
        forgetTrakt()
        ready.countDown()
        // Tells a home screen reading Continue watching that it changed, at most every two
        // seconds: the player saves its position often.
        appScope.launch {
            library.state.drop(1).conflate().collect {
                contentResolver.notifyChange(ContinueProvider.URI, null)
                delay(2_000)
            }
        }
    }

    /** Settings went from the code box to the connected page: focus moves with it. Read once. */
    var folderJustConnected = false

    /** What the computer's admin page calls this device. */
    private fun deviceName(): String =
        android.provider.Settings.Global.getString(contentResolver, android.provider.Settings.Global.DEVICE_NAME)?.takeIf { it.isNotBlank() } ?: android.os.Build.MODEL

    /** Reads the folder again in the background; at most every half minute unless [now]. */
    fun refreshFolder(now: Boolean = false) {
        appScope.launch {
            folder.refresh(now, match = catalog::match)
            asks.arrived()
        }
    }

    suspend fun connectFolder(host: String, port: Int, code: String) {
        folder.pair(host, port, code)
        folderJustConnected = true
        refreshFolder(now = true)
    }

    /**
     * Earlier versions could sync with Trakt. Removes what they saved (the Trakt
     * app's Client ID, the sign-in and the marks brought back), off the main thread.
     * Nothing is sent anywhere.
     */
    private fun forgetTrakt() = Thread {
        val keys = getSharedPreferences("secrets", MODE_PRIVATE)
        if (keys.contains("trakt_client_id") || keys.contains("trakt_session")) {
            keys.edit().remove("trakt_client_id").remove("trakt_session").apply()
        }
        val prefs = getSharedPreferences("settings", MODE_PRIVATE)
        if (prefs.contains("trakt_sync")) prefs.edit().remove("trakt_sync").apply()
        AtomicFile(File(filesDir, "trakt-watched.json")).delete()
    }.start()

    override fun newImageLoader(context: PlatformContext): ImageLoader =
        ImageLoader.Builder(context)
            .components { add(OkHttpNetworkFetcherFactory(callFactory = { Http.media })) }
            .crossfade(true)
            .build()
}

package com.brionmario.den.phone

import android.app.Application
import coil3.ImageLoader
import coil3.PlatformContext
import coil3.SingletonImageLoader
import coil3.network.okhttp.OkHttpNetworkFetcherFactory
import coil3.request.crossfade
import com.brionmario.den.data.Account
import com.brionmario.den.data.Asks
import com.brionmario.den.data.Catalog
import com.brionmario.den.data.FolderFinder
import com.brionmario.den.data.FolderLibrary
import com.brionmario.den.data.Http
import com.brionmario.den.data.Library
import com.brionmario.den.data.Playback
import com.brionmario.den.data.ProfileStore
import com.brionmario.den.data.RecentSearches
import com.brionmario.den.data.Releases
import com.brionmario.den.data.RequestList
import com.brionmario.den.data.Secret
import com.brionmario.den.data.SecretStore
import com.brionmario.den.data.Settings
import com.brionmario.den.data.Updater
import com.brionmario.den.data.UpdaterHost
import com.brionmario.den.data.Viewers
import com.brionmario.den.phone.ui.Handoff
import com.brionmario.den.providers.IntroDb
import com.brionmario.den.providers.OpenSubtitles
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

/** Holds the app's single instances, as the TV app does; there is no DI framework. */
class PhoneApp : Application(), SingletonImageLoader.Factory, UpdaterHost {
    lateinit var secrets: SecretStore
    lateinit var settings: Settings
    lateinit var finder: FolderFinder
    lateinit var folder: FolderLibrary
    lateinit var catalog: Catalog
    lateinit var playback: Playback
    lateinit var openSubtitles: OpenSubtitles
    override lateinit var updater: Updater
    val introDb = IntroDb()

    /** Who is watching, and what each of them keeps. */
    lateinit var viewers: Viewers
    val profiles: ProfileStore get() = viewers.profiles
    val library: Library get() = viewers.library
    val recentSearches: RecentSearches get() = viewers.recentSearches
    val requests: RequestList get() = viewers.requests
    val account: Account get() = viewers.account
    val asks: Asks get() = viewers.asks

    private val appScope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    override fun onCreate() {
        super.onCreate()
        secrets = SecretStore(this)
        // The Keystore and the HTTP clients are slow to start; get them ready off the main thread.
        appScope.launch {
            secrets.forgetServiceKeys()
            secrets.warm()
            Http.client
        }
        settings = Settings(this)
        finder = FolderFinder(this)
        folder = FolderLibrary(filesDir, { secrets.get(Secret.FolderToken) }, { secrets.set(Secret.FolderToken, it) }, finder::locate, deviceName(), "Den") { server ->
            if (settings.follow(server)) playback.onCredentialChanged()
            catalog.retryTmdb()
        }
        catalog = Catalog(settings, folder)
        viewers = Viewers(this, folder, { catalog }, appScope, onChange = Handoff::forgetCarried)
        updater = Updater(this, BuildConfig.VERSION_NAME, BuildConfig.VERSION_CODE.toLong(), Releases.PHONE_APK_NAME, device = "phone", latestUrl = LATEST_URL)
        playback = Playback(settings, folder)
        openSubtitles = OpenSubtitles(
            via = { folder.via(FolderLibrary.OPEN_SUBTITLES) },
            userAgent = "Den v${BuildConfig.VERSION_NAME}",
        )
    }

    /** What the computer's admin page calls this device. */
    private fun deviceName(): String =
        android.provider.Settings.Global.getString(contentResolver, android.provider.Settings.Global.DEVICE_NAME)?.takeIf { it.isNotBlank() } ?: android.os.Build.MODEL

    /** Reads the folder again in the background; at most every half minute unless [now]. */
    fun refreshFolder(now: Boolean = false) = viewers.refresh(now)

    suspend fun connectFolder(host: String, port: Int, code: String) {
        folder.pair(host, port, code)
        refreshFolder(now = true)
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

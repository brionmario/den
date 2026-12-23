package com.brionmario.den.phone

import android.app.Application
import coil3.ImageLoader
import coil3.PlatformContext
import coil3.SingletonImageLoader
import coil3.network.okhttp.OkHttpNetworkFetcherFactory
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import coil3.request.crossfade
import com.brionmario.den.data.Account
import com.brionmario.den.data.Asks
import com.brionmario.den.data.Catalog
import com.brionmario.den.data.Everyone
import com.brionmario.den.data.FolderFinder
import com.brionmario.den.data.FolderLibrary
import com.brionmario.den.data.Http
import com.brionmario.den.data.KeptStore
import com.brionmario.den.data.Library
import com.brionmario.den.data.LibraryLimits
import com.brionmario.den.data.Playback
import com.brionmario.den.data.Profile
import com.brionmario.den.data.ProfileStore
import com.brionmario.den.data.ProviderException
import com.brionmario.den.data.RecentSearches
import com.brionmario.den.data.Releases
import com.brionmario.den.data.RequestList
import com.brionmario.den.data.Secret
import com.brionmario.den.data.SecretStore
import com.brionmario.den.data.Settings
import com.brionmario.den.data.Updater
import com.brionmario.den.data.UpdaterHost
import com.brionmario.den.phone.ui.Handoff
import com.brionmario.den.phone.ui.Palette
import com.brionmario.den.providers.IntroDb
import com.brionmario.den.providers.OpenSubtitles
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.io.File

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
    /** Asks for what isn't in the folder, and follows it. */
    lateinit var asks: Asks
    override lateinit var updater: Updater
    val introDb = IntroDb()

    /** "Who's watching?" is up: when the app opens with more than one profile, and from the profile menu. */
    var choosingProfile by mutableStateOf(false)

    // Each opened once and kept: a library saves in the background, so a second copy could read an old file.
    private val stores = HashMap<String, KeptStore>()
    @Synchronized private fun storeOf(id: String) = stores.getOrPut(id) { KeptStore(profiles.folder(id), RecentSearches(this, searchesFile(id))) }
    private val store: KeptStore get() = storeOf(profiles.state.value.currentId)

    /** The watchlist, history and places of the profile in use. */
    val library: Library get() = store.library
    val recentSearches: RecentSearches get() = store.searches
    /** What this profile asked for that isn't in the folder yet, and what became ready. */
    val requests: RequestList get() = store.requests
    /** What the owner lets this profile keep and show. */
    val account: Account get() = store.account

    private fun searchesFile(id: String) = if (id == ProfileStore.FIRST_ID) RecentSearches.FILE else "${RecentSearches.FILE}_$id"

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
        profiles = ProfileStore(filesDir)
        choosingProfile = profiles.state.value.profiles.size > 1
        Palette.colors = profiles.state.value.current.colors
        finder = FolderFinder(this)
        folder = FolderLibrary(filesDir, { secrets.get(Secret.FolderToken) }, { secrets.set(Secret.FolderToken, it) }, finder::locate, deviceName(), "Den") { server ->
            if (settings.follow(server)) playback.onCredentialChanged()
            catalog.retryTmdb()
        }
        catalog = Catalog(settings, folder)
        val earlier = folder.takeEarlierRequests()
        if (earlier.isNotEmpty()) storeOf(ProfileStore.FIRST_ID).requests.let { first ->
            first.belong(folder.state.value.address?.id)
            earlier.forEach { first.add(it, by = "") }
        }
        asks = Asks(
            folder, { requests },
            // "Guest" says nothing more than the device's name does.
            by = { profiles.state.value.current.name.takeIf { it != ProfileStore.GUEST }.orEmpty() },
            alone = { account.state.value.rules.let { it.private || !it.share } },
            imdb = { catalog.detail(it).ref.imdbId },
            look = ::lookQuietly,
            refused = { refreshFolder(now = true) },
            scope = appScope,
        )
        limit()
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
    fun refreshFolder(now: Boolean = false) {
        appScope.launch {
            heard(folder.refresh(now, match = catalog::match))
            asks.arrived()
        }
    }

    /** Reads the folder without saying so on the page. */
    private suspend fun lookQuietly() = withContext(Dispatchers.Default) {
        heard(folder.refresh(now = true, quiet = true, match = catalog::match))
        asks.arrived()
    }

    /** Goes up when a private account is closed: a page may be about something that is hidden now. */
    var closings by mutableIntStateOf(0)
        private set

    /** Puts what the account may keep and show into effect. True when the folder has to be read again. */
    private fun limit(again: Boolean = false): Boolean {
        val a = account.state.value
        library.limit(LibraryLimits(keep = a.rules.history, history = a.showing.history, adult = a.adult))
        recentSearches.limit(keep = a.rules.searches, show = a.showing.searches)
        requests.hide(!a.showing.downloads)
        return folder.watch(profiles.state.value.currentId, a.token, a.showing.downloads, again)
    }

    /** Keeps the profiles, and what this one keeps, the same as the computer's, for as long as it is left running. */
    suspend fun followAccount() {
        while (folder.connected) {
            share()
            // Its time can be up, or what it may see changed.
            if (account.state.value.open) lookQuietly()
            // Something changed here goes soon after. A video keeps its place every few seconds, so it waits longer.
            var waited = 0
            do {
                delay(2_000)
                waited += 2
            } while (waited < 30 && !((waited >= 14 || !asks.playing) && unsaid))
        }
    }

    /** Something was changed here that the computer hasn't heard of. */
    private val unsaid: Boolean get() = store.waiting || profiles.state.value.unsent.isNotEmpty()

    /** The app is leaving the screen: someone may go on with another device. */
    fun leave() {
        if (folder.connected && unsaid) mainScope.launch { share() }
    }

    private val mainScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val sharing = Mutex()

    /** One round with the computer: the profiles changed here, then what this one keeps, there and back. On the main thread. */
    private suspend fun share() = sharing.withLock {
        try {
            val computer = folder.state.value.address?.id ?: return@withLock
            // Not stopped halfway when the app leaves the screen.
            if (profiles.state.value.computer != computer && !mainScope.async { meet(computer) }.await()) return@withLock
            for (one in profiles.state.value.unsent) {
                val answer = folder.send(one)
                profiles.sent(one)
                answer?.let(::took)
            }
            val store = store
            val id = profiles.state.value.currentId
            store.belong(computer)
            do {
                val (everyone, more) = folder.share(store, id, account.state.value.token)
                if (store !== this.store) return@withLock
                took(everyone)
            } while (more && store === this.store)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            // The computer isn't answering: asked again soon.
        }
    }

    /** This device's own profiles become the computer's, once. False when it has to be tried again. */
    private suspend fun meet(computer: String): Boolean = try {
        val own = profiles.state.value
        val met = folder.join(own.profiles, own.profiles.map { it.id }.filterTo(HashSet()) { storeOf(it).account.state.value.rules.private }, ::storeOf)
        // Something was changed meanwhile: once more, from there.
        if (profiles.state.value != own || folder.state.value.address?.id != computer) false else {
            // All of it is read before any of it is written, as one can go where another was.
            val goes = own.profiles.mapNotNull { p -> met.ids[p.id]?.takeIf { p.id !in met.aside }?.let { it to storeOf(p.id).contents() } }.toMap()
            // What was hidden here and has no place to go stays on the device, out of sight.
            for (id in met.aside) KeptStore(File(File(filesDir, "aside"), id), RecentSearches(this, "aside_$id")).put(storeOf(id).contents())
            // Before anything has moved, as one that is private has to be hidden from the start.
            for ((id, rules) in met.everyone.accounts) if (id in goes) storeOf(id).account.follow(rules)
            for ((id, contents) in goes) storeOf(id).put(contents)
            if (ProfileStore.FIRST_ID !in goes) storeOf(ProfileStore.FIRST_ID).put(KeptStore.Contents())
            closeAccount()
            profiles.become(met.ids - met.aside, computer)
            for (p in own.profiles) if (p.id !in goes && p.id != ProfileStore.FIRST_ID) forget(p.id)
            took(met.everyone)
            if (profiles.state.value.currentId != own.currentId) startOver() else if (limit()) refreshFolder(now = true)
            true
        }
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        false
    }

    /** The computer's profiles, and what each may do. */
    private fun took(everyone: Everyone) {
        val id = profiles.state.value.currentId
        val before = account.state.value.rules
        profiles.adopt(everyone).forEach(::forget)
        // The others' too, so a private one shows nothing from the moment it is chosen.
        for (p in profiles.state.value.profiles) everyone.accounts[p.id]?.let(storeOf(p.id).account::follow)
        Palette.colors = profiles.state.value.current.colors
        if (profiles.state.value.currentId != id) {
            // The one in use was removed on another device.
            startOver()
            choosingProfile = true
            return
        }
        val rules = account.state.value.rules
        if (rules != before && limit(again = before.private != rules.private)) appScope.launch { lookQuietly() }
    }

    /** Another profile is in use now. */
    private fun startOver() {
        asks.close()
        Handoff.forgetCarried()
        Palette.colors = profiles.state.value.current.colors
        if (limit()) refreshFolder(now = true)
    }

    private fun forget(id: String) {
        if (id == ProfileStore.FIRST_ID) return
        synchronized(this) { stores.remove(id) }
        profiles.folder(id).deleteRecursively()
        deleteSharedPreferences(searchesFile(id))
    }

    /** Opens the private account of whoever is watching. Gives the problem, or null. */
    suspend fun openAccount(password: String): String? {
        val account = account
        return try {
            val token = folder.open(profiles.state.value.currentId, password)
            if (account === this.account) {
                account.unlocked(token)
                if (limit()) appScope.launch { lookQuietly() }
            }
            null
        } catch (e: CancellationException) {
            throw e
        } catch (e: ProviderException.Network) {
            "Your computer isn't answering."
        } catch (e: Exception) {
            e.message ?: "Your computer isn't answering."
        }
    }

    /** What it showed goes at once, even when the computer doesn't answer. */
    fun closeAccount() {
        val id = profiles.state.value.currentId
        val token = account.state.value.token ?: return
        account.locked()
        closings++
        asks.close()
        val again = limit()
        appScope.launch {
            try { folder.close(id, token) } catch (e: CancellationException) { throw e } catch (_: Exception) {}
            if (again) lookQuietly()
        }
    }

    fun showInAccount(change: (Account.Showing) -> Account.Showing) {
        account.show(change)
        if (limit()) appScope.launch { lookQuietly() }
    }

    /** What the computer said when the folder was read for an open account. */
    private suspend fun heard(seen: FolderLibrary.Seen?) {
        if (seen == null) return
        withContext(Dispatchers.Main) {
            if (!account.state.value.open) return@withContext
            if (!seen.open) return@withContext closeAccount()
            account.allow(seen.adult)
            limit()
        }
    }

    suspend fun connectFolder(host: String, port: Int, code: String) {
        folder.pair(host, port, code)
        refreshFolder(now = true)
    }

    /** Changes to a profile with its own watchlist, history, searches and accent colour. */
    fun use(id: String) {
        choosingProfile = false
        if (id == profiles.state.value.currentId) return
        closeAccount()
        profiles.select(id)
        startOver()
    }

    fun saveProfile(profile: Profile) {
        profiles.save(profile)
        Palette.colors = profiles.state.value.current.colors
    }

    fun removeProfile(id: String) {
        if (removable(id) && profiles.remove(id)) forget(id)
    }

    /** The Guest stays, and so do the one in use and a private one. */
    fun removable(id: String) = profiles.removable(id) && !storeOf(id).account.state.value.rules.private

    private companion object {
        const val LATEST_URL = "https://api.github.com/repos/brionmario/den/releases/latest"
    }

    override fun newImageLoader(context: PlatformContext): ImageLoader =
        ImageLoader.Builder(context)
            .components { add(OkHttpNetworkFetcherFactory(callFactory = { Http.media })) }
            .crossfade(true)
            .build()
}

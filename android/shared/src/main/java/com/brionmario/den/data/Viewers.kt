package com.brionmario.den.data

import android.content.Context
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.io.File

/**
 * Who is watching on this device, and what each of them keeps: the profiles, the private accounts, and how all of
 * it stays the same as the computer's. The phone and TV apps both use it; AppModel.swift does the same on iOS.
 */
class Viewers(
    private val context: Context,
    private val folder: FolderLibrary,
    private val catalog: () -> Catalog,
    private val scope: CoroutineScope,
    /** Another profile is in use now: nothing of the last one may go over to it. */
    private val onChange: () -> Unit = {},
) {
    val profiles = ProfileStore(context.filesDir)

    /** "Who's watching?" is up: when the app opens with more than one profile, and when asked for. */
    val choosing = MutableStateFlow(profiles.state.value.profiles.size > 1)

    // Each opened once and kept: a library saves in the background, so a second copy could read an old file.
    private val stores = HashMap<String, KeptStore>()
    @Synchronized private fun storeOf(id: String) = stores.getOrPut(id) { KeptStore(profiles.folder(id), RecentSearches(context, searchesFile(id))) }
    private val store: KeptStore get() = storeOf(profiles.state.value.currentId)

    /** The watchlist, history and places of the profile in use. */
    val library: Library get() = store.library
    val recentSearches: RecentSearches get() = store.searches
    /** What this profile asked for that isn't in the folder yet, and what became ready. */
    val requests: RequestList get() = store.requests
    /** What the owner lets this profile keep and show. */
    val account: Account get() = store.account

    /** What shows of the library of whoever is watching, also after that changes. */
    @OptIn(ExperimentalCoroutinesApi::class)
    val watched: Flow<LibraryData> get() = profiles.state.map { it.currentId }.distinctUntilChanged().flatMapLatest { storeOf(it).library.state }

    private fun searchesFile(id: String) = if (id == ProfileStore.FIRST_ID) RecentSearches.FILE else "${RecentSearches.FILE}_$id"

    /** Asks for what isn't in the folder, and follows it. */
    val asks: Asks = Asks(
        folder, { requests },
        // "Guest" says nothing more than the device's name does.
        by = { profiles.state.value.current.name.takeIf { it != ProfileStore.GUEST }.orEmpty() },
        alone = { account.state.value.rules.let { it.private || !it.share } },
        imdb = { catalog().detail(it).ref.imdbId },
        look = { lookQuietly() },
        refused = { refresh(now = true) },
        scope = scope,
    )

    init {
        val earlier = folder.takeEarlierRequests()
        if (earlier.isNotEmpty()) storeOf(ProfileStore.FIRST_ID).requests.let { first ->
            first.belong(folder.state.value.address?.id)
            earlier.forEach { first.add(it, by = "") }
        }
        limit()
    }

    /** Reads the folder again in the background; at most every half minute unless [now]. */
    fun refresh(now: Boolean = false) {
        scope.launch {
            heard(folder.refresh(now, match = catalog()::match))
            asks.arrived()
        }
    }

    /** Reads the folder without saying so on the page. */
    private suspend fun lookQuietly() = withContext(Dispatchers.Default) {
        heard(folder.refresh(now = true, quiet = true, match = catalog()::match))
        asks.arrived()
    }

    private val _closings = MutableStateFlow(0)
    /** Goes up when a private account is closed: a page may be about something that is hidden now. */
    val closings: StateFlow<Int> = _closings.asStateFlow()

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
            for (id in met.aside) KeptStore(File(File(context.filesDir, "aside"), id), RecentSearches(context, "aside_$id")).put(storeOf(id).contents())
            // Before anything has moved, as one that is private has to be hidden from the start.
            for ((id, rules) in met.everyone.accounts) if (id in goes) storeOf(id).account.follow(rules)
            for ((id, contents) in goes) storeOf(id).put(contents)
            if (ProfileStore.FIRST_ID !in goes) storeOf(ProfileStore.FIRST_ID).put(KeptStore.Contents())
            closeAccount()
            profiles.become(met.ids - met.aside, computer)
            for (p in own.profiles) if (p.id !in goes && p.id != ProfileStore.FIRST_ID) forget(p.id)
            took(met.everyone)
            if (profiles.state.value.currentId != own.currentId) startOver() else if (limit()) refresh(now = true)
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
        if (profiles.state.value.currentId != id) {
            // The one in use was removed on another device.
            startOver()
            choosing.value = true
            return
        }
        val rules = account.state.value.rules
        if (rules != before && limit(again = before.private != rules.private)) scope.launch { lookQuietly() }
    }

    /** Another profile is in use now. */
    private fun startOver() {
        asks.close()
        onChange()
        if (limit()) refresh(now = true)
    }

    private fun forget(id: String) {
        if (id == ProfileStore.FIRST_ID) return
        synchronized(this) { stores.remove(id) }
        profiles.folder(id).deleteRecursively()
        context.deleteSharedPreferences(searchesFile(id))
    }

    /** Opens the private account of whoever is watching. Gives the problem, or null. */
    suspend fun openAccount(password: String): String? {
        val account = account
        return try {
            val token = folder.open(profiles.state.value.currentId, password)
            if (account === this.account) {
                account.unlocked(token)
                if (limit()) scope.launch { lookQuietly() }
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
        _closings.value++
        asks.close()
        val again = limit()
        scope.launch {
            try { folder.close(id, token) } catch (e: CancellationException) { throw e } catch (_: Exception) {}
            if (again) lookQuietly()
        }
    }

    fun showInAccount(change: (Account.Showing) -> Account.Showing) {
        account.show(change)
        if (limit()) scope.launch { lookQuietly() }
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

    /** Changes to a profile with its own watchlist, history, searches and accent colour. */
    fun use(id: String) {
        choosing.value = false
        if (id == profiles.state.value.currentId) return
        closeAccount()
        profiles.select(id)
        startOver()
    }

    fun saveProfile(profile: Profile) = profiles.save(profile)

    fun removeProfile(id: String) {
        if (removable(id) && profiles.remove(id)) forget(id)
    }

    /** The Guest stays, and so do the one in use and a private one. */
    fun removable(id: String) = profiles.removable(id) && !storeOf(id).account.state.value.rules.private
}

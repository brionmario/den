package com.yeshandev.kinematv.data

import com.yeshandev.kinematv.model.PlayTarget
import com.yeshandev.kinematv.model.StreamCandidate
import com.yeshandev.kinematv.providers.AllDebrid
import com.yeshandev.kinematv.providers.DebridCache
import com.yeshandev.kinematv.providers.DebridClient
import com.yeshandev.kinematv.providers.DebridFile
import com.yeshandev.kinematv.providers.Indexers
import com.yeshandev.kinematv.providers.Prepared
import com.yeshandev.kinematv.providers.RealDebrid
import com.yeshandev.kinematv.providers.SourceResults
import com.yeshandev.kinematv.providers.TorBox
import com.yeshandev.kinematv.core.Candidate
import com.yeshandev.kinematv.core.Debrid
import com.yeshandev.kinematv.core.IndexerHint
import com.yeshandev.kinematv.core.Reference
import com.yeshandev.kinematv.core.Target
import com.yeshandev.kinematv.core.chooseFile
import com.yeshandev.kinematv.core.rankLike
import com.yeshandev.kinematv.core.releaseInfo
import com.yeshandev.kinematv.core.ReleaseInfo
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** A playable link for one chosen file. Kept in memory only. */
class Resolved(val url: String, val file: DebridFile, val fileName: String, val stream: StreamCandidate)

/** A stream the user can't play, with a message saying why and what to do. */
class PlaybackException(message: String) : Exception(message)

/**
 * From a title to a playable URL: indexer streams, debrid preparation, the
 * kinema-core file choice (never a guess), and the resolved link.
 */
class Playback(private val settings: Settings, private val folder: FolderLibrary) {
    private val indexers = Indexers()
    val cache = DebridCache()

    /** Through the paired computer, which holds the account's key. */
    private fun client(service: DebridService): DebridClient {
        val via = folder.via(service.id) ?: throw ProviderException.Computer("${service.label} has no key yet. Add one on your computer's admin page.")
        return when (service) {
            DebridService.RealDebrid -> RealDebrid({ via.token }, via.base, Http.folder)
            DebridService.AllDebrid -> AllDebrid({ via.token }, via.base, Http.folder)
            DebridService.TorBox -> TorBox({ via.token }, via.base, Http.folder)
        }
    }

    fun debridReady(): Boolean = folder.debrid != null

    suspend fun sources(target: PlayTarget): SourceResults = indexers.fetch(settings.state.value.indexer, target)

    /**
     * Info hashes of torrents already in the debrid account and ready, so the
     * list can say which sources start at once. Empty when the service can't
     * say; this never adds anything to the account.
     */
    suspend fun ready(): Set<String> = withContext(Dispatchers.Default) { readyNow() }

    private suspend fun readyNow(): Set<String> {
        val debrid = client(settings.state.value.debrid)
        val scope = cache.scope()
        cache.ready(debrid.name, scope)?.let { return it }
        return try {
            debrid.ready().also { cache.putReady(debrid.name, it, scope) }
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: ProviderException.CredentialRejected) {
            cache.reset()
            emptySet()
        } catch (e: Exception) {
            emptySet()
        }
    }

    /**
     * What a release name says (resolution, audio, languages). The sources page asks
     * for each source several times while it sorts, filters and draws, so each name is
     * read by kinema-core once.
     */
    fun info(stream: StreamCandidate): ReleaseInfo =
        infos.getOrPut(stream.name to stream.filename) { releaseInfo(stream.name, stream.filename) }

    private val infos = BoundedCache<Pair<String, String?>, ReleaseInfo>(RELEASES_KEPT)

    /**
     * Index into [streams] of a release like [reference] (same group and
     * resolution), or null when none is strong enough to pick without asking.
     */
    fun likeRelease(reference: SavedRelease?, streams: List<StreamCandidate>): Int? {
        if (reference == null || streams.isEmpty()) return null
        val ranking = try {
            rankLike(
                Reference(reference.name, reference.fileName, reference.size?.toULong()),
                streams.map {
                    Candidate(it.infoHash, it.name, it.fileIndex?.toUInt(), it.filename, it.size?.toULong(), it.seeders?.toUInt())
                },
            )
        } catch (e: Exception) {
            return null
        }
        return ranking.order.firstOrNull()?.takeIf { it.strong }?.index?.toInt()
    }

    /**
     * Off the caller's thread: an account's list or a season pack's files can run to
     * thousands of rows to read and choose from, and screens ask from the main thread.
     */
    suspend fun resolve(target: PlayTarget, stream: StreamCandidate): Resolved =
        withContext(Dispatchers.Default) { resolveNow(target, stream) }

    private suspend fun resolveNow(target: PlayTarget, stream: StreamCandidate): Resolved {
        val service = settings.state.value.debrid
        val debrid = client(service)
        // Read the cache scope before the token, so old work can't fill a newer scope.
        val scope = cache.scope()
        try {
            var reused = true
            var prepared = cache.job(debrid.name, stream.infoHash, scope) ?: run {
                reused = false
                debrid.prepare(stream.infoHash).also { cache.putJob(it, scope) }
            }
            val file = choose(target, prepared, service, stream)
            cache.url(debrid.name, stream.infoHash, file, scope)?.let { return Resolved(it, file, baseName(file), stream) }
            val url = try {
                debrid.resolve(prepared, file)
            } catch (e: ProviderException.FileNotFound) {
                cache.forget(debrid.name, stream.infoHash)
                if (!reused) throw e
                // A reused job can't serve this file: prepare once more and match by path and size.
                prepared = debrid.prepare(stream.infoHash).also { cache.putJob(it, scope) }
                val again = prepared.files.singleOrNull { it.path == file.path && it.size == file.size }
                    ?: throw ProviderException.FileNotFound(debrid.name)
                return Resolved(debrid.resolve(prepared, again), again, baseName(again), stream)
                    .also { cache.putUrl(debrid.name, stream.infoHash, again, it.url, scope) }
            }
            cache.putUrl(debrid.name, stream.infoHash, file, url, scope)
            return Resolved(url, file, baseName(file), stream)
        } catch (e: ProviderException.CredentialRejected) {
            cache.reset()
            throw e
        }
    }

    private fun choose(target: PlayTarget, prepared: Prepared, service: DebridService, stream: StreamCandidate): DebridFile {
        val imdb = target.title.imdbId ?: throw PlaybackException("This title has no IMDb ID, so it has no sources.")
        val choice = chooseFile(
            Target(imdb, target.season?.toUInt(), target.episode?.toUInt()),
            prepared.files.map { com.yeshandev.kinematv.core.DebridFile(it.id, it.path, it.size.toULong()) },
            when (service) {
                DebridService.RealDebrid -> Debrid.REAL_DEBRID
                DebridService.AllDebrid -> Debrid.ALL_DEBRID
                DebridService.TorBox -> Debrid.TORBOX
            },
            IndexerHint(stream.fileIndex?.toUInt(), stream.filename),
        )
        val index = choice.chosen?.toInt()
            ?: throw PlaybackException(choice.error ?: "Couldn't identify the file in this torrent — try another stream.")
        return prepared.files[index]
    }

    private fun baseName(file: DebridFile) = file.path.substringAfterLast('/')

    fun onCredentialChanged() = cache.reset()

    private companion object {
        /** As many as one indexer answer can hold. */
        const val RELEASES_KEPT = 1000
    }
}

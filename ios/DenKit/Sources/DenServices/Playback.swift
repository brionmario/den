// Ported from android/app/src/main/java/com/brionmario/den/data/Playback.kt at 5570daf.
import Foundation
import DenCore

/** A playable link for one chosen file. Kept in memory only. */
public struct Resolved: Sendable {
    public let url: String
    public let file: DebridFile
    public let fileName: String
    public let stream: StreamCandidate
}

/** A stream the user can't play, with a message saying why and what to do. */
public struct PlaybackException: Error, Sendable, LocalizedError {
    public let message: String

    public init(_ message: String) {
        self.message = message
    }

    public var errorDescription: String? { message }
}

/**
 * From a title to a playable URL: indexer streams, debrid preparation, the
 * the shared rules' file choice (never a guess), and the resolved link.
 */
public final class Playback: Sendable {
    private let settings: Settings
    private let folder: FolderLibrary
    private let indexers: Indexers
    public let cache = DebridCache()

    public init(settings: Settings, folder: FolderLibrary, indexers: Indexers = Indexers()) {
        self.settings = settings
        self.folder = folder
        self.indexers = indexers
    }

    /** Through the paired computer, which holds the account's key. */
    private func client(_ service: DebridService) throws -> DebridClient {
        guard let via = folder.via(service.id) else { throw ProviderException.computer("\(service.label) has no key yet. Add one on your computer's admin page.") }
        let token: @Sendable () -> String? = { via.token }
        switch service {
        case .realDebrid: return RealDebrid(token: token, base: via.base)
        case .allDebrid: return AllDebrid(token: token, base: via.base)
        case .torBox: return TorBox(token: token, base: via.base)
        }
    }

    public func debridReady() -> Bool { folder.debrid != nil }

    public func sources(_ target: PlayTarget) async throws -> SourceResults {
        try await indexers.fetch(settings.state.indexer, target: target)
    }

    /**
     * Info hashes of torrents already in the debrid account and ready, so the
     * list can say which sources start at once. Empty when the service can't
     * say; this never adds anything to the account.
     */
    public func ready() async throws -> Set<String> {
        let debrid = try client(settings.state.debrid)
        let scope = cache.scope()
        if let known = cache.ready(debrid.name, at: scope) { return known }
        do {
            let hashes = try await debrid.ready()
            cache.putReady(debrid.name, hashes, at: scope)
            return hashes
        } catch is CancellationError {
            throw CancellationError()
        } catch ProviderException.credentialRejected {
            cache.reset()
            return []
        } catch {
            if Task.isCancelled { throw CancellationError() }
            return []
        }
    }

    private struct InfoKey: Hashable {
        let name: String
        let filename: String?
    }

    /** As many as one indexer answer can hold. */
    private static let RELEASES_KEPT = 1000
    private let infos = BoundedCache<InfoKey, ReleaseInfo>(max: Playback.RELEASES_KEPT)

    /**
     * What a release name says (resolution, audio, languages). The sources page asks
     * for each source several times while it sorts, filters and draws, so each name is
     * read by the shared rules once.
     */
    public func info(_ stream: StreamCandidate) -> ReleaseInfo {
        infos.getOrPut(InfoKey(name: stream.name, filename: stream.filename)) { releaseInfo(stream.name, stream.filename) }
    }

    /**
     * Index into [streams] of a release like [reference] (same group and
     * resolution), or nil when none is strong enough to pick without asking.
     */
    public func likeRelease(_ reference: SavedRelease?, _ streams: [StreamCandidate]) -> Int? {
        guard let reference, !streams.isEmpty else { return nil }
        let ranking: Ranking
        do {
            ranking = try rankLike(
                Reference(name: reference.name, fileName: reference.fileName, size: reference.size.map { UInt64(clamping: $0) }),
                streams.map {
                    Candidate(infoHash: $0.infoHash, name: $0.name, fileIndex: $0.fileIndex, filename: $0.filename, size: $0.size.map { UInt64(clamping: $0) }, seeders: $0.seeders)
                }
            )
        } catch {
            return nil
        }
        guard let first = ranking.order.first, first.strong else { return nil }
        return first.index
    }

    public func resolve(_ target: PlayTarget, _ stream: StreamCandidate) async throws -> Resolved {
        let service = settings.state.debrid
        let debrid = try client(service)
        // Read the cache scope before the token, so old work can't fill a newer scope.
        let scope = cache.scope()
        do {
            var reused = true
            var prepared: Prepared
            if let known = cache.job(debrid.name, stream.infoHash, at: scope) {
                prepared = known
            } else {
                reused = false
                prepared = try await debrid.prepare(stream.infoHash)
                cache.putJob(prepared, at: scope)
            }
            let file = try choose(target, prepared, service, stream)
            if let url = cache.url(debrid.name, stream.infoHash, file, at: scope) {
                return Resolved(url: url, file: file, fileName: baseName(file), stream: stream)
            }
            let url: String
            do {
                url = try await debrid.resolve(prepared, file: file)
            } catch ProviderException.fileNotFound {
                cache.forget(debrid.name, stream.infoHash)
                if !reused { throw ProviderException.fileNotFound(service: debrid.name) }
                // A reused job can't serve this file: prepare once more and match by path and size.
                prepared = try await debrid.prepare(stream.infoHash)
                cache.putJob(prepared, at: scope)
                let matches = prepared.files.filter { $0.path == file.path && $0.size == file.size }
                guard matches.count == 1 else { throw ProviderException.fileNotFound(service: debrid.name) }
                let again = matches[0]
                let resolved = Resolved(url: try await debrid.resolve(prepared, file: again), file: again, fileName: baseName(again), stream: stream)
                cache.putUrl(debrid.name, stream.infoHash, again, resolved.url, at: scope)
                return resolved
            }
            cache.putUrl(debrid.name, stream.infoHash, file, url, at: scope)
            return Resolved(url: url, file: file, fileName: baseName(file), stream: stream)
        } catch ProviderException.credentialRejected(let name) {
            cache.reset()
            throw ProviderException.credentialRejected(service: name)
        }
    }

    private func choose(_ target: PlayTarget, _ prepared: Prepared, _ service: DebridService, _ stream: StreamCandidate) throws -> DebridFile {
        guard let imdb = target.title.imdbId else { throw PlaybackException("This title has no IMDb ID, so it has no sources.") }
        let choice = try chooseFile(
            Target(imdbId: imdb, season: target.season, episode: target.episode),
            prepared.files,
            service.core,
            IndexerHint(fileIndex: stream.fileIndex, filename: stream.filename)
        )
        guard let index = choice.chosen, prepared.files.indices.contains(index) else {
            throw PlaybackException(choice.error ?? "Couldn't identify the file in this torrent — try another stream.")
        }
        return prepared.files[index]
    }

    private func baseName(_ file: DebridFile) -> String {
        file.path.split(separator: "/", omittingEmptySubsequences: false).last.map(String.init) ?? file.path
    }

    public func onCredentialChanged() { cache.reset() }
}

extension DebridService {
    /** How the shared rules read this service's file IDs. */
    var core: Debrid {
        switch self {
        case .realDebrid: return .realDebrid
        case .allDebrid: return .allDebrid
        case .torBox: return .torBox
        }
    }
}

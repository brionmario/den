package com.yeshandev.kinematv.data

import com.yeshandev.kinematv.core.languageName
import com.yeshandev.kinematv.core.normalizeLanguages
import com.yeshandev.kinematv.model.TitleRef
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import okhttp3.HttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

/** Where a folder server (server/filora_server.py) is. Its access token is kept apart, encrypted. */
@Serializable
data class FolderAddress(
    /** Stays the same when the computer's address changes. */
    val id: String,
    val name: String,
    val host: String,
    val port: Int,
) {
    internal val base: HttpUrl? get() = url(host, port)

    companion object {
        const val DEFAULT_PORT = 8642

        internal fun url(host: String, port: Int): HttpUrl? =
            runCatching { HttpUrl.Builder().scheme("http").host(host).port(port).build() }.getOrNull()

        /** "192.168.1.20:8642", "my-mac.local" or the same with http:// in front. */
        fun parse(text: String): Pair<String, Int>? {
            val t = text.trim()
            if (t.isEmpty()) return null
            val uri = runCatching { java.net.URI(if ("://" in t) t else "http://$t") }.getOrNull() ?: return null
            if (uri.scheme != "http" || uri.userInfo != null) return null
            val host = uri.host?.trim('[', ']')?.ifEmpty { null } ?: return null
            return host to (uri.port.takeIf { it in 1..65535 } ?: DEFAULT_PORT)
        }
    }
}

@Serializable
data class FolderSubtitle(
    val id: String,
    val name: String,
    /** What follows the video's own name: "en", "en.forced". */
    val tag: String = "",
) {
    private val words get() = tag.lowercase().split('.', ' ', '_', '-').filter { it.isNotEmpty() }

    /** Null when the name doesn't say; it isn't taken to be English. */
    val language: String? get() = words.filter { it !in MARKS }.firstOrNull { languageName(it) != null }?.let { normalizeLanguages(listOf(it)).firstOrNull() }
    val forced: Boolean get() = "forced" in words
    val hearingImpaired: Boolean get() = "sdh" in words || "cc" in words
    val ext: String get() = name.substringAfterLast('.', "").lowercase()

    private companion object {
        val MARKS = setOf("sdh", "cc", "hi", "forced")
    }
}

@Serializable
data class FolderFile(
    val id: String,
    val path: String,
    val size: Long,
    /** Seconds since 1970. */
    val modified: Long,
    val subtitles: List<FolderSubtitle> = emptyList(),
) {
    val name: String get() = path.substringAfterLast('/')
}

/** Talks to one folder server: its name, pairing, the list, and links to files. */
object FolderServer {
    const val SERVICE = "Your folder"
    private val JSON_TYPE = "application/json".toMediaType()

    suspend fun info(host: String, port: Int): FolderAddress {
        val base = FolderAddress.url(host, port) ?: throw ProviderException.Network()
        val request = Request.Builder().url(base.newBuilder().addPathSegments("api/info").build()).build()
        return address(Http.getJson(request, SERVICE, 64 * 1024, Http.folder), host, port)
    }

    /** Trades the code on the computer's screen for an access token. */
    suspend fun pair(host: String, port: Int, code: String): Pair<FolderAddress, String> {
        val base = FolderAddress.url(host, port) ?: throw ProviderException.Network()
        val request = Request.Builder().url(base.newBuilder().addPathSegments("api/pair").build())
            .post(buildJsonObject { put("code", code) }.toString().toRequestBody(JSON_TYPE)).build()
        val reply = Http.execute(request, SERVICE, 64 * 1024, Http.folder)
        when (reply.code) {
            200 -> {}
            403 -> throw PlaybackException("That isn't the code shown on your computer. Check it and try again.")
            429 -> throw PlaybackException("Too many wrong codes. Wait a minute, then try again.")
            else -> throw ProviderException.Malformed(SERVICE)
        }
        val body = runCatching { json.parseToJsonElement(reply.body) }.getOrNull()
        val token = body["token"].text()?.takeIf { t -> t.all { it in '!'..'~' } } ?: throw ProviderException.Malformed(SERVICE)
        return settled(address(body, host, port), body["address"].text()) to token
    }

    /**
     * The network list can answer with a self-assigned address (169.254…), as over a cable,
     * that goes away with the link. The computer's network address is kept instead when it answers.
     */
    internal suspend fun settled(at: FolderAddress, own: String?): FolderAddress {
        if (!at.host.startsWith("169.254.") || own == null || own.startsWith("169.254.") || own.startsWith("127.")) return at
        val there = try { info(own, at.port) } catch (e: ProviderException) { null } catch (e: PlaybackException) { null }
        return there?.takeIf { it.id == at.id } ?: at
    }

    private fun address(body: JsonElement?, host: String, port: Int): FolderAddress {
        val id = body["id"].text()
        if (body["app"].str() != "filora-server" || id == null) throw PlaybackException("No folder server answered at that address.")
        return FolderAddress(id, (body["name"].text() ?: "My computer").take(80), host, port)
    }

    @Serializable
    private class Answer(val items: List<FolderFile>)

    @Serializable
    data class RequestItem(
        val id: String, val kind: String, val tmdb_id: Int, val title: String,
        val year: Int? = null, val season: Int? = null, val episode: Int? = null,
        val status: String, val created: Long, val updated: Long, val error: String? = null,
    )
    @Serializable
    private class Requests(val items: List<RequestItem>)

    /** Adds a TMDB title or episode to the paired server's shared request queue. */
    suspend fun request(at: FolderAddress, token: String, ref: TitleRef, season: Int? = null, episode: Int? = null): RequestItem {
        val tmdbId = Regex("^tmdb:(?:movie|tv):(\\d+)$").matchEntire(ref.id)?.groupValues?.get(1)?.toIntOrNull()
            ?: throw PlaybackException("This title has no TMDB ID to send to the folder server.")
        val year = ref.year?.take(4)?.toIntOrNull()
        val payload = buildJsonObject {
            put("kind", if (ref.kind == com.yeshandev.kinematv.model.Kind.Movie) "movie" else "series")
            put("tmdb_id", tmdbId); put("title", ref.name)
            year?.let { put("year", it) }
            season?.let { put("season", it) }; episode?.let { put("episode", it) }
        }
        val base = at.base ?: throw ProviderException.Network()
        val req = Request.Builder().url(base.newBuilder().addPathSegments("api/requests").build())
            .apply { headers(token).forEach { (k, v) -> header(k, v) } }
            .post(payload.toString().toRequestBody(JSON_TYPE)).build()
        val reply = Http.execute(req, SERVICE, 64 * 1024, Http.folder)
        if (reply.code == 401) throw ProviderException.CredentialRejected(SERVICE)
        if (reply.code !in 200..201) throw ProviderException.Service(SERVICE, "request failed (${reply.code})")
        return try { json.decodeFromString(RequestItem.serializer(), reply.body) }
        catch (_: IllegalArgumentException) { throw ProviderException.Malformed(SERVICE) }
    }

    suspend fun requests(at: FolderAddress, token: String): List<RequestItem> {
        val base = at.base ?: throw ProviderException.Network()
        val req = Request.Builder().url(base.newBuilder().addPathSegments("api/requests").build())
            .apply { headers(token).forEach { (k, v) -> header(k, v) } }.build()
        val reply = Http.execute(req, SERVICE, 1024 * 1024, Http.folder)
        if (reply.code == 401) throw ProviderException.CredentialRejected(SERVICE)
        if (reply.code != 200) throw ProviderException.Service(SERVICE, "error ${reply.code}")
        return try { json.decodeFromString(Requests.serializer(), reply.body).items }
        catch (_: IllegalArgumentException) { throw ProviderException.Malformed(SERVICE) }
    }

    suspend fun files(at: FolderAddress, token: String): List<FolderFile> {
        val base = at.base ?: throw ProviderException.Network()
        val request = Request.Builder().url(base.newBuilder().addPathSegments("api/library").build())
            .apply { headers(token).forEach { (k, v) -> header(k, v) } }.build()
        val reply = Http.execute(request, SERVICE, 32L * 1024 * 1024, Http.folder)
        when (reply.code) {
            200 -> {}
            401 -> throw ProviderException.CredentialRejected(SERVICE)
            else -> throw ProviderException.Service(SERVICE, "error ${reply.code}")
        }
        return try {
            json.decodeFromString(Answer.serializer(), reply.body).items
        } catch (e: IllegalArgumentException) {
            throw ProviderException.Malformed(SERVICE)
        }
    }

    /** Sent with every request; kept out of links, so a link alone opens nothing. */
    fun headers(token: String): Map<String, String> = mapOf("Authorization" to "Bearer $token")

    /** The file's extension ends the link, so the player knows its kind. */
    fun link(at: FolderAddress, id: String, ext: String): String? {
        val safe = ext.lowercase().filter { it in 'a'..'z' || it in '0'..'9' }
        return at.base?.newBuilder()?.addPathSegment("file")?.addPathSegment(id)?.addPathSegment("video.$safe")?.build()?.toString()
    }
}

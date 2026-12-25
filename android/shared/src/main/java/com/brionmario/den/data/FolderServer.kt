package com.brionmario.den.data

import com.brionmario.den.core.languageName
import com.brionmario.den.core.normalizeLanguages
import com.brionmario.den.model.Kind
import com.brionmario.den.model.TitleRef
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.add
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import okhttp3.HttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

/** Where a folder server (server/den_server.py) is. Its access token is kept apart, encrypted. */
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
    /** The IMDb ID chosen for it on the admin page, over what its name says. */
    val match: String? = null,
    val matchName: String? = null,
    val matchYear: Int? = null,
) {
    val name: String get() = path.substringAfterLast('/')
}

/** What the computer can do for the apps with the keys it holds, and what it decides for every device. */
@Serializable
data class ServerSettings(
    val keys: Keys = Keys(),
    val folderOnly: Boolean = true,
    /** Said to an open private account that may have adult titles, and to nobody else. */
    val adult: Boolean? = null,
) {
    @Serializable
    data class Keys(val tmdb: Boolean = false, val debrid: String? = null, val opensubtitles: Boolean = false)

    val service: DebridService? get() = DebridService.entries.firstOrNull { it.id == keys.debrid }
}

/** The way to a service through the paired computer, which adds the key. [token] is the app's pass to the computer. */
class Via(
    val base: HttpUrl,
    val token: String,
    /** What a private account's password opened, for what only it may have. */
    val open: String? = null,
)

/** What the computer said to a title asked for. */
enum class RequestAnswer {
    Added,
    /** On the list already. */
    Waiting,
    /** In the folder already. */
    Here,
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
    suspend fun pair(host: String, port: Int, code: String, device: String = "", app: String = ""): Pair<FolderAddress, String> {
        val base = FolderAddress.url(host, port) ?: throw ProviderException.Network()
        val request = Request.Builder().url(base.newBuilder().addPathSegments("api/pair").build())
            .post(buildJsonObject { put("code", code); put("name", device); put("app", app) }.toString().toRequestBody(JSON_TYPE)).build()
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
        if (body["app"].str() != "den-server" || id == null) throw PlaybackException("No folder server answered at that address.")
        return FolderAddress(id, (body["name"].text() ?: "My computer").take(80), host, port)
    }

    @Serializable
    internal class Answer(val items: List<FolderFile>, val open: Boolean = true)

    @Serializable
    private class Queue(val worker: Boolean, val requests: List<QueuedRequest>)

    /** Null from a server that is too old to hold keys. */
    suspend fun settings(at: FolderAddress, token: String, pass: String? = null): ServerSettings? {
        val base = at.base ?: throw ProviderException.Network()
        val request = Request.Builder().url(base.newBuilder().addPathSegments("api/settings").build())
            .apply { headers(token, pass).forEach { (k, v) -> header(k, v) } }.build()
        val reply = Http.execute(request, SERVICE, 64 * 1024, Http.folder)
        return when (reply.code) {
            200 -> try { json.decodeFromString(ServerSettings.serializer(), reply.body) } catch (e: IllegalArgumentException) { throw ProviderException.Malformed(SERVICE) }
            404 -> null
            401 -> throw ProviderException.CredentialRejected(SERVICE)
            else -> throw ProviderException.Service(SERVICE, "error ${reply.code}")
        }
    }

    /** Puts a title that isn't in the folder on the computer's request list. [profile] is who asks, when they have a name, and [viewer] their account. */
    suspend fun request(at: FolderAddress, token: String, ref: TitleRef, profile: String = "", viewer: String = "", pass: String? = null, part: Part = Part()): RequestAnswer {
        val body = accepted(post(at, "api/requests", token, buildJsonObject {
            put("id", ref.id)
            put("kind", if (ref.kind == Kind.Movie) "movie" else "series")
            put("name", ref.name)
            ref.year?.take(4)?.toIntOrNull()?.let { put("year", it) }
            part.season?.let { put("season", it) }
            part.episode?.let { put("episode", it) }
            put("profile", profile)
            put("account", viewer)
        }, pass))
        return when {
            body["here"].bool() == true -> RequestAnswer.Here
            body["added"].bool() ?: true -> RequestAnswer.Added
            else -> RequestAnswer.Waiting
        }
    }

    /** These have arrived in the folder, so [profile]'s part of them leaves the request list. */
    suspend fun ready(at: FolderAddress, token: String, ids: List<String>, profile: String = "", viewer: String = "") {
        post(at, "api/requests/ready", token, buildJsonObject { putJsonArray("ids") { ids.forEach { add(it) } }; put("profile", profile); put("account", viewer) })
    }

    /** Says which of a title's choices to get. */
    suspend fun choose(at: FolderAddress, token: String, id: String, key: String, viewer: String = "", pass: String? = null) {
        accepted(post(at, "api/requests/choose", token, buildJsonObject { put("id", id); put("key", key); put("account", viewer) }, pass))
    }

    /** The request list, oldest first. Null when nothing on the computer works through it, or it is too old to say. */
    suspend fun queue(at: FolderAddress, token: String, viewer: String = "", pass: String? = null): List<QueuedRequest>? {
        val base = at.base ?: throw ProviderException.Network()
        val url = base.newBuilder().addPathSegments("api/requests").apply { if (viewer.isNotEmpty()) addQueryParameter("profile", viewer) }.build()
        val request = Request.Builder().url(url)
            .apply { headers(token, pass).forEach { (k, v) -> header(k, v) } }.build()
        val reply = Http.execute(request, SERVICE, 1024 * 1024, Http.folder)
        return when (reply.code) {
            200 -> read(Queue.serializer(), reply).let { if (it.worker) it.requests else null }
            404 -> null
            401 -> throw ProviderException.CredentialRejected(SERVICE)
            else -> throw ProviderException.Service(SERVICE, "error ${reply.code}")
        }
    }

    private fun about(p: Profile) = buildJsonObject { put("id", p.id); put("name", p.name); put("avatar", p.avatar.name); put("theme", p.accent.name) }

    /** Which of the computer's profiles each of this device's own is, and what it may do. */
    @Serializable
    internal class Joined(val ids: Map<String, String>, val accounts: Map<String, Account.Rules>)

    /** This device's own profiles join the computer's. [locked] are the private ones. */
    internal suspend fun join(at: FolderAddress, token: String, profiles: List<Profile>, locked: Set<String>): Joined {
        val reply = post(at, "api/profiles", token, buildJsonObject {
            putJsonArray("profiles") { profiles.forEach { p -> add(JsonObject(about(p) + ("private" to JsonPrimitive(p.id in locked)))) } }
        })
        accepted(reply)
        return read(Joined.serializer(), reply)
    }

    /** This device uses the computer's profiles from now on. */
    suspend fun moved(at: FolderAddress, token: String): Everyone {
        val reply = post(at, "api/profiles/moved", token, buildJsonObject {})
        accepted(reply)
        return read(Everyone.serializer(), reply)
    }

    /** Adds or changes a profile, or removes one. Null when the computer won't have it. */
    suspend fun send(at: FolderAddress, token: String, one: ProfilesData.Unsent): Everyone? {
        val reply = post(at, if (one.profile == null) "api/profile/remove" else "api/profile", token, one.profile?.let(::about) ?: buildJsonObject { put("id", one.id) })
        if (reply.code == 400) return null
        accepted(reply)
        return read(Everyone.serializer(), reply)
    }

    /** What a profile keeps, as the computer answers with it. */
    internal class Shared(val cursor: String, val records: List<SharedRecord>, val everyone: Everyone)

    @Serializable
    private class Answered(val cursor: String, val records: List<JsonElement>)

    internal suspend fun sync(at: FolderAddress, token: String, viewer: String, pass: String?, cursor: String, records: List<SharedRecord>): Shared {
        val reply = post(at, "api/sync", token, buildJsonObject {
            put("profile", viewer)
            put("cursor", cursor)
            put("records", json.encodeToJsonElement(ListSerializer(SharedRecord.serializer()), records))
        }, pass, maxBytes = 32L * 1024 * 1024)
        accepted(reply)
        val answer = read(Answered.serializer(), reply)
        // A record this version can't read is left out.
        return Shared(answer.cursor, answer.records.mapNotNull { runCatching { json.decodeFromJsonElement(SharedRecord.serializer(), it) }.getOrNull() }, read(Everyone.serializer(), reply))
    }

    /** Opens a private account with its password. Gives what goes with each call until it is closed. */
    suspend fun open(at: FolderAddress, token: String, viewer: String, password: String): String =
        accepted(post(at, "api/private/open", token, buildJsonObject { put("profile", viewer); put("password", password) }))["token"].text()
            ?.takeIf(::headerSafe) ?: throw ProviderException.Malformed(SERVICE)

    suspend fun close(at: FolderAddress, token: String, viewer: String, pass: String) {
        post(at, "api/private/close", token, buildJsonObject { put("profile", viewer); put("token", pass) })
    }

    private fun <T> read(serializer: kotlinx.serialization.KSerializer<T>, reply: Http.Reply): T =
        try { json.decodeFromString(serializer, reply.body) } catch (e: IllegalArgumentException) { throw ProviderException.Malformed(SERVICE) }

    /** What the computer answered, or its problem in words. */
    private fun accepted(reply: Http.Reply): JsonElement? {
        val body = runCatching { json.parseToJsonElement(reply.body) }.getOrNull()
        return when (reply.code) {
            200 -> body
            401 -> throw ProviderException.CredentialRejected(SERVICE)
            404 -> throw PlaybackException("Den on your computer is too old for requests. Update it, then try again.")
            else -> throw PlaybackException(body["error"].text() ?: "Your computer answered with error ${reply.code}.")
        }
    }

    private suspend fun post(at: FolderAddress, path: String, token: String, body: JsonObject, pass: String? = null, maxBytes: Long = 256L * 1024): Http.Reply {
        val base = at.base ?: throw ProviderException.Network()
        val request = Request.Builder().url(base.newBuilder().addPathSegments(path).build())
            .apply { headers(token, pass).forEach { (k, v) -> header(k, v) } }
            .post(body.toString().toRequestBody(JSON_TYPE)).build()
        return Http.execute(request, SERVICE, maxBytes, Http.folder)
    }

    /** Where the computer passes calls to [service] on, with its key added. */
    fun via(at: FolderAddress, token: String, service: String, open: String? = null): Via? =
        at.base?.newBuilder()?.addPathSegment("via")?.addPathSegment(service)?.addPathSegment("")?.build()?.let { Via(it, token, open) }

    /** What [viewer], a profile on this device, may see. Its `open`: whether [pass] still opens their private account. */
    internal suspend fun files(at: FolderAddress, token: String, viewer: String = "", pass: String? = null): Answer {
        val base = at.base ?: throw ProviderException.Network()
        val url = base.newBuilder().addPathSegments("api/library").apply { if (viewer.isNotEmpty()) addQueryParameter("profile", viewer) }.build()
        val request = Request.Builder().url(url).apply { headers(token, pass).forEach { (k, v) -> header(k, v) } }.build()
        val reply = Http.execute(request, SERVICE, 32L * 1024 * 1024, Http.folder)
        return when (reply.code) {
            200 -> read(Answer.serializer(), reply)
            401 -> throw ProviderException.CredentialRejected(SERVICE)
            else -> throw ProviderException.Service(SERVICE, "error ${reply.code}")
        }
    }

    private fun headerSafe(text: String) = text.all { it in '!'..'~' }

    internal fun headers(token: String, open: String?): Map<String, String> =
        if (open != null && headerSafe(open)) headers(token) + ("X-Den-Open" to open) else headers(token)

    /** Sent with every request; kept out of links, so a link alone opens nothing. */
    fun headers(token: String): Map<String, String> = mapOf("Authorization" to "Bearer $token")

    /** The file's extension ends the link, so the player knows its kind. */
    fun link(at: FolderAddress, id: String, ext: String): String? {
        val safe = ext.lowercase().filter { it in 'a'..'z' || it in '0'..'9' }
        return at.base?.newBuilder()?.addPathSegment("file")?.addPathSegment(id)?.addPathSegment("video.$safe")?.build()?.toString()
    }
}

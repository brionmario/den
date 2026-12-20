package com.yeshandev.kinematv.providers

import com.yeshandev.kinematv.data.HASH
import com.yeshandev.kinematv.data.Http
import com.yeshandev.kinematv.data.ProviderException
import com.yeshandev.kinematv.data.arr
import com.yeshandev.kinematv.data.bool
import com.yeshandev.kinematv.data.get
import com.yeshandev.kinematv.data.idString
import com.yeshandev.kinematv.data.json
import com.yeshandev.kinematv.data.long
import com.yeshandev.kinematv.data.str
import com.yeshandev.kinematv.data.text
import kotlinx.coroutines.delay
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import okhttp3.FormBody
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.MultipartBody
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody

/** One file in a debrid job. Identity across preparations is hash + path + size. */
data class DebridFile(val id: String, val path: String, val size: Long)

data class Prepared(val service: String, val hash: String, val jobId: String, val files: List<DebridFile>)

/**
 * A debrid service. The resolved URL is a bearer capability for the user's
 * account: it goes only to the built-in player (or an external player the user
 * picked), and is never logged or stored on disk.
 */
interface DebridClient {
    val name: String
    suspend fun check()
    /** Adds the magnet and waits until its file list is known. Never selects a file. */
    suspend fun prepare(hash: String): Prepared
    suspend fun resolve(prepared: Prepared, file: DebridFile): String
    /**
     * Info hashes (lower case) of torrents already in the account and ready to
     * stream. Read-only: nothing is added or changed.
     */
    suspend fun ready(): Set<String>
}

private const val POLLS = 30
/** The most account torrents read for the In your account label. */
private const val ACCOUNT_ROWS = 5000
private val JOB_ID = Regex("[A-Za-z0-9_-]{1,64}")

private fun magnet(hash: String) = "magnet:?xt=urn:btih:${hash.lowercase()}"

/** HTTPS, with a host, no user info and no fragment. */
private fun mediaUrl(value: String?, service: String): String {
    val url = value?.toHttpUrlOrNull() ?: throw ProviderException.Malformed(service)
    if (!url.isHttps || url.username.isNotEmpty() || url.password.isNotEmpty() || url.fragment != null) {
        throw ProviderException.Malformed(service)
    }
    return value
}

/** [base] leads to the service through the paired computer, which swaps [token], the app's pass, for the account's key. */
private abstract class BearerClient(private val token: () -> String?, protected val base: HttpUrl, private val using: OkHttpClient) : DebridClient {
    protected suspend fun send(path: String, body: RequestBody? = null): String {
        val reply = exchange(path, body)
        if (reply.code in 200..299) return reply.body
        throw failure(reply.code, reply.body)
    }

    /** One request, whatever the reply's status. */
    protected suspend fun exchange(path: String, body: RequestBody? = null): Http.Reply {
        // Printable ASCII only: OkHttp refuses other header characters with a message that may quote the value.
        val t = token()?.trim()?.takeIf { it.isNotEmpty() && it.all { c -> c in '!'..'~' } }
            ?: throw ProviderException.CredentialRejected(name)
        val url = base.newBuilder()
            .addPathSegments(path.substringBefore('?'))
            .encodedQuery(path.substringAfter('?', "").ifEmpty { null })
            .build()
        val request = Request.Builder()
            .url(url)
            .header("Authorization", "Bearer $t")
            .header("Accept", "application/json")
            .apply { if (body != null) post(body) }
            .build()
        return Http.execute(request, name, using = using).also { reply -> Http.fromComputer(reply)?.let { throw it } }
    }

    /** The error for a reply outside 2xx. */
    protected open fun failure(code: Int, body: String): ProviderException = when (code) {
        401, 403 -> ProviderException.CredentialRejected(name)
        429 -> ProviderException.RateLimited(name)
        else -> ProviderException.Service(name, "error $code")
    }

    protected fun parse(body: String): JsonElement =
        try { json.parseToJsonElement(body) } catch (e: Exception) { throw ProviderException.Malformed(name) }
}

class RealDebrid(token: () -> String?, base: HttpUrl, using: OkHttpClient = Http.client) :
    DebridClient by RealDebridImpl(token, base, using)

private class RealDebridImpl(token: () -> String?, base: HttpUrl, using: OkHttpClient) : BearerClient(token, base, using) {
    override val name = "Real-Debrid"

    override suspend fun check() {
        val user = parse(send("user"))
        if ((user["id"].long() ?: 0) <= 0 || user["username"].text() == null) throw ProviderException.Malformed(name)
    }

    override suspend fun ready(): Set<String> {
        // 204 when the account has no torrents.
        val body = send("torrents?limit=$ACCOUNT_ROWS&page=1").ifBlank { return emptySet() }
        val rows = parse(body).arr() ?: throw ProviderException.Malformed(name)
        return rows.asSequence().take(ACCOUNT_ROWS)
            .filter { it["status"].text() == "downloaded" }
            .mapNotNull { it["hash"].str()?.takeIf { h -> HASH.matches(h) }?.lowercase() }
            .toSet()
    }

    private fun files(info: JsonElement): List<DebridFile> {
        val rows = info["files"].arr() ?: throw ProviderException.Malformed(name)
        if (rows.size > 4096) throw ProviderException.TooLarge(name)
        val files = rows.map { r ->
            val id = r["id"].idString()?.takeIf { (it.toLongOrNull() ?: 0) > 0 } ?: throw ProviderException.Malformed(name)
            val path = r["path"].str()?.takeIf { it.isNotEmpty() && it.length <= 4096 } ?: throw ProviderException.Malformed(name)
            DebridFile(id, path, r["bytes"].long() ?: throw ProviderException.Malformed(name))
        }
        if (files.isEmpty() || files.map { it.id }.toSet().size != files.size) throw ProviderException.Malformed(name)
        return files
    }

    override suspend fun prepare(hash: String): Prepared {
        val added = parse(send("torrents/addMagnet", FormBody.Builder().add("magnet", magnet(hash)).build()))
        // The job ID goes into request paths, so only a plain ID is accepted.
        val job = added["id"].idString()?.takeIf { JOB_ID.matches(it) } ?: throw ProviderException.Malformed(name)
        repeat(POLLS) { attempt ->
            val info = parse(send("torrents/info/$job"))
            when (info["status"].text()) {
                "magnet_error", "error", "virus", "dead" -> throw ProviderException.Service(name, "this torrent failed")
                "magnet_conversion" -> if (attempt < POLLS - 1) delay(1000)
                "waiting_files_selection", "queued", "downloading", "downloaded", "compressing", "uploading" ->
                    return Prepared(name, hash, job, files(info))
                else -> throw ProviderException.Malformed(name)
            }
        }
        throw ProviderException.Service(name, "still converting the magnet; try again shortly")
    }

    override suspend fun resolve(prepared: Prepared, file: DebridFile): String {
        var selected = false
        repeat(POLLS) { attempt ->
            val info = parse(send("torrents/info/${prepared.jobId}"))
            when (info["status"].text()) {
                "magnet_error", "error", "virus", "dead" -> throw ProviderException.Service(name, "this torrent failed")
                "waiting_files_selection" -> if (!selected) {
                    if (file !in files(info)) throw ProviderException.FileNotFound(name)
                    send("torrents/selectFiles/${prepared.jobId}", FormBody.Builder().add("files", file.id).build())
                    selected = true
                }
                "downloaded" -> {
                    val rows = info["files"].arr() ?: throw ProviderException.Malformed(name)
                    val chosen = rows.filter { it["selected"].long() == 1L }
                    val links = info["links"].arr() ?: throw ProviderException.Malformed(name)
                    if (chosen.size != links.size) throw ProviderException.Malformed(name)
                    // Links pair with selected files by position, never by file ID.
                    val at = chosen.indexOfFirst { it["id"].idString() == file.id }
                    if (at < 0) throw ProviderException.FileNotFound(name)
                    val row = chosen[at]
                    if (row["path"].str() != file.path || row["bytes"].long() != file.size) {
                        throw ProviderException.FileNotFound(name)
                    }
                    val link = links[at].text() ?: throw ProviderException.Malformed(name)
                    val unlocked = parse(send("unrestrict/link", FormBody.Builder().add("link", link).build()))
                    unlocked["filesize"].long()?.let { if (it != file.size) throw ProviderException.Malformed(name) }
                    return mediaUrl(unlocked["download"].text(), name)
                }
            }
            if (attempt < POLLS - 1) delay(1000)
        }
        throw ProviderException.Service(name, "the file isn't ready yet; try again shortly")
    }
}

class AllDebrid(token: () -> String?, base: HttpUrl, using: OkHttpClient = Http.client) :
    DebridClient by AllDebridImpl(token, base, using)

private class AllDebridImpl(token: () -> String?, base: HttpUrl, using: OkHttpClient) : BearerClient(token, base, using) {
    override val name = "AllDebrid"

    private fun envelope(body: String): JsonElement {
        val root = parse(body)
        return when (root["status"].str()) {
            "success" -> root["data"] ?: throw ProviderException.Malformed(name)
            "error" -> {
                val code = root["error"]["code"].str() ?: throw ProviderException.Malformed(name)
                if (code.startsWith("AUTH_")) throw ProviderException.CredentialRejected(name)
                throw ProviderException.Service(name, "request failed ($code)")
            }
            else -> throw ProviderException.Malformed(name)
        }
    }

    override suspend fun check() {
        val user = envelope(send("v4/user"))["user"]
        if (user["username"].text() == null || user["isPremium"].bool() == null) throw ProviderException.Malformed(name)
    }

    override suspend fun ready(): Set<String> {
        val data = envelope(send("v4.1/magnet/status", FormBody.Builder().add("status", "ready").build()))
        // A list, or (as the service sends it) an object keyed by magnet ID; none when the account is empty.
        val magnets = data["magnets"]
        val rows = when {
            magnets == null -> emptyList()
            magnets is JsonObject -> magnets.values.toList()
            else -> magnets.arr() ?: throw ProviderException.Malformed(name)
        }
        return rows.asSequence().take(ACCOUNT_ROWS)
            .filter { it["statusCode"].long() == 4L }
            .mapNotNull { it["hash"].str()?.takeIf { h -> HASH.matches(h) }?.lowercase() }
            .toSet()
    }

    private fun row(magnets: JsonElement?, job: String): JsonElement {
        if (magnets["id"] != null) {
            if (magnets["id"].idString() == job) return magnets!!
            throw ProviderException.Malformed(name)
        }
        val rows = magnets.arr() ?: throw ProviderException.Malformed(name)
        if (rows.size > 4096) throw ProviderException.TooLarge(name)
        return rows.firstOrNull { it["id"].idString() == job } ?: throw ProviderException.Malformed(name)
    }

    private suspend fun files(job: String): List<Pair<DebridFile, String>> {
        val data = envelope(send("v4/magnet/files", FormBody.Builder().add("id[]", job).build()))
        val nodes = row(data["magnets"], job)["files"].arr() ?: throw ProviderException.Malformed(name)
        val out = ArrayList<Pair<DebridFile, String>>()
        fun walk(list: List<JsonElement>, parent: String, depth: Int) {
            if (depth > 32) throw ProviderException.TooLarge(name)
            for (node in list) {
                val n = node["n"].str()?.takeIf { it.isNotEmpty() } ?: throw ProviderException.Malformed(name)
                val path = if (parent.isEmpty()) n else "$parent/$n"
                if (path.length > 4096) throw ProviderException.TooLarge(name)
                val children = node["e"]
                if (children != null) {
                    walk(children.arr() ?: throw ProviderException.Malformed(name), path, depth + 1)
                } else {
                    val size = node["s"].long() ?: throw ProviderException.Malformed(name)
                    val link = node["l"].text() ?: throw ProviderException.Malformed(name)
                    if (out.size >= 4096) throw ProviderException.TooLarge(name)
                    // Synthetic local IDs; links never serve as IDs.
                    out += DebridFile(out.size.toString(), path, size) to link
                }
            }
        }
        walk(nodes, "", 1)
        if (out.isEmpty() || out.map { it.first.path }.toSet().size != out.size) throw ProviderException.Malformed(name)
        return out
    }

    override suspend fun prepare(hash: String): Prepared {
        val data = envelope(send("v4/magnet/upload", FormBody.Builder().add("magnets[]", magnet(hash)).build()))
        val uploaded = data["magnets"].arr()?.singleOrNull() ?: throw ProviderException.Malformed(name)
        if (uploaded["error"] != null) throw ProviderException.Service(name, "couldn't add this torrent")
        val job = uploaded["id"].idString() ?: throw ProviderException.Malformed(name)
        repeat(POLLS) { attempt ->
            val status = envelope(send("v4.1/magnet/status", FormBody.Builder().add("id", job).build()))
            when (row(status["magnets"], job)["statusCode"].long()) {
                4L -> return Prepared(name, hash, job, files(job).map { it.first })
                0L, 1L, 2L, 3L -> if (attempt < POLLS - 1) delay(1000)
                in 5L..15L -> throw ProviderException.Service(name, "this torrent failed")
                else -> throw ProviderException.Malformed(name)
            }
        }
        throw ProviderException.Service(name, "still preparing this torrent; try again shortly")
    }

    override suspend fun resolve(prepared: Prepared, file: DebridFile): String {
        // Matched by path and size, never by the synthetic ID.
        val link = files(prepared.jobId).firstOrNull { it.first.path == file.path && it.first.size == file.size }?.second
            ?: throw ProviderException.FileNotFound(name)
        val data = envelope(send("v4/link/unlock", FormBody.Builder().add("link", link).build()))
        data["filesize"].long()?.let { if (it != file.size) throw ProviderException.Malformed(name) }
        data["link"].text()?.let { return mediaUrl(it, name) }
        val delayed = data["delayed"].idString() ?: throw ProviderException.Malformed(name)
        repeat(POLLS) {
            delay(5000)
            val d = envelope(send("v4/link/delayed", FormBody.Builder().add("id", delayed).build()))
            when (d["status"].long()) {
                1L -> {}
                2L -> return mediaUrl(d["link"].text(), name)
                3L -> throw ProviderException.Service(name, "couldn't generate the link")
                else -> throw ProviderException.Malformed(name)
            }
        }
        throw ProviderException.Service(name, "the link isn't ready yet; try again shortly")
    }
}

class TorBox(token: () -> String?, base: HttpUrl, using: OkHttpClient = Http.client) :
    DebridClient by TorBoxImpl(token, base, using)

/**
 * TorBox (api.torbox.app/v1/api). Every reply is an envelope:
 * `{"success", "error": CODE, "detail", "data"}`. A torrent's files are listed
 * once it is on TorBox's servers, so preparing waits for that.
 */
private class TorBoxImpl(token: () -> String?, base: HttpUrl, using: OkHttpClient) : BearerClient(token, base, using) {
    override val name = "TorBox"

    /** The service's error code when it is a plain code, else null. */
    private fun code(body: String): String? = try {
        json.parseToJsonElement(body)["error"].str()?.takeIf { ERROR_CODE.matches(it) }
    } catch (e: Exception) {
        null
    }

    override fun failure(code: Int, body: String): ProviderException = failure(status = code, code = code(body))

    private fun failure(status: Int?, code: String?): ProviderException = when {
        code in AUTH_CODES || (status == 401) || (status == 403 && code == null) -> ProviderException.CredentialRejected(name)
        code == "RATE_LIMIT_EXCEEDED" || (status == 429 && code == null) -> ProviderException.RateLimited(name)
        code in LIMIT_CODES -> ProviderException.Service(name, "your plan's download limit is reached for now")
        code == "ACTIVE_LIMIT" -> ProviderException.Service(name, "too many active downloads in your account")
        code == "PLAN_RESTRICTED_FEATURE" -> ProviderException.Service(name, "your plan doesn't include this")
        code == "AUTH_UNAVAILABLE" -> ProviderException.Service(name, "can't check the key right now; try again shortly")
        code != null -> ProviderException.Service(name, "request failed ($code)")
        else -> ProviderException.Service(name, "error $status")
    }

    /** The envelope's `data` (null when it sends none); an unsuccessful envelope throws. */
    private fun data(body: String): JsonElement? {
        val root = parse(body)
        if (root !is JsonObject) throw ProviderException.Malformed(name)
        return when (root["success"].bool()) {
            true -> root["data"]?.takeUnless { it is kotlinx.serialization.json.JsonNull }
            false -> throw failure(null, root["error"].str()?.takeIf { ERROR_CODE.matches(it) })
            null -> throw ProviderException.Malformed(name)
        }
    }

    override suspend fun check() {
        val user = data(send("user/me"))
        if ((user["id"].long() ?: 0) <= 0) throw ProviderException.Malformed(name)
    }

    override suspend fun ready(): Set<String> {
        // None (with an ITEM_NOT_FOUND note) when the account is empty.
        val rows = data(send("torrents/mylist?files=false&limit=$ACCOUNT_ROWS"))?.let { it.arr() ?: throw ProviderException.Malformed(name) }
            ?: return emptySet()
        return rows.asSequence().take(ACCOUNT_ROWS)
            .filter { it["download_finished"].bool() == true && it["download_present"].bool() == true }
            .mapNotNull { it["hash"].str()?.takeIf { h -> HASH.matches(h) }?.lowercase() }
            .toSet()
    }

    /** The account's torrent with this hash, read fresh, or null. */
    private suspend fun find(hash: String): String? {
        val rows = data(send("torrents/mylist?files=false&bypass_cache=true&limit=$ACCOUNT_ROWS"))?.arr() ?: return null
        return rows.firstOrNull { it["hash"].str()?.lowercase() == hash.lowercase() }
            ?.get("id").idString()?.takeIf { JOB_ID.matches(it) }
    }

    /** The files of a torrent on TorBox's servers; null while it isn't there yet. */
    private fun files(torrent: JsonElement?): List<DebridFile>? {
        if (torrent["download_finished"].bool() != true || torrent["download_present"].bool() != true) return null
        val rows = torrent["files"].arr() ?: return null
        if (rows.size > 4096) throw ProviderException.TooLarge(name)
        val files = rows.map { r ->
            val id = r["id"].idString()?.takeIf { (it.toLongOrNull() ?: -1) >= 0 } ?: throw ProviderException.Malformed(name)
            val path = r["name"].str()?.takeIf { it.isNotEmpty() && it.length <= 4096 } ?: throw ProviderException.Malformed(name)
            val size = r["size"].long()?.takeIf { it >= 0 } ?: throw ProviderException.Malformed(name)
            DebridFile(id, path, size)
        }
        if (files.isEmpty()) return null
        if (files.map { it.id }.toSet().size != files.size) throw ProviderException.Malformed(name)
        return files
    }

    private suspend fun torrent(job: String): JsonElement =
        data(send("torrents/myitem?id=$job&bypass_cache=true")) ?: throw ProviderException.FileNotFound(name)

    private fun failed(torrent: JsonElement): Boolean {
        val state = torrent["download_state"].str()?.lowercase() ?: return false
        return state.startsWith("failed") || state == "error" || state == "missingfiles"
    }

    override suspend fun prepare(hash: String): Prepared {
        val form = MultipartBody.Builder().setType(MultipartBody.FORM)
            .addFormDataPart("magnet", magnet(hash))
            // Zipped torrents (100 files or more) would hide the files to pick from.
            .addFormDataPart("allow_zip", "false")
            .build()
        val added = exchange("torrents/createtorrent", form)
        val job = if (code(added.body) == "DUPLICATE_ITEM") {
            // Already in the account: use that one.
            find(hash)
        } else {
            if (added.code !in 200..299) throw failure(added.code, added.body)
            data(added.body)["torrent_id"].idString()
        }
        // The job ID goes into request paths, so only a plain ID is accepted.
        if (job == null || !JOB_ID.matches(job)) throw ProviderException.Malformed(name)
        var stalled = false
        repeat(POLLS) { attempt ->
            val info = torrent(job)
            if (failed(info)) throw ProviderException.Service(name, "this torrent failed")
            files(info)?.let { return Prepared(name, hash, job, it) }
            stalled = info["download_state"].str()?.lowercase()?.startsWith("stalled") == true
            if (attempt < POLLS - 1) delay(1000)
        }
        throw ProviderException.Service(
            name,
            if (stalled) "no one is sharing this torrent right now; try another source" else "still downloading this torrent; try again shortly",
        )
    }

    override suspend fun resolve(prepared: Prepared, file: DebridFile): String {
        val info = torrent(prepared.jobId)
        if (failed(info)) throw ProviderException.Service(name, "this torrent failed")
        // Same ID, path and size as when it was prepared, or it is gone.
        if (files(info)?.contains(file) != true) throw ProviderException.FileNotFound(name)
        // The service asks for the key as a query parameter here, not only in the header.
        val link = data(send("torrents/requestdl?torrent_id=${prepared.jobId}&file_id=${file.id}"))
        return mediaUrl(link.text(), name)
    }

    private companion object {
        val ERROR_CODE = Regex("[A-Z_]{1,48}")
        val AUTH_CODES = setOf("BAD_TOKEN", "NO_AUTH", "AUTH_ERROR")
        val LIMIT_CODES = setOf("MONTHLY_LIMIT", "COOLDOWN_LIMIT", "DOWNLOAD_LIMIT_REACHED", "DAILY_BANDWIDTH_LIMIT_EXCEEDED")
    }
}

/**
 * Memory-only validity cache (never on disk). Cleared whenever a debrid
 * token changes or is rejected, by moving to a new scope.
 */
class DebridCache(private val now: () -> Long = System::currentTimeMillis) {
    private data class Entry<T>(val value: T, val deadline: Long, var used: Long)

    private var scope = 0L
    private val jobs = LinkedHashMap<String, Entry<Prepared>>()
    private val urls = LinkedHashMap<String, Entry<String>>()
    private val ready = LinkedHashMap<String, Entry<Set<String>>>()

    @Synchronized fun scope(): Long = scope

    @Synchronized fun reset() {
        scope++
        jobs.clear()
        urls.clear()
        ready.clear()
    }

    private fun fileKey(service: String, hash: String, file: DebridFile) = "$service|$hash|${file.path}|${file.size}"

    @Synchronized fun job(service: String, hash: String, at: Long): Prepared? =
        if (at != scope) null else jobs["$service|$hash"]?.takeIf { it.deadline > now() }?.also { it.used = now() }?.value

    @Synchronized fun putJob(prepared: Prepared, at: Long) {
        if (at != scope) return
        put(jobs, "${prepared.service}|${prepared.hash}", prepared, 5 * 60_000L, 32)
    }

    @Synchronized fun url(service: String, hash: String, file: DebridFile, at: Long): String? =
        if (at != scope) null else urls[fileKey(service, hash, file)]?.takeIf { it.deadline > now() }?.also { it.used = now() }?.value

    @Synchronized fun putUrl(service: String, hash: String, file: DebridFile, url: String, at: Long) {
        if (at != scope) return
        put(urls, fileKey(service, hash, file), url, 4 * 60_000L, 64)
    }

    /** The account's ready torrents, read again after two minutes. */
    @Synchronized fun ready(service: String, at: Long): Set<String>? =
        if (at != scope) null else ready[service]?.takeIf { it.deadline > now() }?.value

    @Synchronized fun putReady(service: String, hashes: Set<String>, at: Long) {
        if (at != scope) return
        put(ready, service, hashes, 2 * 60_000L, 4)
    }

    @Synchronized fun forget(service: String, hash: String) {
        jobs.remove("$service|$hash")
        urls.keys.removeAll { it.startsWith("$service|$hash|") }
    }

    private fun <T> put(map: LinkedHashMap<String, Entry<T>>, key: String, value: T, ttl: Long, max: Int) {
        val t = now()
        map.entries.removeAll { it.value.deadline <= t }
        while (map.size >= max) map.remove(map.minByOrNull { it.value.used }!!.key)
        map[key] = Entry(value, t + ttl, t)
    }
}

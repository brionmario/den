package com.yeshandev.kinematv.providers

import com.yeshandev.kinematv.data.Http
import com.yeshandev.kinematv.data.ProviderException
import com.yeshandev.kinematv.data.Via
import com.yeshandev.kinematv.data.arr
import com.yeshandev.kinematv.data.bool
import com.yeshandev.kinematv.data.get
import com.yeshandev.kinematv.data.json
import com.yeshandev.kinematv.data.long
import com.yeshandev.kinematv.data.str
import com.yeshandev.kinematv.data.text
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import com.yeshandev.kinematv.core.Subtitle

/** What to search for; `imdb` is numeric, the series' ID for an episode. */
data class SubtitleQuery(
    val imdb: UInt?,
    val season: UInt? = null,
    val episode: UInt? = null,
    val text: String? = null,
    val languages: List<String> = emptyList(),
    val movieHash: ULong? = null,
)

/** A downloaded subtitle file; `remaining` is today's download allowance left. */
class SubtitleFile(val bytes: ByteArray, val fileName: String?, val remaining: Int?)

/**
 * OpenSubtitles.com through the paired computer, which holds the API key and the optional
 * login and does the signing in. Searches and downloads are spaced 200 ms apart (the
 * documented 5 per second).
 */
class OpenSubtitles(
    private val via: () -> Via?,
    private val using: OkHttpClient = Http.folder,
    private val linkHost: String = LINK_HOST,
    private val linkHttps: Boolean = true,
    private val spacingMs: Long = 200,
    /** Passed on with every request, as OpenSubtitles asks: the app's name and version. */
    private val userAgent: String = "KinemaTV",
) {
    private val gate = Mutex()
    private var lastRequest = 0L

    /** Whether the computer has a key for it. */
    val ready: Boolean get() = via() != null

    /** Unranked results; the caller ranks them with kinema-core. Empty is a valid answer. */
    suspend fun search(query: SubtitleQuery): List<Subtitle> {
        val body = send("subtitles") { url -> Request.Builder().url(url.newBuilder().encodedQuery(canonicalQuery(query)).build()) }
        // A full page of results is a lot to read on the main thread, where the player asks from.
        return withContext(Dispatchers.Default) { parseResults(parse(body)) }
    }

    /** Spends one download from the allowance and fetches the file. */
    suspend fun download(fileId: ULong): SubtitleFile {
        val reply = parse(send("download") { url ->
            Request.Builder().url(url).post(buildJsonObject { put("file_id", fileId.toLong()) }.toString().toRequestBody(JSON))
        })
        val link = validLink(reply["link"].str())
        val fileName = reply["file_name"].text()?.takeIf { it.length <= 512 }
        val remaining = reply["remaining"].long()?.toInt()
        // Straight from the file host, which receives no key or token.
        val bytes = Http.executeBytes(
            Request.Builder().url(link).header("User-Agent", userAgent).build(),
            NAME,
            maxBytes = MAX_SUBTITLE_BYTES,
        )
        if (bytes.code !in 200..299 || bytes.body.isEmpty()) throw ProviderException.Malformed(NAME)
        return SubtitleFile(bytes.body, fileName, remaining)
    }

    private suspend fun send(path: String, build: (HttpUrl) -> Request.Builder): String {
        val via = via() ?: throw ProviderException.Computer("OpenSubtitles has no key yet. Add one on your computer's admin page.")
        gate.withLock {
            val wait = lastRequest + spacingMs - System.currentTimeMillis()
            if (wait > 0) delay(wait)
            lastRequest = System.currentTimeMillis()
        }
        val request = build(via.base.newBuilder().addPathSegment(path).build())
            .header("Authorization", "Bearer ${via.token}")
            .header("User-Agent", userAgent)
            .header("Accept", "application/json")
            .build()
        val reply = Http.execute(request, NAME, using = using)
        if (reply.code in 200..299) return reply.body
        throw Http.fromComputer(reply) ?: when {
            reply.code == 401 || reply.code == 403 -> ProviderException.CredentialRejected(NAME)
            reply.code == 406 && path == "download" -> {
                val reset = runCatching { json.parseToJsonElement(reply.body)["reset_time_utc"].text() }.getOrNull()
                ProviderException.Service(NAME, "today's download allowance is used up" + (reset?.let { ". It resets at $it UTC." } ?: "."))
            }
            reply.code == 429 -> ProviderException.RateLimited(NAME)
            else -> ProviderException.Service(NAME, "error ${reply.code}")
        }
    }

    private fun parse(body: String): JsonElement =
        try { json.parseToJsonElement(body) } catch (e: Exception) { throw ProviderException.Malformed(NAME) }

    private fun validLink(value: String?): HttpUrl {
        val url = value?.toHttpUrlOrNull() ?: throw ProviderException.Malformed(NAME)
        val plain = url.username.isEmpty() && url.password.isEmpty()
        if (!plain || url.isHttps != linkHttps || url.host != linkHost) throw ProviderException.Malformed(NAME)
        return url
    }

    companion object {
        const val NAME = "OpenSubtitles"
        const val LINK_HOST = "www.opensubtitles.com"
        const val MAX_SUBTITLE_BYTES = 64L * 1024 * 1024
        private const val MAX_ITEMS = 500
        private const val MAX_FILES_PER_ITEM = 32
        private val JSON = "application/json".toMediaType()

        /**
         * Parameters sorted by name, lowercase, defaults left out and languages
         * sorted, so the service does not redirect the request.
         */
        fun canonicalQuery(query: SubtitleQuery): String {
            val params = mutableListOf<Pair<String, String>>()
            if (query.imdb != null) {
                if (query.season != null && query.episode != null) {
                    params += "episode_number" to query.episode.toString()
                    params += "parent_imdb_id" to query.imdb.toString()
                    params += "season_number" to query.season.toString()
                } else {
                    params += "imdb_id" to query.imdb.toString()
                }
            }
            val text = query.text?.split(Regex("\\s+"))?.filter { it.isNotEmpty() }?.joinToString(" ")?.lowercase()?.ifEmpty { null }
            if (query.imdb == null && text == null && query.movieHash == null) {
                throw ProviderException.Service(NAME, "nothing to search for.")
            }
            if (text != null) params += "query" to text
            val languages = query.languages
                .map { it.trim().lowercase() }
                .filter { it.length in 2..8 && it.all { c -> c in 'a'..'z' || c == '-' } }
                .distinct()
                .sorted()
            if (languages.isNotEmpty()) params += "languages" to languages.joinToString(",")
            query.movieHash?.let { params += "moviehash" to it.toString(16).padStart(16, '0') }
            return params.sortedBy { it.first }.joinToString("&") { (name, value) ->
                "$name=" + if (name == "languages") value else encode(value)
            }
        }

        private fun encode(value: String): String = buildString {
            for (b in value.toByteArray(Charsets.UTF_8)) {
                val c = b.toInt() and 0xff
                when (c.toChar()) {
                    in 'a'..'z', in '0'..'9', '-', '_', '.', '~' -> append(c.toChar())
                    ' ' -> append('+')
                    else -> append("%%%02X".format(c))
                }
            }
        }

        private fun extension(name: String?): String? {
            val ext = name?.substringAfterLast('.', "") ?: return null
            return ext.lowercase().takeIf { it.isNotEmpty() && it.length <= 5 && it.all(Char::isLetterOrDigit) }
        }

        fun parseResults(value: JsonElement): List<Subtitle> {
            val items = value["data"].arr() ?: throw ProviderException.Malformed(NAME)
            val results = mutableListOf<Subtitle>()
            for (item in items.take(MAX_ITEMS)) {
                val a = item["attributes"] ?: continue
                val language = a["language"].text()?.lowercase()?.takeIf { it.length <= 16 } ?: continue
                fun flag(key: String) = a[key].bool() ?: false
                val release = a["release"].str().orEmpty().take(512)
                val downloads = a["download_count"].long()?.coerceAtLeast(0) ?: 0
                val format = a["format"].text()?.lowercase()?.takeIf { it.length <= 5 && it.all(Char::isLetterOrDigit) }
                val files = a["files"].arr() ?: continue
                for (file in files.take(MAX_FILES_PER_ITEM)) {
                    val id = file["file_id"].long()?.takeIf { it > 0 } ?: continue
                    val name = file["file_name"].text()?.takeIf { it.length <= 512 }
                    results += Subtitle(
                        fileId = id.toULong(),
                        language = language,
                        release = release,
                        fileName = name,
                        downloadCount = downloads.toULong(),
                        hearingImpaired = flag("hearing_impaired"),
                        foreignPartsOnly = flag("foreign_parts_only"),
                        aiTranslated = flag("ai_translated"),
                        machineTranslated = flag("machine_translated"),
                        fromTrusted = flag("from_trusted"),
                        moviehashMatch = flag("moviehash_match"),
                        format = extension(name) ?: format,
                    )
                }
            }
            if (results.isEmpty() && items.isNotEmpty()) throw ProviderException.Malformed(NAME)
            return results
        }
    }
}
